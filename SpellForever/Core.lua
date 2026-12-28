local ADDON, ns = ...
local L = ns.L
local T = ns.T
local P = ns.Parser

-- Updated while the game runs: /reload loads the files it knew when it started, so not a new one. The rest works without it.
for _, name in ipairs({ "Shield", "Bars" }) do
	ns[name] = ns[name] or setmetatable({}, { __index = function() return function() end end })
end

local Core = {}
ns.Core = Core

local db
local LOG_MAX = 400
local RECENT_AURA_MAX = 40
local lastBlockedSay = -1000
local lastSoundAt = -1000

local playerClass = "MAGE"
local reactiveWindows = {}      -- [ruleId] = { expires, triggeredAt, targetName }
local reactiveSuppress = {}     -- [ruleId] = timestamp until re-usable noise is ignored after spend
local serverOverlayAuras = {}   -- [spellId] = { triggeredAt, name, icon } from SPELL_ACTIVATION_OVERLAY_SHOW/HIDE
local serverGlowSpells = {}     -- [spellId] = { triggeredAt, name, icon } from SPELL_ACTIVATION_OVERLAY_GLOW_SHOW/HIDE
local polledOverlays = {}       -- [spellId] = { triggeredAt, name, icon } found by asking IsSpellOverlayed
local overlayPollIds = nil      -- every spell ID to ask for, once each; nil: make the list again
local overlayPollBars = nil     -- the bars' spell IDs that list was made with
local overlayPollUntil = 0      -- ask for all on every evaluation until then
local overlayPollNext = 0       -- and otherwise when this is reached
local knownSpellCache = {}      -- [spellId] = true / false, until the spellbook changes
local usesComboPoints, usesMana = false, false -- the class has a rule on them
local castableRules = {}        -- the class's rules that go by whether the spell can be cast right now
local lastCastable = {}         -- [ruleId] = what the last evaluation was told about it
local nativeHandledCache = {}
local nativeGlowHandledCache = {}
local nativeWatchedCache = {}
local cdmActiveRules = {}       -- [ruleId] = { triggeredAt, expires, duration, stacks, icon, cdStart, unknownId } from Blizzard Cooldown Manager
local cdmCache = {}          -- [cooldownID] = ruleId or false
local cdmHooked = {}         -- [viewer] = true
local cdmHiddenByUs = {}     -- [viewer] = originalAlpha when Spell Forever faded Blizzard's viewer alpha to 0
local pendingCdmSync = false
local pendingCdmEval = false
local pendingGlowScan = false
local pendingCombatGlowScan = false
local pendingCombatEnumMode = nil
local pendingEval = false
local hasExecuteRule = false
local healthHidden = false      -- WoW Forever does not tell addons the target's health
local editModeHooked = false
local castTimePeakRatio = {} -- [spellId] = highest seen castTime/refCastTime ratio (for secret-safe Hot Streak!)
local cdmTicker = nil
local lastAuraSecretCount = 0
local resolvedNames = {}     -- [ruleId] = { [normLocalizedName] = true }
local resolvedGlowNames = {} -- [ruleId] = { [normLocalizedName] = true }
local activePrev = {}        -- [ruleId] = { triggeredAt, expires, name }
local sessionStats = {}      -- [ruleId] = stat entry
local recentAuras = {}       -- what is on you now, then what was seen before (Parser.catcherOrder), for the 1-click Catcher!
local testMode = false
local previewClass = nil
local previewFrozen = true
local singlePreviewId = nil
local ownPictures, ownRanks = {}, {} -- the frames with a buff's icon that can show (Parser.ownPictures), and [rule id] = nth
local editExamples = nil     -- the game's Edit Mode is open: what stands in for the procs (see buildEditExamples)
local currentActivations = {}
local combatFlag = false

local function now() return GetTime() end

local function Print(msg)
	local line = "|cff69ccf0Spell Forever:|r " .. T(tostring(msg))
	local f = DEFAULT_CHAT_FRAME or ChatFrame1
	if f then f:AddMessage(line) end
end
ns.Print = Print

local function log(msg)
	if not db then return end
	if type(db.log) ~= "table" then db.log = {} end
	local clock = (date and date("%H:%M:%S")) or (os and os.date and os.date("%H:%M:%S")) or "?"
	local text = P.stripEscapes(tostring(msg)):gsub("|", "/")
	db.log[#db.log + 1] = clock .. " " .. text
	while #db.log > LOG_MAX do table.remove(db.log, 1) end
end
Core.log = log

local function copyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
end

function Core.db() return db end
function Core.playerClass() return playerClass end
function Core.sessionStats() return sessionStats end
function Core.recentAuras() return recentAuras end
function Core.isTestMode() return testMode end
function Core.isPreviewFrozen() return previewFrozen end
function Core.activeActivations() return currentActivations end

-- ---------------------------------------------------------------------------------------------
-- Cross-client safe API wrappers (WoW Forever 1.60.1, Classic Era 1.15.9, Retail Midnight 12.x)

local function isSecret(v)
	if ns.isSecret then return ns.isSecret(v) end
	if issecretvalue and issecretvalue(v) then return true end
	if issecrettable and issecrettable(v) then return true end
	if canaccessvalue and not canaccessvalue(v) then return true end
	return false
end

local function aurasAreLocked()
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, locked = pcall(C_Secrets.ShouldAurasBeSecret)
		if ok and not isSecret(locked) then return locked == true end
	end
	return false
end

local function hasSecret(...)
	for i = 1, select("#", ...) do
		if isSecret((select(i, ...))) then return true end
	end
	return false
end

local function safeSpellName(id)
	if isSecret(id) or not id then return nil end
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and not isSecret(name) and name then return name end
	end
	if GetSpellInfo then
		local ok, name = pcall(GetSpellInfo, id)
		if ok and not isSecret(name) and name then return name end
	end
	return nil
end

local function safeSpellIcon(id)
	if isSecret(id) or not id then return nil end
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, id)
		if ok and not isSecret(tex) and tex then return tex end
	end
	if GetSpellTexture then
		local ok, tex = pcall(GetSpellTexture, id)
		if ok and not isSecret(tex) and tex then return tex end
	end
	if GetSpellInfo then
		local ok, _, _, tex = pcall(GetSpellInfo, id)
		if ok and not isSecret(tex) and tex then return tex end
	end
	return nil
end
Core.safeSpellIcon = safeSpellIcon
Core.safeSpellName = safeSpellName

local function askIsSpellKnown(id)
	if IsSpellKnown then
		local ok, v = pcall(IsSpellKnown, id)
		if ok and not isSecret(v) and v then return true end
	end
	if IsPlayerSpell then
		local ok, v = pcall(IsPlayerSpell, id)
		if ok and not isSecret(v) and v then return true end
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, v = pcall(C_SpellBook.IsSpellKnown, id)
		if ok and not isSecret(v) and v then return true end
	end
	return false
end

local function safeIsSpellKnown(id)
	if isSecret(id) or not id then return false end
	local known = knownSpellCache[id]
	if known == nil then
		known = askIsSpellKnown(id)
		knownSpellCache[id] = known
	end
	return known
end

local function safeIsSpellOffCooldown(idOrName)
	if isSecret(idOrName) or not idOrName then return true end
	local dur
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, idOrName)
		if ok and not isSecret(info) and type(info) == "table" and not isSecret(info.duration) then
			dur = info.duration
		end
	elseif GetSpellCooldown then
		local ok, _, d = pcall(GetSpellCooldown, idOrName)
		if ok and not isSecret(d) then dur = d end
	end
	-- Ignore GCD (<= 1.5s) and secret/unavailable cooldowns; only suppress real spell cooldowns (> 1.5s)
	if type(dur) == "number" and dur > 1.5 then return false end
	return true
end

-- Returns: usable, also when only the power for it is missing; then castable right now, nil when the game does not say
local function safeIsSpellUsable(idOrName)
	if isSecret(idOrName) or not idOrName then return false, nil end
	if C_Spell and C_Spell.IsSpellUsable then
		local ok, usable, noMana = pcall(C_Spell.IsSpellUsable, idOrName)
		if ok and not isSecret(usable) and not isSecret(noMana) then
			return (usable or noMana) and true or false, usable and true or false
		end
	end
	if IsUsableSpell then
		local ok, usable, noMana = pcall(IsUsableSpell, idOrName)
		if ok and not isSecret(usable) and not isSecret(noMana) then
			return (usable or noMana) and true or false, usable and true or false
		end
	end
	return false, nil
end

local function scanUnitAuras(unit, filter)
	local out = {}
	local secretSkipped = 0
	if not UnitExists or not UnitExists(unit) then return out, 0 end

	local function pushAura(name, icon, stacks, dur, exp, sid, isMine, amount, instance)
		-- CRITICAL: ALWAYS check isSecret() BEFORE type(), ~=, or > so WoW Forever 1.60 / Midnight secret primitives never throw!
		local okName = (not isSecret(name)) and type(name) == "string" and name ~= ""
		local okSid = (not isSecret(sid)) and type(sid) == "number" and sid > 0
		if not okName and not okSid then
			if isSecret(name) or isSecret(sid) then secretSkipped = secretSkipped + 1 end
			return
		end
		out[#out + 1] = {
			name = okName and name or (okSid and safeSpellName(sid)) or "",
			icon = (not isSecret(icon) and icon) or nil,
			stacks = (not isSecret(stacks) and type(stacks) == "number") and stacks or 0,
			duration = (not isSecret(dur) and type(dur) == "number") and dur or 0,
			expirationTime = (not isSecret(exp) and type(exp) == "number") and exp or 0,
			spellId = okSid and sid or nil,
			isMine = isMine,
			amount = amount,
			instance = (not isSecret(instance) and type(instance) == "number") and instance or nil, -- (counts up as they come)
		}
	end

	-- What a shield still absorbs (not on Classic Era, and not Mana Shield's)
	local function extractAmount(data)
		local points = data.points
		if isSecret(points) or type(points) ~= "table" then return nil end
		local n = points[1]
		if isSecret(n) or type(n) ~= "number" or n <= 0 then return nil end
		return math.floor(n + 0.5)
	end

	local function extractSid(data)
		local s = data.spellId
		if isSecret(s) then return s end
		if s == nil then return data.spellID end
		return s
	end

	local function extractIsMine(data)
		local p = data.isFromPlayerOrPlayerPet
		if (not isSecret(p)) and type(p) == "boolean" then return p end
		local src = data.sourceUnit
		if (not isSecret(src)) and type(src) == "string" and src ~= "" then
			return (src == "player" or src == "pet" or src == "vehicle")
		end
		return nil
	end

	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 100 do
			local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
			if not ok then break end
			if isSecret(data) then
				secretSkipped = secretSkipped + 1
			elseif not data then
				break
			else
				pushAura(data.name, data.icon, data.applications, data.duration, data.expirationTime, extractSid(data), extractIsMine(data), extractAmount(data), data.auraInstanceID)
			end
		end
	end

	-- Fallback to GetBuffDataByIndex / GetDebuffDataByIndex if GetAuraDataByIndex returned nothing
	if #out == 0 and secretSkipped == 0 and C_UnitAuras then
		local fn = (filter == "HELPFUL") and C_UnitAuras.GetBuffDataByIndex or C_UnitAuras.GetDebuffDataByIndex
		if fn then
			for i = 1, 100 do
				local ok, data = pcall(fn, unit, i)
				if not ok then break end
				if isSecret(data) then
					secretSkipped = secretSkipped + 1
				elseif not data then
					break
				else
					pushAura(data.name, data.icon, data.applications, data.duration, data.expirationTime, extractSid(data), extractIsMine(data), extractAmount(data), data.auraInstanceID)
				end
			end
		end
	end

	-- Classic fallback to UnitAura (only when C_UnitAuras is absent)
	if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) and #out == 0 and secretSkipped == 0 and UnitAura then
		for i = 1, 100 do
			local ok, name, icon, count, _, dur, exp, source, _, _, sid = pcall(UnitAura, unit, i, filter)
			if not ok then break end
			if isSecret(name) then
				secretSkipped = secretSkipped + 1
			elseif not name then
				break
			else
				local isMine = nil
				if (not isSecret(source)) and type(source) == "string" and source ~= "" then
					isMine = (source == "player" or source == "pet" or source == "vehicle")
				end
				pushAura(name, icon, count, dur, exp, sid, isMine)
			end
		end
	end

	return out, secretSkipped
end

-- Aura lists kept between evaluations. The client builds a new table for every aura that is read, so they are read again
-- only after UNIT_AURA, a target or combat change, a change in aura secrecy, or AURA_MAX_AGE seconds as a safety net.
local EMPTY_AURAS = {}
local AURA_MAX_AGE = 1.0
local auraCache = {
	buffs = EMPTY_AURAS, debuffs = EMPTY_AURAS, target = EMPTY_AURAS,
	playerDirty = true, targetDirty = true,
	playerReadAt = 0, targetReadAt = 0,
	locked = false,
}

-- unit: "player", "target", or nil for both
local function markAurasDirty(unit)
	if unit ~= "target" then auraCache.playerDirty = true end
	if unit ~= "player" then auraCache.targetDirty = true end
end

-- Returns true when the player's lists were read again.
local function refreshPlayerAuras(t)
	if not auraCache.playerDirty and t - auraCache.playerReadAt < AURA_MAX_AGE then return false end
	local secB, secD
	auraCache.buffs, secB = scanUnitAuras("player", "HELPFUL")
	auraCache.debuffs, secD = scanUnitAuras("player", "HARMFUL")
	lastAuraSecretCount = (secB or 0) + (secD or 0)
	auraCache.playerDirty = false
	auraCache.playerReadAt = t
	return true
end

local function targetDebuffsFor(validTarget, t)
	if not validTarget then
		auraCache.target = EMPTY_AURAS
		auraCache.targetDirty = true
	elseif auraCache.targetDirty or t - auraCache.targetReadAt >= AURA_MAX_AGE then
		auraCache.target = scanUnitAuras("target", "HARMFUL")
		auraCache.targetDirty = false
		auraCache.targetReadAt = t
	end
	return auraCache.target
end

local function isSpellOverlayedByClient(spellId)
	if not spellId then return false end
	if C_SpellActivationOverlay and C_SpellActivationOverlay.IsSpellOverlayed then
		local ok, v = pcall(C_SpellActivationOverlay.IsSpellOverlayed, spellId)
		if ok and not isSecret(v) and v then return true end
	end
	if IsSpellOverlayed then
		local ok, v = pcall(IsSpellOverlayed, spellId)
		if ok and not isSecret(v) and v then return true end
	end
	return false
end

-- The game highlights spells by itself, and its events say which: serverGlowSpells, serverOverlayAuras. What was already lit
-- before the addon listened (login, /reload), or came with a secret ID, has to be asked for, and that is 100 to 200 spells.
-- So all are asked for right after login, a scan of the bars or such an event, and once a second as a safety net. One that
-- was found is asked for on every evaluation: it goes out as fast as before.
local OVERLAY_POLL_EVERY, OVERLAY_POLL_SETTLE = 1.0, 0.5

local function overlaysMayDiffer()
	overlayPollUntil = now() + OVERLAY_POLL_SETTLE
	overlayPollNext = 0
end

local function listOverlayPollIds(barIds)
	local ids, seen = {}, {}
	local function add(list)
		if type(list) ~= "table" then return end
		for i = 1, #list do
			if not seen[list[i]] then
				seen[list[i]] = true
				ids[#ids + 1] = list[i]
			end
		end
	end
	local function addRules(list)
		if type(list) ~= "table" then return end
		for i = 1, #list do
			local r = list[i]
			if r.class == playerClass or r.class == "ALL" or r.custom then
				add(r.spellIds)
				add(r.glowSpellIds)
			end
		end
	end
	addRules(ns.RULES)
	if db then addRules(db.customRules) end
	add(barIds) -- (brand-new WoW Forever 1.60 spells no rule knows)
	for id in pairs(polledOverlays) do
		if not seen[id] then polledOverlays[id] = nil end
	end
	overlayPollIds, overlayPollBars = ids, barIds
end

local function pollOverlay(id, map, t)
	local info = nil
	if not map[id] and isSpellOverlayedByClient(id) then
		info = polledOverlays[id] or { triggeredAt = t }
		info.name = info.name or safeSpellName(id)
		info.icon = info.icon or safeSpellIcon(id)
		map[id] = info
	end
	polledOverlays[id] = info
end

local function collectServerOverlaySpells()
	local map = {}
	local t = now()
	for sid, info in pairs(serverOverlayAuras) do
		if info then map[sid] = info end
	end
	for sid, info in pairs(serverGlowSpells) do
		if info and not map[sid] then map[sid] = info end
	end
	local barIds = ns.Glow and ns.Glow.getScannedSpellIds and ns.Glow.getScannedSpellIds() or nil
	if not overlayPollIds or overlayPollBars ~= barIds then
		listOverlayPollIds(barIds)
		overlaysMayDiffer()
	end
	if t <= overlayPollUntil or t >= overlayPollNext then
		overlayPollNext = t + OVERLAY_POLL_EVERY
		for i = 1, #overlayPollIds do pollOverlay(overlayPollIds[i], map, t) end
	else
		for id in pairs(polledOverlays) do pollOverlay(id, map, t) end
	end
	return map
end

-- ---------------------------------------------------------------------------------------------
-- Read-only Blizzard Cooldown Manager bridge (WoW Forever 1.60 / Midnight 12.x combat proc source!)
-- Never modifies, skins, moves, or hides Blizzard's viewer frames — strictly read-only inspection
-- of BuffIconCooldownViewer / BuffBarCooldownViewer active icons.

local CDM_VIEWERS = { "BuffIconCooldownViewer", "BuffBarCooldownViewer" }

-- The rule of a spell, and whether only the name matched: then the game's aura buttons, which go by ID, do not know it
local function matchRuleBySpellId(sid)
	if type(sid) ~= "number" or sid <= 0 then return nil, false end
	local function has(ids)
		for i = 1, type(ids) == "table" and #ids or 0 do
			if ids[i] == sid then return true end
		end
	end
	local function checkExact(list)
		if type(list) ~= "table" then return nil end
		for _, r in ipairs(list) do
			if r.class == playerClass or r.class == "ALL" or r.custom then
				if has(r.spellIds) or has(r.talentIds) then return r.id end
			end
		end
		return nil
	end
	local exactId = checkExact(ns.RULES) or (db and checkExact(db.customRules))
	if exactId then return exactId, false end

	local sName = safeSpellName(sid)
	local norm = sName and P.normName(sName) or ""
	if norm == "" then return nil, false end
	local function checkName(list)
		if type(list) ~= "table" then return nil end
		for _, r in ipairs(list) do
			if r.class == playerClass or r.class == "ALL" or r.custom then
				if type(r.auraNames) == "table" then
					for _, an in ipairs(r.auraNames) do
						if P.normName(an) == norm then return r.id end
					end
				end
				local rn = resolvedNames[r.id]
				if rn and rn[norm] then return r.id end
			end
		end
		return nil
	end
	local nameId = checkName(ns.RULES) or (db and checkName(db.customRules))
	if nameId then return nameId, true end
	return nil, false
end

local function ruleForCooldownID(cooldownID)
	local cached = cdmCache[cooldownID]
	if cached ~= nil then
		if cached == false then return nil, false end
		return cached.id, cached.unknownId == true
	end
	local matched, unknown = nil, false
	local canCacheMiss = false
	if C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo then
		local ok, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cooldownID)
		if ok and not isSecret(info) and type(info) == "table" then
			local ids = {}
			local function add(v) if not isSecret(v) and type(v) == "number" and v > 0 then ids[#ids + 1] = v end end
			add(info.spellID); add(info.overrideSpellID); add(info.overrideTooltipSpellID)
			if not isSecret(info.linkedSpellIDs) and type(info.linkedSpellIDs) == "table" then
				for _, lid in ipairs(info.linkedSpellIDs) do add(lid) end
			end
			if #ids > 0 then
				canCacheMiss = true
				-- (a talent often has the name of its buff and comes first: an ID that matches goes before a name)
				for _, id in ipairs(ids) do
					if not safeSpellName(id) then canCacheMiss = false end
					local rule, byName = matchRuleBySpellId(id)
					if rule and (not matched or not byName) then matched, unknown = rule, byName end
					if matched and not unknown then break end
				end
			end
		end
	end
	if matched then
		cdmCache[cooldownID] = { id = matched, unknownId = unknown }
	elseif canCacheMiss then
		cdmCache[cooldownID] = false
	end
	return matched, unknown
end

local function isCdmItemActive(item)
	if not item then return false end
	local act = item.isActive
	if not isSecret(act) and type(act) == "boolean" then return act end
	local inst = item.auraInstanceID
	if isSecret(inst) then return true end
	if inst ~= nil then return true end
	return false
end

local function readCdmItemExtras(item)
	local stacks, icon, cdStart, cdDur = 0, nil, nil, nil
	local icObj = item.Icon
	if (not isSecret(icObj)) and type(icObj) == "table" and icObj.GetTexture then
		local ok, tex = pcall(icObj.GetTexture, icObj)
		if ok and not isSecret(tex) and tex then icon = tex end
	end
	local appWrap = item.Applications
	if (not isSecret(appWrap)) and type(appWrap) == "table" then
		local appObj = appWrap.Applications
		if (not isSecret(appObj)) and type(appObj) == "table" and appObj.GetText then
			local ok, txt = pcall(appObj.GetText, appObj)
			if ok and not isSecret(txt) and type(txt) == "string" then
				stacks = tonumber(txt) or 0
			end
		end
	end
	local cdObj = item.Cooldown
	if (not isSecret(cdObj)) and type(cdObj) == "table" and cdObj.GetCooldownTimes then
		local ok, startMs, durMs = pcall(cdObj.GetCooldownTimes, cdObj)
		if ok and (not isSecret(startMs)) and (not isSecret(durMs))
			and type(startMs) == "number" and type(durMs) == "number" and startMs > 0 and durMs > 0 then
			cdStart = startMs / 1000
			cdDur = durMs / 1000
		end
	end
	return stacks, icon, cdStart, cdDur
end

local function gameIconsOn()
	return C_CooldownViewer and (not GetCVarBool or GetCVarBool("cooldownViewerEnabled")) and true or false
end

-- Whose icons show the procs that are up: never the game's and ours at once. "game", "own" or "off".
function Core.procIcons()
	local choice = db and db.procIcons
	if choice == "game" and not (gameIconsOn() and _G.BuffIconCooldownViewer) then return "own" end
	return choice
end

-- Safely hides Blizzard's Cooldown Manager proc icons via SetAlpha(0) ONLY outside combat lockdown
-- (zero taint, preserves original alpha, restores on Edit Mode or disable, queues safely if triggered in combat!).
function Core.syncBlizzardCdmVisibility()
	if not db then return end
	if InCombatLockdown and InCombatLockdown() then
		pendingCdmSync = true
		return
	end
	pendingCdmSync = false
	if EditModeManagerFrame and not editModeHooked and EditModeManagerFrame.HookScript then
		editModeHooked = true
		pcall(EditModeManagerFrame.HookScript, EditModeManagerFrame, "OnShow", function() Core.syncBlizzardCdmVisibility() end)
		pcall(EditModeManagerFrame.HookScript, EditModeManagerFrame, "OnHide", function()
			Core.syncBlizzardCdmVisibility()
			if ns.Glow and ns.Glow.scanButtons then pcall(ns.Glow.scanButtons) end
			if ns.AuraEngine and ns.AuraEngine.syncButtonGlows then pcall(ns.AuraEngine.syncButtonGlows, db, resolvedGlowNames) end
		end)
	end
	local inEditMode = EditModeManagerFrame and EditModeManagerFrame.IsShown and EditModeManagerFrame:IsShown() or false
	local wantHide = (db.enabled ~= false) and db.procIcons ~= "game" and (not inEditMode)
	for _, viewerName in ipairs(CDM_VIEWERS) do
		local viewer = _G[viewerName]
		if viewer and viewer.SetAlpha then
			if wantHide then
				local ok, cur = pcall(viewer.GetAlpha, viewer)
				if not cdmHiddenByUs[viewer] then
					cdmHiddenByUs[viewer] = (ok and not isSecret(cur) and type(cur) == "number" and cur > 0) and cur or 1
				end
				if (not ok) or isSecret(cur) or cur ~= 0 then
					pcall(viewer.SetAlpha, viewer, 0)
				end
			elseif cdmHiddenByUs[viewer] then
				local restoreAlpha = cdmHiddenByUs[viewer]
				cdmHiddenByUs[viewer] = nil
				pcall(viewer.SetAlpha, viewer, type(restoreAlpha) == "number" and restoreAlpha or 1)
			end
		end
	end
end

local function readCooldownManagerProcs(readOnly)
	local nextMap = {}
	local t = now()
	if not readOnly then
		Core.syncBlizzardCdmVisibility()
	end
	if not gameIconsOn() then
		if not readOnly then wipe(cdmActiveRules) end
		return readOnly and nextMap or cdmActiveRules
	end

	local function visitItem(item)
		if isSecret(item) or not item then return end
		if item.IsShown then
			local okS, shown = pcall(item.IsShown, item)
			if okS and (not isSecret(shown)) and (not shown) then return end
		end
		local cid = item.cooldownID
		if not isSecret(cid) and type(cid) == "number" then
			local ruleId, unknownId = ruleForCooldownID(cid)
			if ruleId and isCdmItemActive(item) then
				local prev = cdmActiveRules[ruleId]
				local existing = nextMap[ruleId]
				local stacks, icon, cdStart, cdDur = readCdmItemExtras(item)
				local mergedStacks = math.max((existing and existing.stacks) or 0, stacks or 0)
				local bestStart = cdStart or (existing and existing.cdStart) or nil
				local bestDur = cdDur or (existing and existing.duration) or nil
				local bestExp = (bestStart and bestDur and bestDur > 0) and (bestStart + bestDur) or (existing and existing.expires) or nil
				local trigAt = (existing and existing.triggeredAt) or (prev and prev.triggeredAt) or t
				-- Detect buff refresh in CDM: advancing cooldown start or stack increase resets triggeredAt!
				if bestStart and prev and prev.cdStart and bestStart > (prev.cdStart + 0.25) then
					trigAt = bestStart
				elseif bestStart and (not prev or not prev.cdStart) then
					trigAt = bestStart
				elseif prev and mergedStacks > (prev.stacks or 0) then
					trigAt = t
				end
				-- Merge across BuffIconCooldownViewer + BuffBarCooldownViewer so bar viewer never wipes icon viewer stacks!
				nextMap[ruleId] = {
					triggeredAt = trigAt,
					stacks = mergedStacks,
					icon = icon or (existing and existing.icon) or nil,
					cdStart = bestStart,
					duration = bestDur,
					expires = bestExp,
					unknownId = (unknownId == true) or (existing and existing.unknownId == true) or false,
				}
			end
		end
	end

	for _, viewerName in ipairs(CDM_VIEWERS) do
		local viewer = _G[viewerName]
		if viewer then
			if (not readOnly) and viewer.UpdateShownState and not cdmHooked[viewer] and hooksecurefunc then
				cdmHooked[viewer] = true
				pcall(hooksecurefunc, viewer, "UpdateShownState", function()
					if not (InCombatLockdown and InCombatLockdown()) then
						Core.syncBlizzardCdmVisibility()
					else
						pendingCdmSync = true
					end
					if not pendingCdmEval and C_Timer and C_Timer.After then
						pendingCdmEval = true
						C_Timer.After(0, function()
							pendingCdmEval = false
							pcall(Core.evaluate)
						end)
					end
				end)
			end
			local vShown = false
			if viewer.IsShown then
				local okVS, vs = pcall(viewer.IsShown, viewer)
				vShown = okVS and (not isSecret(vs)) and vs and true or false
			end
			if vShown then
				local pool = viewer.itemFramePool
				if pool and pool.EnumerateActive then
					for item in pool:EnumerateActive() do visitItem(item) end
				elseif viewer.GetChildren then
					for _, item in ipairs({ viewer:GetChildren() }) do visitItem(item) end
				end
			end
		end
	end

	if readOnly then return nextMap end
	cdmActiveRules = nextMap
	return cdmActiveRules
end

local function safeCastTime(spellId, learnedOnly)
	if isSecret(spellId) or not spellId then return nil end
	local name = safeSpellName(spellId)
	local query = name or (not learnedOnly and spellId) or nil
	if not query then return nil end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, query)
		if (not (ok and not isSecret(info) and type(info) == "table")) and (not learnedOnly) and query ~= spellId then
			ok, info = pcall(C_Spell.GetSpellInfo, spellId)
		end
		if ok and not isSecret(info) and type(info) == "table" and not isSecret(info.castTime) and type(info.castTime) == "number" then
			return info.castTime
		end
	elseif GetSpellInfo then
		local ok, _, _, _, ct = pcall(GetSpellInfo, query)
		if ok and not isSecret(ct) and type(ct) == "number" then return ct end
	end
	return nil
end

local function hasPresenceOfMind(buffs, cdmMap)
	if cdmMap and cdmMap["mage_presence_of_mind"] then return true end
	if serverOverlayAuras[12043] or serverGlowSpells[12043] then return true end
	if type(buffs) == "table" then
		local pomRule = ns.RULE_BY_ID and ns.RULE_BY_ID["mage_presence_of_mind"]
		local pomRes = resolvedNames["mage_presence_of_mind"]
		for i = 1, #buffs do
			local a = buffs[i]
			if a.spellId == 12043 or (pomRule and P.matchesAura(pomRule, a, pomRes)) then
				return true
			end
		end
	end
	return false
end

-- Secret-safe cast-time ratio detector (e.g. Fire Mage Hot Streak: Pyroblast castTime drops vs Fireball!).
-- Requires the player to actually know the spell so Frost/Arcane Mages under Heroism/Icy Veins never false-trigger!
local function collectCastTimeRules(buffs, cdmMap)
	local map = {}
	for _, r in ipairs(ns.RULES) do
		if r.class == playerClass and type(r.castTimeRatio) == "table" then
			if r.id == "mage_hot_streak" and hasPresenceOfMind(buffs, cdmMap) then
				-- Presence of Mind makes Pyroblast instant without Hot Streak; skip cast-time fallback.
			else
				local cfg = r.castTimeRatio
				local spellKnown = (not IsSpellKnown and not IsPlayerSpell and not (C_SpellBook and C_SpellBook.IsSpellKnown))
					or safeIsSpellKnown(cfg.spellId)
				if (not spellKnown) and type(r.glowSpellIds) == "table" then
					for i = 1, #r.glowSpellIds do
						if safeIsSpellKnown(r.glowSpellIds[i]) then
							spellKnown = true
							break
						end
					end
				end
				if spellKnown then
					local ct = safeCastTime(cfg.spellId, true)
					if ct == 0 then
						-- Instant Pyroblast directly triggers Hot Streak even after a mid-proc /reload or while Brain Freeze makes Fireball instant!
						map[r.id] = true
					elseif ct and ct > 0 then
						local rt = safeCastTime(cfg.refSpellId, true)
						if rt and rt > 0 then
							local ratio = ct / rt
							-- Cap recorded peak ratio reasonably so temporary haste glitches can never poison baseline
							if ratio > (castTimePeakRatio[cfg.spellId] or 0) and ratio <= 3.5 then
								castTimePeakRatio[cfg.spellId] = ratio
							end
							local peak = castTimePeakRatio[cfg.spellId] or 0
							if peak > 0 and ratio < peak * (cfg.cut or 0.46) then
								map[r.id] = true
							end
						end
					end
				end
			end
		end
	end
	return map
end

local function isSpellFreeAndInstant(spellId)
	if isSecret(spellId) or not spellId then return false end
	local query = safeSpellName(spellId) or spellId
	local ct = safeCastTime(spellId, false)
	if type(ct) ~= "number" or ct > 0 then return false end
	local costs
	if C_Spell and C_Spell.GetSpellPowerCost then
		local ok, c = pcall(C_Spell.GetSpellPowerCost, query)
		if (not ok or isSecret(c) or type(c) ~= "table") and query ~= spellId then
			ok, c = pcall(C_Spell.GetSpellPowerCost, spellId)
		end
		if ok and not isSecret(c) and type(c) == "table" then costs = c end
	elseif GetSpellPowerCost then
		local ok, c = pcall(GetSpellPowerCost, query)
		if ok and not isSecret(c) and type(c) == "table" then costs = c end
	end
	-- Must have at least one cost entry that dropped to 0 (prevents empty {} table false positives!)
	if type(costs) ~= "table" or #costs == 0 then return false end
	for _, entry in ipairs(costs) do
		if isSecret(entry) or type(entry) ~= "table" then return false end
		if isSecret(entry.cost) or type(entry.cost) ~= "number" or entry.cost > 0 then return false end
	end
	return true
end

local function collectFreeInstantRules()
	local map = {}
	for _, r in ipairs(ns.RULES) do
		if r.class == playerClass and r.freeInstantSpellId then
			-- For Shaman Maelstrom Weapon (all 5 talent ranks 51528..51532 + SoD runes 408498/408505),
			-- avoid false firing on Elemental/Resto Nature's Swiftness + Clearcasting.
			local okTalent = true
			if r.id == "sha_maelstrom" and (IsSpellKnown or IsPlayerSpell or (C_SpellBook and C_SpellBook.IsSpellKnown)) then
				okTalent = safeIsSpellKnown(408498) or safeIsSpellKnown(408505)
					or safeIsSpellKnown(51528) or safeIsSpellKnown(51529) or safeIsSpellKnown(51530)
					or safeIsSpellKnown(51531) or safeIsSpellKnown(51532)
			end
			if okTalent and isSpellFreeAndInstant(r.freeInstantSpellId) then
				map[r.id] = true
			end
		end
	end
	return map
end

local function setCombatTicker(onCombat)
	if onCombat and not cdmTicker and C_Timer and C_Timer.NewTicker then
		cdmTicker = C_Timer.NewTicker(0.25, function()
			if db and db.enabled ~= false then
				pcall(Core.evaluate)
			end
		end)
	elseif not onCombat and cdmTicker then
		if cdmTicker.Cancel then cdmTicker:Cancel() end
		cdmTicker = nil
	end
end

-- Resolves client-localized names for all built-in + custom rules so non-English clients match smoothly.
function Core.rebuildNameCache()
	wipe(resolvedNames)
	wipe(resolvedGlowNames)

	local function indexRule(rule)
		local nMap = {}
		if type(rule.spellIds) == "table" then
			for _, id in ipairs(rule.spellIds) do
				local n = safeSpellName(id)
				if n and n ~= "" then nMap[P.normName(n)] = true end
			end
		end
		resolvedNames[rule.id] = nMap

		local gMap = {}
		if type(rule.glowSpellIds) == "table" then
			for _, id in ipairs(rule.glowSpellIds) do
				local n = safeSpellName(id)
				if n and n ~= "" then gMap[P.normName(n)] = true end
			end
		end
		resolvedGlowNames[rule.id] = gMap
	end

	hasExecuteRule, usesComboPoints, usesMana = false, false, false
	wipe(castableRules)
	overlayPollIds = nil
	local function indexList(list)
		for _, r in ipairs(list) do
			indexRule(r)
			for _, one in ipairs(r.againRules or {}) do indexRule(one) end
			if r.class == playerClass or r.class == "ALL" or not r.class then
				if r.trigger == "execute" then hasExecuteRule = true end
				if r.trigger == "combo_points" then usesComboPoints = true end
				if r.trigger == "resource_low" then usesMana = true end
				if r.usableAtLowHealth or (r.combatEvents and r.combatEvents.targetDodge) then castableRules[#castableRules + 1] = r end
			end
		end
	end
	indexList(ns.RULES)
	for _, one in ipairs(ns.KeepUp.spells()) do indexRule(one) end
	if db and type(db.customRules) == "table" then indexList(db.customRules) end
	if ns.AuraEngine and ns.AuraEngine.setResolvedGlowNames then
		ns.AuraEngine.setResolvedGlowNames(resolvedGlowNames)
	end
end

function Core.getRuleIcon(rule)
	if not rule then return "Interface\\Icons\\INV_Misc_QuestionMark" end
	if rule.iconSpellId then
		local tex = safeSpellIcon(rule.iconSpellId)
		if tex then return tex end
	end
	if type(rule.spellIds) == "table" and rule.spellIds[1] then
		local tex = safeSpellIcon(rule.spellIds[1])
		if tex then return tex end
	end
	return rule.fallbackIcon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- ---------------------------------------------------------------------------------------------
-- Sound alerts (throttled so overlapping rapid procs never spam audio)

function Core.playSound(soundId, force)
	if not db or (not db.soundEnabled and not force) then return end
	if not soundId or soundId == "none" then return end
	local t = now()
	local throttle = db.soundThrottle or 1.2
	if not force and (t - lastSoundAt) < throttle then return end

	local entry
	for _, s in ipairs(ns.SOUNDS) do
		if s.id == soundId then entry = s; break end
	end
	if not entry then return end

	local kitId = (entry.kit and SOUNDKIT and SOUNDKIT[entry.kit]) or entry.fallback
	if kitId and PlaySound then
		local ok = pcall(PlaySound, kitId, "SFX")
		if ok then lastSoundAt = t end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Live Buff Catcher (captures player buffs/procs seen during gameplay for 1-click custom rules!)

local function recordAuras(list, triggerType, t)
	local changed = false
	for i = 1, #list do
		local a = list[i]
		if a.name and a.name ~= "" then
			local key = a.spellId or P.normName(a.name)
			local entry
			for j = 1, #recentAuras do
				if recentAuras[j].key == key then entry = recentAuras[j]; break end
			end
			if not entry then
				entry = { key = key, spellId = a.spellId, name = a.name, duration = 0, trigger = triggerType, shortProc = false }
				recentAuras[#recentAuras + 1] = entry
			end
			entry.icon = a.icon or entry.icon or "Interface\\Icons\\INV_Misc_QuestionMark"
			entry.stacks = a.stacks or 0
			local duration = a.duration or 0
			if duration > 0 and duration ~= entry.duration then -- (0 also when the game hides it)
				entry.duration, entry.shortProc = duration, duration <= 180
				changed = true
			end
			if not entry.wasOnYou and not entry.onYou then
				entry.gainedAt = t
				changed = true
			end
			entry.onYou = true
		end
	end
	return changed
end

-- `hidden`: how many auras the game did not let us read. Then one that is missing may still be there.
local function recordRecentAuras(buffs, debuffs, hidden)
	local t = now()
	for i = 1, #recentAuras do
		local entry = recentAuras[i]
		entry.wasOnYou = entry.onYou
		if hidden == 0 then entry.onYou = false end
	end
	local changed = recordAuras(buffs, "buff", t)
	changed = recordAuras(debuffs, "debuff", t) or changed
	for i = 1, #recentAuras do
		if recentAuras[i].wasOnYou and not recentAuras[i].onYou then changed = true end
	end
	if not changed then return end
	table.sort(recentAuras, P.catcherOrder)
	for i = #recentAuras, RECENT_AURA_MAX + 1, -1 do recentAuras[i] = nil end
end

-- ---------------------------------------------------------------------------------------------
-- State Snapshot & Evaluation

-- Goes through a rule's spells (IDs or names) until one can be cast; the next three are what was found so
-- far. `waits`: the alert stays while the spell cools down.
local function readUsability(list, offCd, usable, castable, waits)
	for i = 1, #list do
		if waits or safeIsSpellOffCooldown(list[i]) then
			offCd = true
			local u, c = safeIsSpellUsable(list[i])
			usable = usable or u
			if c ~= nil then castable = castable or c end
			if c then break end
		end
	end
	return offCd, usable, castable
end

-- An alert that says "press this on your target" turns red while the target is too far away, as the game's button does. No
-- event tells of the distance, so it is asked for while such an alert is on. `act.far` is read by the pictures and the
-- button glow as they draw. `act.wait` is the spell while it cools down: the alert steps back and its key shows the countdown.
local markRange, noteCooldowns
do
	local AIMED = { target_type = true, execute = true, reactive = true, usable = true }
	local ticker

	local function tooFar(spells)
		local modern, old = C_Spell and C_Spell.IsSpellInRange, _G.IsSpellInRange
		local far = false
		for i = 1, #spells do
			local ok, near
			if modern then
				ok, near = pcall(modern, spells[i], "target")
			elseif old then
				local name = safeSpellName(spells[i])
				if name then ok, near = pcall(old, name, "target") end
			end
			if ok and not isSecret(near) then -- (nil: not learned, or a spell without a range)
				if near == true or near == 1 then return false end
				if near == false or near == 0 then far = true end
			end
		end
		return far
	end

	-- In a fight the game hides how long a cooldown is, but not that there is one, nor whether it is only the global one.
	-- That last answer is sure only while SPELL_UPDATE_COOLDOWN is sent, so it is kept from there.
	local onlyGlobal = {}
	local function coolsDown(id)
		if C_Spell and C_Spell.GetSpellCooldown then
			local ok, info = pcall(C_Spell.GetSpellCooldown, id)
			if ok and not isSecret(info) and type(info) == "table" then
				if not isSecret(info.isActive) and info.isActive ~= nil then
					if not info.isActive then return false end
					if onlyGlobal[id] == nil then
						onlyGlobal[id] = not isSecret(info.isOnGCD) and info.isOnGCD == true
					end
					return not onlyGlobal[id]
				end
			end
		end
		return not safeIsSpellOffCooldown(id)
	end

	function noteCooldowns()
		ns.cooldownRun = (ns.cooldownRun or 0) + 1 -- (the countdowns are set anew)
		if not (C_Spell and C_Spell.GetSpellCooldown) then return end
		for id in pairs(onlyGlobal) do
			local ok, info = pcall(C_Spell.GetSpellCooldown, id)
			if ok and not isSecret(info) and type(info) == "table" then
				onlyGlobal[id] = not isSecret(info.isOnGCD) and info.isOnGCD == true
			end
		end
	end

	-- The spell to count down, nil as long as one of them is ready
	local function waitsFor(spells)
		local wait
		for i = 1, #spells do
			if safeIsSpellKnown(spells[i]) then
				if not coolsDown(spells[i]) then return nil end
				wait = spells[i]
			end
		end
		return wait
	end

	function markRange(activations, real)
		local any = false
		for i = 1, #activations do
			local act = activations[i]
			local rule = act.rule
			if real and rule and AIMED[rule.trigger] and type(rule.spellIds) == "table" then
				any = true
				act.far = tooFar(rule.spellIds)
				act.wait = waitsFor(rule.spellIds)
			end
		end
		if any and not ticker and C_Timer and C_Timer.NewTicker then
			ticker = C_Timer.NewTicker(0.15, function() markRange(currentActivations, true) end)
		elseif not any and ticker then
			ticker:Cancel()
			ticker = nil
		end
	end
end

-- No event is sure to come when one of these can be cast (the target's health fell, the rage is there), so every health and
-- power event asks for them alone
local function castableChanged()
	for i = 1, #castableRules do
		local r = castableRules[i]
		local _, _, castable = readUsability(r.spellIds, false, false, nil)
		if (castable == true) ~= (lastCastable[r.id] == true) then return true end
	end
	return false
end

local function buildKnownAndUsable(tNow)
	local known, usable, offCooldown, castable = {}, {}, {}, {}
	local function checkRule(r)
		if r.class ~= playerClass and r.class ~= "ALL" and not r.custom then return end
		if r.trigger ~= "reactive" and r.trigger ~= "usable" and r.trigger ~= "execute" and r.trigger ~= "target_type" then
			return
		end
		local isKnown = false
		if type(r.spellIds) == "table" then
			for _, id in ipairs(r.spellIds) do
				if safeIsSpellKnown(id) then isKnown = true; break end
			end
		end
		known[r.id] = isKnown

		local isUsable = false
		local isCastable = nil
		local isOffCd = false
		if isKnown and (not reactiveSuppress[r.id] or reactiveSuppress[r.id] <= (tNow or 0)) then
			if type(r.spellIds) == "table" then
				isOffCd, isUsable, isCastable = readUsability(r.spellIds, isOffCd, isUsable, isCastable, r.trigger == "target_type")
			end
			if not isCastable and type(r.auraNames) == "table" then
				isOffCd, isUsable, isCastable = readUsability(r.auraNames, isOffCd, isUsable, isCastable, r.trigger == "target_type")
			end
		elseif not isKnown then
			isOffCd = true
		end
		usable[r.id] = isUsable
		castable[r.id] = isCastable
		offCooldown[r.id] = isOffCd
	end

	for _, r in ipairs(ns.RULES) do checkRule(r) end
	if db and type(db.customRules) == "table" then
		for _, r in ipairs(db.customRules) do checkRule(r) end
	end
	lastCastable = castable
	return known, usable, offCooldown, castable
end

-- The class's enabled rules with a picture, the most important first: those at the sides and those at the top / bottom
local function rulesBySide(class)
	local overrides = db and db.rules or {}
	local sides, crowns = {}, {}
	for _, raw in ipairs(ns.RULES) do
		if raw.class == class then
			local rule = P.effectiveRule(raw, overrides[raw.id])
			if rule.enabled and rule.position ~= "NONE" then
				if rule.position == "TOP" or rule.position == "BOTTOM" then
					crowns[#crowns + 1] = rule
				else
					sides[#sides + 1] = rule
				end
			end
		end
	end
	table.sort(sides, function(a, b) return a.priority > b.priority end)
	table.sort(crowns, function(a, b) return a.priority > b.priority end)
	return sides, crowns
end

-- A balanced mix of a class's procs: up to 2 side arcs + 1 top/bottom crown
local function buildShowcase(class, isFrozen)
	local list = {}
	local t = now()
	local sides, crowns = rulesBySide(class)

	local picked = {}
	if sides[1] then picked[#picked + 1] = sides[1] end
	if sides[2] then picked[#picked + 1] = sides[2] end
	if crowns[1] then picked[#picked + 1] = crowns[1] end
	if #picked < 3 and crowns[2] then picked[#picked + 1] = crowns[2] end
	if #picked < 3 and sides[3] then picked[#picked + 1] = sides[3] end
	table.sort(picked, function(a, b) return a.priority > b.priority end)

	local demos = isFrozen and { 12.0, 9.0, 6.0 } or { 9.5, 7.5, 5.5 }
	local demoDur = isFrozen and 12.0 or 10.0
	for i = 1, math.min(3, #picked) do
		local rule = picked[i]
		local rem = demos[i] or 8.0
		list[#list + 1] = {
			id = rule.id,
			rule = rule,
			name = rule.name,
			nameTr = rule.nameTr,
			icon = Core.getRuleIcon(rule),
			art = rule.art,
			position = rule.position,
			color = rule.color,
			stacks = rule.maxStacks > 1 and rule.maxStacks or 0,
			maxStacks = rule.maxStacks,
			remaining = rem,
			duration = demoDur,
			urgent = (not isFrozen) and (rem <= (db and db.urgencySeconds or 2.5)),
			frozen = isFrozen,
			noDrain = isFrozen,
			loopDrain = not isFrozen,
			stanceHint = rule.stanceHint,
			stanceHintTr = rule.stanceHintTr,
			sound = "none",
			showOverlay = true,
			showGlow = true,
			priority = rule.priority,
			triggeredAt = t,
		}
	end
	return list
end

-- Edit Mode: a picture on every side at once, in the class's own art, so the whole group can be seen while it is moved.
-- `strip`: what the proc strip shows meanwhile.
local function buildEditExamples()
	local sides, crowns = rulesBySide(playerClass)
	local side, crown = sides[1] and sides[1].art, nil
	for _, rule in ipairs(crowns) do
		if not crown and not ns.isIconFrame(rule.art, rule.position) then crown = rule.art end
	end
	crown = crown or side
	if ns.isIconFrame(crown, "TOP") then crown = ns.SIDE_FOR_CROWN[crown] end -- (those are not in the group)
	local list = { strip = buildShowcase(playerClass, true) }
	local function add(id, art, position, icon)
		list[#list + 1] = {
			id = id,
			art = art,
			icon = icon,
			position = position,
			stacks = 0,
			remaining = 12.0,
			duration = 12.0,
			frozen = true,
			noDrain = true,
			showOverlay = true,
		}
	end
	add("edit_BOTH", side or crown, "BOTH")
	add("edit_TOP", crown, "TOP")
	add("edit_BOTTOM", crown, "BOTTOM")
	for _, own in ipairs(ownPictures) do
		add(own.id, own.rule.art, own.rule.position, Core.getRuleIcon(own.rule))
		if own.rule.each then list[#list].each = { { remaining = 12.0 }, { remaining = 7.0 } } end
	end
	return list
end

local function buildMockPreview()
	local list = {}
	local t = now()
	local overrides = db and db.rules or {}

	-- Single rule preview takes precedence (uses the EXACT same frozen / looping rules as Live Preview!)
	if singlePreviewId then
		local raw = ns.RULE_BY_ID[singlePreviewId]
		if not raw and db and db.customRules then
			for _, cr in ipairs(db.customRules) do
				if cr.id == singlePreviewId then raw = cr; break end
			end
		end
		if raw then
			local rule = P.effectiveRule(raw, overrides[raw.id])
			local previewPos = rule.position
			if previewPos == "NONE" then
				if raw.position and raw.position ~= "NONE" then
					previewPos = raw.position
				else
					local st = ns.ART_BY_ID and ns.ART_BY_ID[rule.art]
					previewPos = (st and st.kind == "crown") and "TOP" or "BOTH"
				end
			end
			local isFrozen = (previewFrozen == true)
			local rem = isFrozen and 12.0 or 9.5
			local demoDur = isFrozen and 12.0 or 10.0
			list[1] = {
				id = rule.id,
				rule = rule,
				name = rule.name,
				nameTr = rule.nameTr,
				icon = Core.getRuleIcon(rule),
				art = rule.art,
				position = previewPos,
				each = rule.each and { { remaining = rem }, { remaining = rem - 5 } } or nil,
				color = rule.color,
				stacks = rule.maxStacks > 1 and rule.maxStacks or 0,
				maxStacks = rule.maxStacks,
				remaining = rem,
				duration = demoDur,
				urgent = false,
				frozen = isFrozen,
				noDrain = isFrozen,
				loopDrain = not isFrozen,
				stanceHint = rule.stanceHint,
				stanceHintTr = rule.stanceHintTr,
				sound = rule.sound,
				showOverlay = true,
				showGlow = true,
				priority = rule.priority,
				triggeredAt = t,
			}
			return list
		end
	end

	-- Full class showcase preview, so Live Preview and Spec Sets always demonstrate both side and top overlays cleanly!
	return buildShowcase((previewClass and previewClass ~= "ALL") and previewClass or playerClass, previewFrozen == true)
end

-- `lock`: "hidden" or "readable" on the pass where the game starts or stops hiding auras from addons (WoW Forever, at the
-- start and end of a fight). What leaves or enters the list then did not end or begin, the addon only lost or regained sight.
local function countProc(id, ...)
	local rule = ns.RULE_BY_ID[id]
	if not (rule and (rule.kept or rule.quiet)) then P.recordStat(sessionStats, id, ...) end
end

local function updateProcAnalytics(activations, lock)
	if testMode or singlePreviewId then return end
	local t = now()
	local nextMap = {}

	for i = 1, #activations do
		local act = activations[i]
		local prev = activePrev[act.id]
		local displayName = ns.isTr() and (act.nameTr or act.name) or act.name
		local expAt = (act.remaining and act.remaining > 0) and (t + act.remaining) or nil
		if not prev then
			-- Newly triggered proc!
			if lock ~= "readable" then
				countProc(act.id, displayName, "fired")
				Core.playSound(act.sound)
			end
			nextMap[act.id] = { triggeredAt = act.triggeredAt or t, expires = expAt, name = displayName }
		else
			local refreshed = expAt and prev.expires and (expAt > prev.expires + 0.5)
			nextMap[act.id] = {
				triggeredAt = refreshed and (act.triggeredAt or t) or prev.triggeredAt,
				expires = expAt or prev.expires,
				name = displayName,
			}
		end
	end

	-- Detect procs that vanished since last evaluation (compare against actual expiry wall-clock!)
	for id, prev in pairs(activePrev) do
		if not nextMap[id] and (lock == "hidden" or prev.unseen) then
			-- Out of sight: kept until it can be seen again or is over, so it is not counted a second time
			if lock ~= "readable" and not (prev.expires and prev.expires <= t) then
				prev.unseen = true
				nextMap[id] = prev
			end
		elseif not nextMap[id] then
			if prev.expires and (prev.expires - t) <= 0.45 then
				countProc(id, prev.name, "expired")
			else
				-- Consumed before natural expiry -> counts as used with reaction time!
				countProc(id, prev.name, "used", t - (prev.triggeredAt or t))
			end
		end
	end

	activePrev = nextMap
end

local function readTargetState()
	local exists = UnitExists and UnitExists("target") or false
	local hostile = exists and UnitCanAttack and UnitCanAttack("player", "target") or false
	local dead = exists and UnitIsDeadOrGhost and UnitIsDeadOrGhost("target") or false
	local hpPct = nil
	if exists and hostile and not dead and UnitHealth and UnitHealthMax then
		local ok1, hp = pcall(UnitHealth, "target")
		local ok2, maxHp = pcall(UnitHealthMax, "target")
		healthHidden = ok1 and isSecret(hp)
		if ok1 and ok2 and not isSecret(hp) and not isSecret(maxHp) and type(hp) == "number" and type(maxHp) == "number" and maxHp > 0 then
			hpPct = (hp / maxHp) * 100
		end
	end
	local ctype = nil
	if exists and UnitCreatureType then
		local ok, ct = pcall(UnitCreatureType, "target")
		if ok and (not isSecret(ct)) and type(ct) == "string" then ctype = ct end
	end
	return exists, hostile, dead, hpPct, ctype
end

local function readPlayerResources()
	local manaPct = 100
	if UnitPower and UnitPowerMax then
		local ok1, cur = pcall(UnitPower, "player", 0)
		local ok2, mx = pcall(UnitPowerMax, "player", 0)
		if ok1 and ok2 and not isSecret(cur) and not isSecret(mx) and type(cur) == "number" and type(mx) == "number" and mx > 0 then
			manaPct = (cur / mx) * 100
		end
	end
	local cp = 0
	if GetComboPoints then
		local ok, v = pcall(GetComboPoints, "player", "target")
		if ok and (not isSecret(v)) and type(v) == "number" then cp = v end
	elseif UnitPower then
		local ok, v = pcall(UnitPower, "player", 4)
		if ok and (not isSecret(v)) and type(v) == "number" then cp = v end
	end
	local stance = 0
	if GetShapeshiftForm then
		local ok, v = pcall(GetShapeshiftForm)
		if ok and (not isSecret(v)) and type(v) == "number" then stance = v end
	end
	return manaPct, cp, stance
end

local function collectNativeRuleList(list)
	if type(list) ~= "table" then return end
	local ae = ns.AuraEngine
	for i = 1, #list do
		local id = list[i].id
		if ae.handlesRule(id) then
			nativeHandledCache[id] = true
			if ae.getWatchedSpellIds then
				local w = ae.getWatchedSpellIds(id)
				if w then nativeWatchedCache[id] = w end
			end
		end
		if ae.handlesGlow and ae.handlesGlow(id) then
			nativeGlowHandledCache[id] = true
		end
	end
end

local function keybindOf(act)
	if ns.Glow and ns.Glow.getKeybindForRule then
		local key, spell = ns.Glow.getKeybindForRule(act.rule, resolvedGlowNames[act.id])
		return key, spell and safeSpellIcon(spell)
	end
	return ""
end

-- The countdown on the button of a paladin's Seal: from its cast until db.sealAgain seconds before its end. The player's own casts
-- can be read in a fight, the buff cannot; where it can, it has the last word.
local sealBySpell, sealOn, sealStart, sealEnds = nil, nil, 0, 0
local sealSeen = false -- (the buff of the last cast has been there)
-- Classic Era: a Judgement uses the Seal up. Then its button lights up in the fight until a Seal is on again.
local JUDGEMENT = 20271
local judged, judgedAt, judgedEnds = nil, 0, 0
local goneSeal, goneAt = nil, 0
local judgedLight = { showGlow = true, urgent = false }

local function showSealCountdown()
	local raw = ns.RULE_BY_ID.pal_seal
	local ends = sealEnds - db.sealAgain
	local on = sealOn and db.enabled ~= false and db.sealCountdown and now() < ends and P.effectiveRule(raw, db.rules and db.rules[raw.id]).enabled
	if on then ns.Glow.countdown("seal", sealOn, sealStart, ends - sealStart) else ns.Glow.countdown("seal", nil) end
end

local function setSeal(one, start, ends)
	if one == sealOn and math.abs(ends - sealEnds) < 0.3 then return end
	sealOn, sealStart, sealEnds = one, start, ends
	showSealCountdown()
end

local function sealOf(spellId)
	if not sealBySpell then
		sealBySpell = {}
		for _, one in ipairs(ns.RULE_BY_ID.pal_seal.againRules) do
			for _, id in ipairs(one.spellIds) do sealBySpell[id] = one end
		end
	end
	return sealBySpell[spellId]
end

local function onSealCast(spellId)
	local one = playerClass == "PALADIN" and sealOf(spellId)
	if one then
		sealSeen, judged = false, nil
		setSeal(one, now(), now() + one.estDuration)
	elseif spellId == JUDGEMENT and playerClass == "PALADIN" and (tonumber(GetBuildInfo and select(4, GetBuildInfo())) or 0) < 16000 then
		-- (the buff may have gone just before the game tells of the cast)
		local used = sealOn or (goneSeal and now() - goneAt < 0.6 and goneSeal)
		if not used then return end
		judged, judgedAt, judgedEnds = used, now(), sealEnds
		goneSeal = nil
		setSeal(nil, 0, 0)
		Core.evaluate()
	end
end

local function onSealAuras(buffs, readable)
	if playerClass ~= "PALADIN" or not readable then return end
	for _, aura in ipairs(buffs) do
		local id, ends, long = aura.spellId, aura.expirationTime, aura.duration
		local one = not isSecret(id) and id and sealOf(id)
		if one and not isSecret(ends) and not isSecret(long) and type(ends) == "number" and type(long) == "number" and long > 0 then
			-- (a look at the buffs right after the Judgement can still find the used one)
			if judged == one and now() - judgedAt < 1 and math.abs(ends - judgedEnds) < 0.3 then return end
			sealSeen, judged = true, nil
			return setSeal(one, ends - long, ends)
		end
	end
	-- (the buff comes a moment after the cast; once it was there it can go at any time: on Classic Era a Judgement uses it up)
	if sealOn and (sealSeen or now() - sealStart > 1.5) then
		goneSeal, goneAt = sealOn, now()
		setSeal(nil, 0, 0)
	end
end

local function sealToPress(inFight)
	if not (judged and inFight) or db.enabled == false then return nil end
	local raw = ns.RULE_BY_ID.pal_seal
	local eff = P.effectiveRule(raw, db.rules and db.rules[raw.id])
	if not (eff.enabled and eff.showGlow) then return nil end
	judgedLight.rule, judgedLight.glowRule, judgedLight.color = raw, judged, eff.color or raw.color
	return judgedLight
end

-- Returns "hidden" or "readable" when the game has just started or stopped hiding auras from addons
local function refreshAuras(t)
	local switched = nil
	local locked = aurasAreLocked()
	if locked ~= auraCache.locked then
		auraCache.locked = locked
		markAurasDirty()
		switched = locked and "hidden" or "readable"
	end
	if refreshPlayerAuras(t) then
		recordRecentAuras(auraCache.buffs, auraCache.debuffs, lastAuraSecretCount)
		ns.Shield.onAuras(auraCache.buffs, not locked)
		ns.Bars.onAuras(auraCache.buffs, not locked)
		ns.KeyLock.onAuras(auraCache.buffs, not locked)
		onSealAuras(auraCache.buffs, not locked)
		ns.KeepUp.onAuras(auraCache.buffs, not locked)
	end
	return switched
end

-- No event says that a buff you keep up has only its last seconds left (rule.pressAgain): look again then
local againDue = 0
local function wakeForAgain(activations, t)
	for _, act in ipairs(activations) do
		local wait = act.rule.pressAgain and act.remaining - act.rule.pressAgain or 0
		if wait > 0 and (againDue <= t or math.abs(againDue - t - wait) > 0.1) and C_Timer and C_Timer.After then
			againDue = t + wait
			C_Timer.After(wait + 0.02, function() pcall(Core.evaluate) end)
		end
	end
end

function Core.evaluate(forceCombat)
	if not db then return end
	local t = now()
	local isPreview = testMode or (singlePreviewId ~= nil)

	local inCombat
	if forceCombat ~= nil then
		inCombat = forceCombat and true or false
	else
		inCombat = combatFlag
			or (UnitAffectingCombat and UnitAffectingCombat("player"))
			or (InCombatLockdown and InCombatLockdown())
			or false
	end

	-- Edit Mode's examples give way to the real procs in a fight, and to a preview the player asks for
	local examples = (not inCombat) and (not isPreview) and db.enabled ~= false and editExamples or nil

	if ns.AuraEngine and ns.AuraEngine.isActive and ns.AuraEngine.isActive() then
		ns.AuraEngine.setCombatState(inCombat)
		ns.AuraEngine.setPaused(isPreview or examples ~= nil)
	end

	local activations
	if db.enabled == false and not isPreview then
		activations = {}
		wipe(activePrev)
	elseif isPreview then
		activations = buildMockPreview()
	elseif examples then
		activations = {} -- (while Edit Mode is open the game hands out made-up auras: they are not read)
	elseif db.combatOnly and not inCombat then
		-- Nothing is shown before a fight. Only what has to be known when it starts: the Live Buff Catcher's list, the
		-- game's own tracked buffs and the usual cast times.
		local switched = refreshAuras(t)
		collectCastTimeRules(auraCache.buffs, readCooldownManagerProcs(false))
		activations = {}
		updateProcAnalytics(activations, switched)
	else
		-- Prune expired combat-log reactive windows & spend suppressors
		for ruleId, win in pairs(reactiveWindows) do
			if not win.expires or win.expires <= t then
				reactiveWindows[ruleId] = nil
			end
		end
		for ruleId, untilT in pairs(reactiveSuppress) do
			if untilT <= t then reactiveSuppress[ruleId] = nil end
		end

		local switched = refreshAuras(t)
		local buffs, debuffs = auraCache.buffs, auraCache.debuffs

		local tExists, tHostile, tDead, tHpPct, tCreature = readTargetState()
		local tDebuffs = targetDebuffsFor(tExists and tHostile and not tDead, t)
		if ns.AuraEngine and ns.AuraEngine.onTargetChanged then
			ns.AuraEngine.onTargetChanged(tExists and tHostile and not tDead)
		end
		local manaPct, cp, stance = readPlayerResources()
		local known, usable, offCooldown, castable = buildKnownAndUsable(t)
		local srvOverlays = collectServerOverlaySpells()
		local cdmMap = readCooldownManagerProcs(false)
		local freeMap = collectFreeInstantRules()
		local castMap = collectCastTimeRules(buffs, cdmMap)
		local nativeHandled = nil
		local nativeGlowHandled = nil
		local nativeWatched = nil
		if ns.AuraEngine and ns.AuraEngine.isActive and ns.AuraEngine.isActive() then
			wipe(nativeHandledCache)
			wipe(nativeGlowHandledCache)
			wipe(nativeWatchedCache)
			nativeHandled = nativeHandledCache
			nativeGlowHandled = nativeGlowHandledCache
			nativeWatched = nativeWatchedCache
			collectNativeRuleList(ns.RULES)
			collectNativeRuleList(db.customRules)
		end

		local state = {
			now = t,
			inCombat = inCombat,
			playerClass = playerClass,
			stance = stance,
			manaPct = manaPct,
			comboPoints = cp,
			targetExists = tExists,
			targetHostile = tHostile,
			targetDead = tDead,
			targetHpPct = tHpPct,
			targetCreatureType = tCreature,
			playerBuffs = buffs,
			playerDebuffs = debuffs,
			targetDebuffs = tDebuffs,
			reactiveWindows = reactiveWindows,
			serverOverlaySpells = srvOverlays,
			cdmActiveRules = cdmMap,
			freeInstantRules = freeMap,
			castTimeRules = castMap,
			auraEngineRules = nativeHandled,
			auraEngineGlowRules = nativeGlowHandled,
			auraEngineWatched = nativeWatched,
			usableSpells = usable,
			castableSpells = castable,
			offCooldownSpells = offCooldown,
			knownSpells = known,
			resolvedNames = resolvedNames,
			resolvedGlowNames = resolvedGlowNames,
			customRules = db.customRules,
		}

		activations = P.evaluateRules(ns.RULES, db.rules, state, db)
		wakeForAgain(activations, t)
		for i = 1, #activations do
			local act = activations[i]
			if act.icon == act.rule.fallbackIcon or not act.icon then
				act.icon = Core.getRuleIcon(act.rule)
			end
		end
		updateProcAnalytics(activations, switched)
	end

	currentActivations = activations
	markRange(activations, not isPreview)

	if ns.Overlay and ns.Overlay.render then
		ns.Overlay.render(activations, db, keybindOf, isPreview, examples)
	end
	local bars, whose = nil, testMode and previewClass and previewClass ~= "ALL" and previewClass or playerClass
	if testMode or examples then
		bars = "example"
	elseif db.enabled ~= false and not isPreview and (inCombat or not db.combatOnly) then
		bars = "live"
	end
	ns.Shield.render(bars, whose)
	ns.Bars.render(bars, whose)
	if ns.CursorHUD and ns.CursorHUD.render then
		local mousePreview = isPreview or ((not inCombat) and ns.UI and ns.UI.isMouseTabOpen and ns.UI.isMouseTabOpen()) or false
		ns.CursorHUD.render(P.procsOf(activations), db, playerClass, inCombat, mousePreview)
	end
	if ns.Glow and ns.Glow.apply then
		local seal = not isPreview and sealToPress(inCombat)
		local lights = not isPreview and ns.KeepUp.lights(inCombat) or {}
		-- (each a light on a button and nothing else)
		local procs = #activations
		if seal then activations[#activations + 1] = seal end
		for _, light in ipairs(lights) do activations[#activations + 1] = light end
		ns.Glow.apply(activations, db, resolvedGlowNames)
		for i = #activations, procs + 1, -1 do activations[i] = nil end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Public Actions & Rule Management

-- The frames with a buff's icon in them, each with a place of its own: { id, rule, nth }
function Core.ownPictures() return ownPictures end
function Core.ownRank(ruleId) return ownRanks[ruleId] or 1 end

local function findOwnPictures()
	ownPictures = P.ownPictures(ns.RULES, db.customRules, db, playerClass, ns.isIconFrame)
	wipe(ownRanks)
	for _, own in ipairs(ownPictures) do ownRanks[own.id] = own.nth end
end

function Core.changed()
	if not db then return end
	ns.setPressAgain(db.sealAgain)
	showSealCountdown()
	ns.KeepUp.applySettings()
	findOwnPictures()
	if db.enabled == false and (testMode or singlePreviewId) then
		testMode = false
		previewClass = nil
		singlePreviewId = nil
		if ns.UI and ns.UI.onPreviewEnded then ns.UI.onPreviewEnded() end
	end
	ns.Bars.recount(db)
	ns.Camera.applySettings(db)
	if ns.Overlay and ns.Overlay.applySettings then
		ns.Overlay.applySettings(db)
	end
	ns.Shield.applySettings(db)
	if ns.AuraEngine and ns.AuraEngine.applySettings then
		ns.AuraEngine.applySettings(db)
	end
	ns.Bars.applySettings(db)
	ns.KeyLock.sync(db)
	if ns.EditMode and ns.EditMode.changed then ns.EditMode.changed() end
	if editExamples then editExamples = buildEditExamples() end -- (another picture may have been chosen)
	Core.syncBlizzardCdmVisibility()
	Core.evaluate()
	if ns.UI and ns.UI.refreshPreviewBar then ns.UI.refreshPreviewBar() end
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

-- The game's Edit Mode opened or closed (EditMode.lua)
function Core.setEditMode(on)
	editExamples = on and buildEditExamples() or nil
	ns.Camera.setEditMode(on)
	ns.Overlay.setEditMode(on)
	ns.Shield.applySettings(db) -- (back to their places, if Edit Mode was closed in the middle of a drag)
	ns.Bars.applySettings(db)
	markAurasDirty()
	Core.evaluate()
end

function Core.isPreviewActive()
	return testMode or (singlePreviewId ~= nil)
end

function Core.setPreviewFrozen(on)
	previewFrozen = on and true or false
	Core.evaluate()
	if ns.UI and ns.UI.refreshPreviewBar then ns.UI.refreshPreviewBar() end
end

function Core.togglePreviewFreeze()
	Core.setPreviewFrozen(not previewFrozen)
end

local function isCombatLockedForPreview()
	return combatFlag
		or (InCombatLockdown and InCombatLockdown())
		or (UnitAffectingCombat and UnitAffectingCombat("player"))
		or false
end

function Core.setTestMode(on, cls)
	if on and isCombatLockedForPreview() then
		Print(L("Savaş sırasında önizleme açılamaz.", "Preview cannot be started during combat."))
		return false
	end
	testMode = on and true or false
	previewClass = testMode and cls or nil
	if testMode then previewFrozen = true end
	singlePreviewId = nil
	Core.evaluate()
	if ns.UI and ns.UI.refreshPreviewBar then ns.UI.refreshPreviewBar() end
	if not testMode and ns.UI and ns.UI.onPreviewEnded then
		ns.UI.onPreviewEnded()
	end
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
	return true
end

function Core.stopPreview()
	local wasActive = testMode or (singlePreviewId ~= nil)
	testMode = false
	previewClass = nil
	singlePreviewId = nil
	if wasActive then Core.evaluate() end
	if ns.UI and ns.UI.onPreviewEnded then ns.UI.onPreviewEnded() end
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

function Core.togglePreview(cls)
	if Core.isPreviewActive() then
		Core.stopPreview()
		return true
	else
		if isCombatLockedForPreview() then
			Print(L("Savaş sırasında önizleme açılamaz.", "Preview cannot be started during combat."))
			return false
		end
		if ns.UI and ns.UI.hideForPreview then
			ns.UI.hideForPreview(L("Bitir / Panele Dön", "Stop / Back to Panel"))
		end
		return Core.setTestMode(true, cls)
	end
end

function Core.toggleScreenshotMode(cls)
	if Core.isPreviewActive() then
		Core.stopPreview()
		Print(L("Ekran görüntüsü modu KAPALI.", "Screenshot showcase mode OFF."))
		return true
	else
		if isCombatLockedForPreview() then
			Print(L("Savaş sırasında ekran görüntüsü modu açılamaz.", "Screenshot showcase mode cannot be started during combat."))
			return false
		end
		if ns.UI and ns.UI.hideAllForScreenshot then
			ns.UI.hideAllForScreenshot()
		end
		Core.setTestMode(true, cls)
		Print(L("Temiz Ekran Görüntüsü modu AÇIK (100% sabit, bar gizli — çıkmak için /sf ss veya /sf).",
			"Clean Screenshot mode ON (100% frozen, bar hidden — type /sf ss or /sf to exit)."))
		return true
	end
end

function Core.previewRule(ruleId)
	if not ruleId then return false end
	if isCombatLockedForPreview() then
		Print(L("Savaş sırasında önizleme açılamaz.", "Preview cannot be started during combat."))
		return false
	end
	testMode = false
	previewClass = nil
	previewFrozen = true
	singlePreviewId = ruleId
	local raw = ns.RULE_BY_ID[ruleId]
	if not raw and db and db.customRules then
		for _, cr in ipairs(db.customRules) do
			if cr.id == ruleId then raw = cr; break end
		end
	end
	if raw then
		local eff = P.effectiveRule(raw, db and db.rules and db.rules[ruleId])
		Core.playSound(eff.sound, true)
	end
	Core.evaluate()
	if ns.UI and ns.UI.refreshPreviewBar then ns.UI.refreshPreviewBar() end
end

function Core.setRuleOverride(ruleId, field, value)
	if not db or not ruleId then return end
	if type(db.rules) ~= "table" then db.rules = {} end
	if type(db.rules[ruleId]) ~= "table" then db.rules[ruleId] = {} end
	db.rules[ruleId][field] = value
	if field == "art" and type(db.activeSpecSet) == "table" then
		local raw = ns.RULE_BY_ID[ruleId]
		if raw and raw.class then db.activeSpecSet[raw.class] = nil end
	end
	Core.changed()
end

function Core.setRuleOverrides(ruleId, patch, skipChanged)
	if not db or not ruleId or type(patch) ~= "table" then return end
	if type(db.rules) ~= "table" then db.rules = {} end
	if type(db.rules[ruleId]) ~= "table" then db.rules[ruleId] = {} end
	for k, v in pairs(patch) do
		db.rules[ruleId][k] = v
	end
	if patch.art ~= nil and type(db.activeSpecSet) == "table" then
		local raw = ns.RULE_BY_ID[ruleId]
		if raw and raw.class then db.activeSpecSet[raw.class] = nil end
	end
	if not skipChanged then Core.changed() end
end

function Core.clearRuleOverride(ruleId, field, skipChanged)
	if not db or not ruleId or type(db.rules) ~= "table" then return end
	local r = db.rules[ruleId]
	if type(r) ~= "table" then return end
	if field then
		r[field] = nil
	else
		db.rules[ruleId] = nil
	end
	if (not field or field == "art") and type(db.activeSpecSet) == "table" then
		local raw = ns.RULE_BY_ID[ruleId]
		if raw and raw.class then db.activeSpecSet[raw.class] = nil end
	end
	if not skipChanged then Core.changed() end
end

-- Assigns a spec build's harmonious 3-color multi-proc palette (color, color2, color3) across a class's rules
-- so overlapping procs (e.g. Fingers of Frost + Shatter Frozen + Clearcasting) belong to the build's theme
-- while staying vividly distinct on the action bar & mini crystal pips!
local function assignSpecPalette(classId, chosen)
	if not (db and type(chosen) == "table" and type(chosen.color) == "table") then return end
	if type(db.rules) ~= "table" then db.rules = {} end
	local c1 = chosen.color
	local c2 = chosen.color2 or c1
	local c3 = chosen.color3 or c2

	local topPrioId, topPrio = nil, -1
	for _, r in ipairs(ns.RULES) do
		if r.class == classId and not r.kept and (r.priority or 0) > topPrio then
			topPrio = r.priority or 0
			topPrioId = r.id
		end
	end

	local reactIdx, utilIdx = 0, 0
	for _, r in ipairs(ns.RULES) do
		if r.class == classId and not r.kept then
			if type(db.rules[r.id]) ~= "table" then db.rules[r.id] = {} end
			local pos = db.rules[r.id].position or r.position
			local picked
			if not ns.setSuits(chosen, r) then
				picked = r.color or c1
			elseif r.id == topPrioId then
				picked = c1
			elseif r.trigger == "target_debuff" or r.category == "reactive" or r.category == "execute" then
				reactIdx = reactIdx + 1
				picked = (reactIdx % 2 == 1) and c2 or c3
			elseif pos == "TOP" or pos == "BOTTOM" then
				utilIdx = utilIdx + 1
				picked = (utilIdx % 2 == 1) and c3 or c2
			else
				picked = c1
			end
			db.rules[r.id].color = { picked[1], picked[2], picked[3] }
		end
	end
end

-- The pictures of a set on the rules of its class (a proc of another build keeps its own, see ns.setSuits)
local function assignSpecArt(classId, chosen)
	local sideIdx, crownIdx = 0, 0
	for _, r in ipairs(ns.RULES) do
		if r.class == classId and not r.kept then
			if type(db.rules[r.id]) ~= "table" then db.rules[r.id] = {} end
			local pos = db.rules[r.id].position or r.position
			if pos ~= "NONE" then
				local isHoriz = (pos == "TOP" or pos == "BOTTOM")
				if r.keepArt or not ns.setSuits(chosen, r) then
					db.rules[r.id].art = r.art
				elseif isHoriz then
					crownIdx = crownIdx + 1
					db.rules[r.id].art = (crownIdx == 1) and chosen.crown or (chosen.crownAlt or r.art)
				elseif chosen.both and pos == "BOTH" then
					db.rules[r.id].art = chosen.side -- (a class set is for every build: the main proc of each has its picture)
				else
					sideIdx = sideIdx + (chosen.both and 2 or 1)
					db.rules[r.id].art = (sideIdx == 1) and chosen.side or (sideIdx == 2 and (chosen.sideAlt or r.art) or r.art)
				end
			end
		end
	end
end

-- Applies a 1-click Class & Spec visual theme set (e.g. Mage Frost / Fire / Arcane / Frostfire)
-- using DISTINCT primary/secondary visuals, build-tailored 3-color multi-proc palette, AND build glow style!
function Core.applySpecSet(classId, specId)
	if not db then return false end
	local sets = ns.SPEC_SETS and ns.SPEC_SETS[classId]
	if type(sets) ~= "table" then return false end
	local chosen
	for _, s in ipairs(sets) do
		if s.id == specId then chosen = s; break end
	end
	if not chosen then return false end

	if type(db.rules) ~= "table" then db.rules = {} end
	if type(db.activeSpecSet) ~= "table" then db.activeSpecSet = {} end
	db.activeSpecSet[classId] = specId

	assignSpecArt(classId, chosen)
	assignSpecPalette(classId, chosen)
	if chosen.glowStyle then
		db.glowStyle = chosen.glowStyle
	end

	log("Applied spec set: " .. classId .. "/" .. specId)
	Core.changed()
	return true
end

function Core.addCustomRule(spec)
	if not db or type(spec) ~= "table" then return nil end
	if type(db.customRules) ~= "table" then db.customRules = {} end
	local id = "custom_" .. tostring(math.floor(now() * 100)) .. "_" .. tostring(#db.customRules + 1)
	local ids, names = P.parseCustomInput(spec.auraInput or "")
	if spec.spellId and type(spec.spellId) == "number" then
		ids[#ids + 1] = spec.spellId
	end
	if spec.auraName and spec.auraName ~= "" then
		names[#names + 1] = spec.auraName
	end
	local glowIds, glowNames = P.parseCustomInput(spec.glowInput or "")
	-- Auto-resolve name-only custom entries to numeric spell IDs so native WoW Forever 1.60 AuraEngine tracks them in combat!
	local function resolveNamesIntoIds(nameList, idList)
		local have = {}
		for i = 1, #idList do have[idList[i]] = true end
		for i = 1, #nameList do
			local nm = nameList[i]
			local sid = nil
			if C_Spell and C_Spell.GetSpellInfo then
				local ok, info = pcall(C_Spell.GetSpellInfo, nm)
				if ok and (not isSecret(info)) and type(info) == "table" and (not isSecret(info.spellID)) and type(info.spellID) == "number" and info.spellID > 0 then
					sid = info.spellID
				end
			end
			if (not sid) and GetSpellInfo then
				local ok, _, _, _, _, _, _, s = pcall(GetSpellInfo, nm)
				if ok and (not isSecret(s)) and type(s) == "number" and s > 0 then sid = s end
			end
			if sid and not have[sid] then
				have[sid] = true
				idList[#idList + 1] = sid
			end
		end
	end
	resolveNamesIntoIds(names, ids)
	resolveNamesIntoIds(glowNames, glowIds)
	local label = (spec.name and strtrim(spec.name) ~= "" and strtrim(spec.name))
		or names[1] or (ids[1] and (safeSpellName(ids[1]) or ("Spell #" .. ids[1]))) or "Custom Proc"

	local rule = {
		id = id,
		custom = true,
		class = spec.class or "ALL",
		category = "proc",
		trigger = spec.trigger or "buff",
		name = label,
		nameTr = label,
		desc = "Custom tracked spell/aura.",
		descTr = "Özel takip edilen büyü/aura.",
		spellIds = ids,
		auraNames = names,
		glowSpellIds = glowIds,
		glowSpellNames = glowNames,
		iconSpellId = ids[1],
		fallbackIcon = spec.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
		art = spec.art or "arcane",
		position = spec.position or "BOTH",
		color = spec.color or { 0.45, 0.80, 1.00 },
		sound = spec.sound or "none",
		minStacks = tonumber(spec.minStacks) or 0,
		priority = 95,
		defaultEnabled = true,
	}
	db.customRules[#db.customRules + 1] = rule
	wipe(cdmCache)
	if ns.AuraEngine and ns.AuraEngine.registerRule then
		ns.AuraEngine.registerRule(rule, db, 0.56)
	end
	Core.rebuildNameCache()
	log("Added custom rule: " .. label)
	Core.changed()
	return rule
end

function Core.removeCustomRule(ruleId)
	if not db or type(db.customRules) ~= "table" then return false end
	for i = #db.customRules, 1, -1 do
		if db.customRules[i].id == ruleId then
			table.remove(db.customRules, i)
			if db.rules then db.rules[ruleId] = nil end
			db.ownPlaces[ruleId], db.ownSizes[ruleId] = nil, nil
			for _, places in pairs(db.overlayPlaces) do
				if type(places.own) == "table" then places.own[ruleId] = nil end
			end
			wipe(cdmCache)
			if ns.AuraEngine and ns.AuraEngine.removeRule then
				ns.AuraEngine.removeRule(ruleId)
			end
			Core.rebuildNameCache()
			Core.changed()
			return true
		end
	end
	return false
end

function Core.resetStats()
	wipe(sessionStats)
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

function Core.resetPositions()
	if not db then return end
	db.overlayOffsetX = 0
	db.overlayOffsetY = 0
	db.overlaySpread = 128
	db.overlayScale = 1.0
	db.overlayScaleBase = 1.0
	db.ownPlaces, db.ownSizes, db.barRows = {}, {}, {}
	db.picturePlaces, db.pictureSizes, db.sidesApart = {}, {}, false
	db.stripPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -135 }
	db.mainPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }
	if ns.UI and ns.UI.restoreMainPosition then ns.UI.restoreMainPosition() end
	Core.changed()
end

-- ---------------------------------------------------------------------------------------------
-- Reactive Detector via UNIT_COMBAT + UNIT_SPELLCAST_SUCCEEDED (100% legal on WoW Forever 1.60 / Classic / Midnight;
-- never registers restricted COMBAT_LOG_EVENT_UNFILTERED!).

local function openReactiveRules(eventFlag, destName)
	local t = now()
	local opened = false
	local maxWin = 5.0
	for _, raw in ipairs(ns.RULES) do
		if raw.class == playerClass and raw.trigger == "reactive" and raw.combatEvents and raw.combatEvents[eventFlag] then
			local w = raw.window or 5.0
			if w > maxWin then maxWin = w end
			reactiveWindows[raw.id] = {
				expires = t + w,
				triggeredAt = t,
				targetName = destName,
			}
			reactiveSuppress[raw.id] = nil
			opened = true
		end
	end
	if opened then
		Core.evaluate()
		if C_Timer and C_Timer.After then
			C_Timer.After(maxWin + 0.1, function() pcall(Core.evaluate) end)
		end
	end
end

-- Another target: what the old one dodged opens nothing on this one
local function closeTargetWindows()
	for _, raw in ipairs(ns.RULES) do
		if reactiveWindows[raw.id] and raw.combatEvents and raw.combatEvents.targetDodge then
			reactiveWindows[raw.id] = nil
			if activePrev[raw.id] then activePrev[raw.id].expires = now() end -- (gone, but not used)
		end
	end
end

local function consumeReactiveOnCast(spellId, spellName)
	local t = now()
	local norm = P.normName(spellName)
	local changed = false
	for ruleId, win in pairs(reactiveWindows) do
		local raw = ns.RULE_BY_ID[ruleId]
		if raw then
			local hit = false
			if spellId and type(raw.spellIds) == "table" then
				for _, id in ipairs(raw.spellIds) do
					if id == spellId then hit = true; break end
				end
			end
			if not hit and norm ~= "" then
				if resolvedNames[ruleId] and resolvedNames[ruleId][norm] then
					hit = true
				elseif type(raw.auraNames) == "table" then
					for _, n in ipairs(raw.auraNames) do
						if P.normName(n) == norm then hit = true; break end
					end
				end
			end
			if hit then
				P.recordStat(sessionStats, ruleId, ns.isTr() and raw.nameTr or raw.name, "used", t - (win.triggeredAt or t))
				reactiveWindows[ruleId] = nil
				reactiveSuppress[ruleId] = t + 0.25
				activePrev[ruleId] = nil
				changed = true
			end
		end
	end
	if changed then Core.evaluate() end
end

local function onUnitCombat(unit, action, flag, _, school)
	if hasSecret(unit, action) or not unit or not action then return end
	if unit == "player" then ns.Bars.onHit(action, flag, school) end
	if unit == "target" and action == "DODGE" then
		-- Only open Overpower if we are actually in combat against a hostile enemy target!
		local inC = combatFlag or (UnitAffectingCombat and UnitAffectingCombat("player"))
		if not inC then return end
		if UnitCanAttack and not UnitCanAttack("player", "target") then return end
		openReactiveRules("targetDodge", "target")
	elseif unit == "player" then
		if action == "DODGE" then openReactiveRules("playerDodge", "player")
		elseif action == "PARRY" then openReactiveRules("playerParry", "player")
		elseif action == "BLOCK" then openReactiveRules("playerBlock", "player")
		end
	end
end

local function onSpellcastSucceeded(unit, _, spellId)
	if isSecret(unit) or isSecret(spellId) then return end
	if not spellId then return end
	if unit == "player" or unit == "pet" then ns.Shield.onCast(spellId) end
	if unit ~= "player" then return end
	ns.Bars.onCast(spellId)
	onSealCast(spellId)
	ns.KeepUp.onCast(spellId)
	consumeReactiveOnCast(spellId, safeSpellName(spellId))
end

-- ---------------------------------------------------------------------------------------------
-- Event Dispatcher & Block Guard

local frame = CreateFrame("Frame")
local handlers = {}
local function on(event, fn)
	handlers[event] = fn
	pcall(frame.RegisterEvent, frame, event)
end
local function onUnit(event, unit1, unit2, fn)
	handlers[event] = fn
	if frame.RegisterUnitEvent then
		local ok = pcall(frame.RegisterUnitEvent, frame, event, unit1, unit2)
		if ok then return end
	end
	pcall(frame.RegisterEvent, frame, event)
end
Core.on = on

frame:SetScript("OnEvent", function(_, event, ...)
	local fn = handlers[event]
	if not fn then return end
	local ok, err = pcall(fn, ...)
	if not ok then
		log("ERROR (" .. event .. "): " .. tostring(err))
		Print("Error (" .. event .. "): " .. tostring(err))
	end
end)

local function onBlocked(kind, addon, fn)
	if isSecret(addon) or addon ~= ADDON then return end
	local fnStr = isSecret(fn) and "<secret>" or tostring(fn)
	local combat = InCombatLockdown and InCombatLockdown()
	log("BLOCKED (" .. tostring(kind) .. "): " .. fnStr .. " [combat=" .. (combat and "yes" or "no") .. "]")
	if debugstack then
		local ok, stack = pcall(debugstack, 2, 6, 0)
		if ok and (not isSecret(stack)) and type(stack) == "string" then log("  " .. stack:gsub("\n", " | ")) end
	end
	if combat or now() - lastBlockedSay < 30 then return end
	lastBlockedSay = now()
	Print(L("Oyun şu işlemi engelledi: ", "The game blocked this call: ") .. fnStr)
end

-- ---------------------------------------------------------------------------------------------
-- Slash Commands (/sf and /spellforever)

local function showReloadPopup()
	if not StaticPopupDialogs then return end
	StaticPopupDialogs["SPELLFOREVER_RELOAD"] = {
		text = T(L("Dil değişikliğinin tam uygulanması için arayüz yeniden yüklensin mi?",
			"Reload the UI now to apply the language change everywhere?")),
		button1 = T(L("Yeniden Yükle", "Reload")),
		button2 = T(L("Sonra", "Later")),
		OnAccept = function() if ReloadUI then ReloadUI() end end,
		timeout = 0, whileDead = true, hideOnEscape = true,
	}
	if StaticPopup_Show then StaticPopup_Show("SPELLFOREVER_RELOAD") end
end
Core.showReloadPopup = showReloadPopup

function Core.rescanActionBars()
	if InCombatLockdown and InCombatLockdown() then
		pendingCombatGlowScan = true
		pendingCombatEnumMode = true
		Print(L(
			"Savaş bitince aksiyon barları tam yeniden taranacak.",
			"Full action bar rescan queued for when combat ends."
		))
		return
	end
	if ns.Glow and ns.Glow.scanButtons then ns.Glow.scanButtons(true) end
	if ns.AuraEngine and ns.AuraEngine.syncButtonGlows then
		ns.AuraEngine.syncButtonGlows(db, resolvedGlowNames)
	end
	Core.evaluate()
	local st = (ns.Glow and ns.Glow.getDiscoveryStats) and ns.Glow.getDiscoveryStats() or {}
	db.walkAtLogin = (st.enum or 0) > 0 or nil
	Print(format(L(
		"Aksiyon barları yeniden tarandı: %d buton (Blizz:%d LAB:%d UI:%d Keşif:%d | Kütüphane:%s).",
		"Action bars rescanned: %d buttons (Blizz:%d LAB:%d UI:%d Enum:%d | Libs:%s)."
	), st.total or 0, st.blizz or 0, st.lab or 0, st.named3p or 0, st.enum or 0, tostring(st.libs or "-")))
end

local function onSlash(raw)
	local cmd, rest = strtrim(raw or ""):match("^(%S*)%s*(.*)$")
	cmd = (cmd or ""):lower()
	rest = strtrim(rest or ""):lower()

	if cmd == "" or cmd == "pencere" or cmd == "window" or cmd == "config" then
		if ns.UI and ns.UI.toggle then ns.UI.toggle() else Print("v" .. ns.VERSION) end
	elseif cmd == "test" or cmd == "preview" or cmd == "onizle" then
		if Core.togglePreview() then
			Print(Core.isPreviewActive()
				and L("Canlı önizleme AÇIK (100% sabit — kapatmak için /sf test veya üst bar).", "Live preview ON (100% frozen — /sf test or top bar to stop).")
				or L("Canlı önizleme KAPALI.", "Live preview OFF."))
		end
	elseif cmd == "ss" or cmd == "screenshot" or cmd == "sabitle" then
		Core.toggleScreenshotMode()
	elseif cmd == "on" or cmd == "ac" then
		db.enabled = true
		Core.changed()
		Print(L("Spell Forever AÇIK.", "Spell Forever ON."))
	elseif cmd == "off" or cmd == "kapat" then
		db.enabled = false
		Core.changed()
		Print(L("Spell Forever KAPALI.", "Spell Forever OFF."))
	elseif cmd == "lang" and (rest == "tr" or rest == "en") then
		db.lang, ns.lang = rest, rest
		ns.setBindingNames()
		Print(L("Dil Türkçe olarak ayarlandı.", "Language set to English."))
		showReloadPopup()
	elseif cmd == "harf" then
		db.realLetters = not db.realLetters
		ns.realLetters = db.realLetters
		ns.setBindingNames()
		Core.changed()
		Print(L("Gerçek Türkçe harfler: ", "Native Turkish letters: ") .. tostring(db.realLetters))
	elseif cmd == "cursor" or cmd == "mouse" then
		db.cursorEnabled = not db.cursorEnabled
		Core.changed()
		Print(db.cursorEnabled
			and L("Mouse HUD AÇIK.", "Mouse HUD ON.")
			or L("Mouse HUD KAPALI.", "Mouse HUD OFF."))
	elseif cmd == "minimap" then
		if ns.UI and ns.UI.showMinimapButton then ns.UI.showMinimapButton(db.minimapShown == false) end
	elseif cmd == "reset" then
		Core.resetPositions()
		Print(L("Konumlar ve ölçek varsayılana sıfırlandı.", "Positions and scale reset to defaults."))
	elseif cmd == "scan" or cmd == "rescan" or cmd == "tara" then
		Core.rescanActionBars()
	elseif cmd == "debug" or cmd == "tani" then
		local buffs, secB = scanUnitAuras("player", "HELPFUL")
		local debuffs, secD = scanUnitAuras("player", "HARMFUL")
		local srv = collectServerOverlaySpells()
		local cdm = readCooldownManagerProcs(true)
		local aeCount = (ns.AuraEngine and ns.AuraEngine.isActive and ns.AuraEngine.isActive()) and ns.AuraEngine.getRegisteredCount() or 0
		local aeGlows = (ns.AuraEngine and ns.AuraEngine.getNativeGlowCount) and ns.AuraEngine.getNativeGlowCount() or 0
		local st = (ns.Glow and ns.Glow.getDiscoveryStats) and ns.Glow.getDiscoveryStats() or {}
		local inC = combatFlag or (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false
		Print(format("class=%s enabled=%s combatOnly=%s inCombat=%s ov=%s icons=%s glow=%s ae=%d nativeGlows=%d btns=%d(B:%d/L:%d/U:%d/E:%d) locked=%s active=%d secret=%d",
			tostring(playerClass), tostring(db.enabled), tostring(db.combatOnly == true), tostring(inC),
			tostring(db.overlayEnabled ~= false), tostring(Core.procIcons()), tostring(db.glowEnabled ~= false),
			aeCount, aeGlows,
			st.total or 0, st.blizz or 0, st.lab or 0, st.named3p or 0, st.enum or 0,
			tostring(aurasAreLocked()), #currentActivations, (secB or 0) + (secD or 0)))
		Print("Shield: " .. (ns.Shield.state() or "not loaded, restart the game"))
		Print("Camera: " .. ns.Camera.state())
		Print("Bars: " .. (ns.Bars.state() or "not loaded, restart the game"))
		local bNames = {}
		for i = 1, #buffs do
			local stStr = (buffs[i].stacks and buffs[i].stacks > 0) and (" x" .. tostring(buffs[i].stacks)) or ""
			bNames[#bNames + 1] = (buffs[i].name or "?") .. "(#" .. tostring(buffs[i].spellId or "?") .. stStr .. ")"
		end
		Print("Buffs(" .. #buffs .. "): " .. (#bNames > 0 and table.concat(bNames, ", ") or "-"))
		local rNames = {}
		for i = 1, #recentAuras do
			local ra = recentAuras[i]
			if ra.shortProc or (ra.duration and ra.duration > 0 and ra.duration <= 180) then
				local stStr = (ra.stacks and ra.stacks > 0) and (" x" .. tostring(ra.stacks)) or ""
				rNames[#rNames + 1] = (ra.name or "?") .. "(#" .. tostring(ra.spellId or "?") .. stStr .. " " .. tostring(math.floor((ra.duration or 0) + 0.5)) .. "s)"
				if #rNames >= 10 then break end
			end
		end
		Print("RecentProcs(" .. #rNames .. "): " .. (#rNames > 0 and table.concat(rNames, ", ") or "-"))
		if ns.AuraEngine and ns.AuraEngine.getDebugInfo then
			if rest ~= "" then
				Print("AE[" .. rest .. "]: " .. tostring(ns.AuraEngine.getDebugInfo(rest)))
			elseif playerClass == "MAGE" then
				Print("AE[fof]: " .. tostring(ns.AuraEngine.getDebugInfo("mage_fingers_of_frost")))
				Print("AE[shatter]: " .. tostring(ns.AuraEngine.getDebugInfo("mage_shatter_frozen")))
			end
		end
		if UnitExists and UnitExists("target") then
			local tDeb = scanUnitAuras("target", "HARMFUL")
			local tdNames = {}
			for i = 1, #tDeb do
				local stStr = (tDeb[i].stacks and tDeb[i].stacks > 0) and (" x" .. tostring(tDeb[i].stacks)) or ""
				tdNames[#tdNames + 1] = (tDeb[i].name or "?") .. "(#" .. tostring(tDeb[i].spellId or "?") .. stStr .. ")"
			end
			Print("TargetDebuffs(" .. #tDeb .. "): " .. (#tdNames > 0 and table.concat(tdNames, ", ") or "-"))
		end
		local cdmIds = {}
		for rid in pairs(cdm) do cdmIds[#cdmIds + 1] = rid end
		Print("CDM(" .. #cdmIds .. "): " .. (#cdmIds > 0 and table.concat(cdmIds, ", ") or "-"))
		local sIds = {}
		for sid in pairs(srv) do sIds[#sIds + 1] = tostring(sid) .. "(" .. tostring(safeSpellName(sid) or "?") .. ")" end
		Print("ServerOverlays: " .. (#sIds > 0 and table.concat(sIds, ", ") or "-"))
		local actNames = {}
		for i = 1, #currentActivations do actNames[#actNames + 1] = currentActivations[i].id end
		Print("Matched(" .. #actNames .. "): " .. (#actNames > 0 and table.concat(actNames, ", ") or "-"))
	elseif cmd == "log" then
		local list = (db and db.log) or {}
		local start = math.max(1, #list - 19)
		if #list == 0 then
			Print(L("Kayıt defteri boş.", "Action log is empty."))
		else
			for i = start, #list do Print(list[i]) end
		end
	else
		Print(L(
			"Komutlar: /sf (pencere), /sf test (önizleme), /sf ss (temiz ekran görüntüsü), /sf scan (barları yeniden tara), /sf mouse (mouse HUD), /sf minimap (minimap butonunu gizle / göster), /sf on|off, /sf lang tr|en, /sf harf, /sf reset, /sf log",
			"Commands: /sf (window), /sf test (preview), /sf ss (clean screenshot mode), /sf scan (rescan action bars), /sf mouse (mouse HUD), /sf minimap (hide / show the minimap button), /sf on|off, /sf lang tr|en, /sf harf, /sf reset, /sf log"
		))
	end
end

-- ---------------------------------------------------------------------------------------------
-- Startup & Event Wiring

-- At login, or once the game lets it: not in a fight, and maybe not while auras are secret
local function startAuraEngine()
	local engine = ns.AuraEngine
	if not (engine and engine.init) or engine.isActive() or not engine.init() then return end
	engine.setResolvedGlowNames(resolvedGlowNames)
	engine.registerClassRules(playerClass, db.customRules, db)
	engine.applySettings(db)
end

-- The game's Cooldown Manager was switched on or off: our icons step in, or aside
on("PLAYER_DEAD", function()
	if not db then return end
	judged = nil
	if sealOn then setSeal(nil, 0, 0) end
	ns.KeepUp.forget()
	Core.evaluate()
end)

on("CVAR_UPDATE", function(name)
	if db and name == "cooldownViewerEnabled" then Core.changed() end
end)

on("PLAYER_LOGIN", function()
	if type(_G.SpellForeverDB) ~= "table" then _G.SpellForeverDB = {} end
	db = _G.SpellForeverDB
	-- Scale grows the whole group now, not the pictures alone. A profile with another Scale keeps its look: its gaps and
	-- countdowns were chosen at that Scale.
	if db.overlayScaleBase == nil and type(db.overlayScale) == "number" then db.overlayScaleBase = db.overlayScale end
	-- The proc icons were two switches (our strip, hide the game's) and are one choice now
	if db.procIcons == nil and db.stripEnabled == false and db.hideBlizzardCdm ~= false then db.procIcons = "off" end
	db.stripEnabled, db.hideBlizzardCdm, db.cdmNoticeShown = nil, nil, nil
	-- (a lock without a key to hold has no way out)
	if db.sealLockKey ~= "SHIFT" and db.sealLockKey ~= "CTRL" then db.sealLockKey = nil end
	copyDefaults(db, ns.DEFAULTS)
	ns.setPressAgain(db.sealAgain)
	if not db.cursorCombatDefaultV2 then
		db.cursorMode = "combat"
		db.cursorProcIcon = nil
		db.cursorCombatDefaultV2 = true
	end
	if not db.nativeBlizzDefaultV3 then
		-- One-time upgrade so existing profiles switch cleanly to authentic organic in-game Blizzard overlays
		if type(db.rules) == "table" then
			for _, r in pairs(db.rules) do
				if type(r) == "table" then r.art = nil end
			end
		end
		if type(db.activeSpecSet) == "table" then wipe(db.activeSpecSet) end
		db.nativeBlizzDefaultV3 = true
	end
	if not db.cursorUnifiedV4 then
		-- One-time upgrade so Mouse HUD uses one unified style/color across ALL classes unless user opts into class_auto
		if db.cursorStyle == "class_auto" or not db.cursorStyle then
			db.cursorStyle = "comet_star"
		end
		if db.cursorColorMode == "class" or not db.cursorColorMode then
			db.cursorColorMode = "custom"
			if type(db.cursorCustomColor) ~= "table" then
				db.cursorCustomColor = { 0.45, 0.88, 1.00 }
			end
		end
		db.cursorUnifiedV4 = true
	end
	if not db.timerSizeBalancedV5 then
		-- One-time rebalance so profiles that stored the old 32px default get the crisper 22px proportion
		if db.timerSize == 32 then db.timerSize = ns.DEFAULTS.timerSize end
		db.timerSizeBalancedV5 = true
	end
	if not db.origProcSoundsV6 then
		-- One-time upgrade so existing profiles keep WoW's original built-in proc sounds untouched by default
		db.soundEnabled = false
		db.origProcSoundsV6 = true
	end
	-- Clear any legacy diagnostic trace array from SavedVariables
	db.trace = nil
	ns.lang = db.lang
	ns.realLetters = db.realLetters
	ns.setBindingNames()

	if UnitClass then
		local _, cls = UnitClass("player")
		if not isSecret(cls) and cls then playerClass = cls end
		ns.KeepUp.init(playerClass)
	end

	if not db.barRowsV1 then
		-- Once: bars that each had a place now stand in the rows, beside the character where the shield bar was put
		local function intoRows(own, x, y)
			local at = own[ns.SHIELD_BAR.id]
			own[ns.SHIELD_BAR.id] = nil
			for _, bar in ipairs(ns.BARS) do at, own[bar.id] = at or own[bar.id], nil end
			return at and P.rowsAround(setmetatable({ overlayOffsetX = x, overlayOffsetY = y }, { __index = db }), at.x, at.y) or {}
		end
		-- (a test version had one row for both sides)
		local function oneRow(own, row)
			if row then own[ns.SHIELD_BAR.id] = { x = row.mid - row.away, y = row.y } end
		end
		oneRow(db.ownPlaces, db.barRow)
		db.barRows = intoRows(db.ownPlaces, db.overlayOffsetX, db.overlayOffsetY)
		for _, at in pairs(db.overlayPlaces) do
			if type(at) == "table" and type(at.own) == "table" then
				oneRow(at.own, at.row)
				at.rows, at.row = intoRows(at.own, at.x, at.y), nil
			end
		end
		db.barRow, db.barsInRow, db.barRowV1 = nil, nil, nil
		db.barRowsV1 = true
	end

	if not db.cleanGlowV8 then
		-- One-time upgrade to zero-bleed luminous Radiant Glow + per-build distinct multi-proc colors & glow style!
		if db.glowStyle == "slim" or db.glowStyle == "pulse" or not db.glowStyle then
			db.glowStyle = "ants"
		end
		if db.glowPips == nil then
			db.glowPips = true
		end
		-- The 3-color palette of every class's active build (the settings are one for all characters), and the glow style of
		-- this character's, without touching custom art/positions
		for classId, specId in pairs(type(db.activeSpecSet) == "table" and db.activeSpecSet or {}) do
			for _, set in ipairs(ns.SPEC_SETS and ns.SPEC_SETS[classId] or {}) do
				if set.id == specId then
					assignSpecPalette(classId, set)
					if classId == playerClass and set.glowStyle then db.glowStyle = set.glowStyle end
				end
			end
		end
		db.cleanGlowV8 = true
	end
	if not db.setSuitsV1 then
		-- Once: a mage set that is on used to dress the procs of the other schools too. While a set is marked as on, no
		-- picture was chosen by hand after it, so all of them can be given anew.
		local specId = type(db.activeSpecSet) == "table" and db.activeSpecSet.MAGE
		for _, set in ipairs(ns.SPEC_SETS.MAGE) do
			if set.id == specId and not set.both then
				if type(db.rules) ~= "table" then db.rules = {} end
				assignSpecArt("MAGE", set)
				for _, r in ipairs(ns.RULES) do
					local c = r.class == "MAGE" and not ns.setSuits(set, r) and db.rules[r.id].color
					for _, old in ipairs(type(c) == "table" and { set.color, set.color2, set.color3 } or {}) do
						if c[1] == old[1] and c[2] == old[2] and c[3] == old[3] then db.rules[r.id].color = { r.color[1], r.color[2], r.color[3] } end
					end
				end
			end
		end
		db.setSuitsV1 = true
	end
	if not db.exorcismArtV1 then
		-- Once: the sets used to give Exorcism the same picture as Divine Favor
		local ex = type(db.rules) == "table" and db.rules.pal_exorcism_target
		if type(ex) == "table" and ex.art == "blizz_top_serendipity" then ex.art = nil end
		db.exorcismArtV1 = true
	end
	if not db.vengeanceRunesV1 then
		-- Once: Vengeance was a flame on both sides, which looked like a spell to cast
		local ven = type(db.rules) == "table" and db.rules.pal_vengeance
		if type(ven) == "table" then
			if ven.art == "blizz_phoenix" then ven.art = nil end
			if ven.position == "BOTH" then ven.position = nil end
		end
		db.vengeanceRunesV1 = true
	end

	combatFlag = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false
	setCombatTicker(combatFlag)
	Core.rebuildNameCache()
	if ns.Glow and ns.Glow.scanButtons then
		ns.Glow.scanButtons()
	end
	findOwnPictures()
	startAuraEngine()
	ns.Bars.recount(db)
	ns.Camera.applySettings(db)
	if ns.Overlay and ns.Overlay.init then
		ns.Overlay.init()
		ns.Overlay.applySettings(db)
	end
	ns.Shield.applySettings(db)
	ns.Bars.applySettings(db)
	Core.syncBlizzardCdmVisibility()
	if ns.CursorHUD and ns.CursorHUD.init then
		ns.CursorHUD.init()
	end
	if ns.UI and ns.UI.init then
		ns.UI.init()
	end
	if ns.EditMode and ns.EditMode.init then
		ns.EditMode.init()
	end

	local function runGlowScan(enumMode)
		if ns.Glow and ns.Glow.scanButtons then pcall(ns.Glow.scanButtons, enumMode) end
		if ns.AuraEngine and ns.AuraEngine.syncButtonGlows then
			if InCombatLockdown and InCombatLockdown() then
				pendingCombatGlowScan = true
				if enumMode == true or enumMode == "force" then
					pendingCombatEnumMode = true
				elseif enumMode == "auto" and not pendingCombatEnumMode then
					pendingCombatEnumMode = "auto"
				end
			end
			pcall(ns.AuraEngine.syncButtonGlows, db, resolvedGlowNames)
		end
		ns.KeyLock.sync(db)
		pcall(Core.evaluate)
	end
	local function scheduleGlowScan(enumMode)
		if enumMode == true or enumMode == "force" then
			pendingCombatEnumMode = true
		elseif enumMode == "auto" and not pendingCombatEnumMode then
			pendingCombatEnumMode = "auto"
		end
		if C_Timer and C_Timer.After then
			if pendingGlowScan then return end
			pendingGlowScan = true
			C_Timer.After(0.06, function()
				pendingGlowScan = false
				local mode = pendingCombatEnumMode
				if not (InCombatLockdown and InCombatLockdown()) then
					pendingCombatEnumMode = nil
				else
					mode = false
				end
				runGlowScan(mode)
			end)
		else
			local mode = pendingCombatEnumMode
			pendingCombatEnumMode = nil
			runGlowScan(mode)
		end
	end
	local function scheduleEval()
		if C_Timer and C_Timer.After then
			if pendingEval then return end
			pendingEval = true
			C_Timer.After(0.05, function()
				pendingEval = false
				pcall(Core.evaluate)
			end)
		else
			Core.evaluate()
		end
	end
	if ns.Glow and ns.Glow.setRescanCallback then
		ns.Glow.setRescanCallback(scheduleGlowScan)
	end

	local function onPlayerCastChange(unit)
		if isSecret(unit) or unit ~= "player" then return end
		if ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
	end

	on("ADDON_ACTION_BLOCKED", function(...) onBlocked("BLOCKED", ...) end)
	on("ADDON_ACTION_FORBIDDEN", function(...) onBlocked("FORBIDDEN", ...) end)
	onUnit("UNIT_COMBAT", "player", "target", onUnitCombat)
	onUnit("UNIT_SPELLCAST_SUCCEEDED", "player", "pet", onSpellcastSucceeded)
	onUnit("UNIT_SPELLCAST_SENT", "player", nil, function(unit, target, _, spellId)
		if isSecret(unit) or unit ~= "player" then return end
		if ns.Shield.supported() then ns.Shield.onSent(target, spellId) end
		ns.KeepUp.onSent(spellId)
	end)
	on("PLAYER_TOTEM_UPDATE", function(slot) ns.KeepUp.onTotem(slot) end)
	if ns.Shield.supported() then
		onUnit("UNIT_ABSORB_AMOUNT_CHANGED", "player", nil, function(unit)
			if isSecret(unit) or unit ~= "player" then return end
			ns.Shield.onAbsorb()
			ns.Bars.onAbsorb()
		end)
	end
	on("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", function(spellId)
		overlaysMayDiffer()
		if not isSecret(spellId) and type(spellId) == "number" then
			local prev = serverGlowSpells[spellId]
			serverGlowSpells[spellId] = {
				triggeredAt = (prev and prev.triggeredAt) or now(),
				name = safeSpellName(spellId),
				icon = safeSpellIcon(spellId),
			}
			Core.evaluate()
		end
	end)
	on("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", function(spellId)
		overlaysMayDiffer()
		if not isSecret(spellId) and type(spellId) == "number" then
			serverGlowSpells[spellId] = nil
			Core.evaluate()
		end
	end)
	on("SPELL_ACTIVATION_OVERLAY_SHOW", function(spellId)
		overlaysMayDiffer()
		if not isSecret(spellId) and type(spellId) == "number" then
			local prev = serverOverlayAuras[spellId]
			serverOverlayAuras[spellId] = {
				triggeredAt = (prev and prev.triggeredAt) or now(),
				name = safeSpellName(spellId),
				icon = safeSpellIcon(spellId),
			}
			Core.evaluate()
		end
	end)
	on("SPELL_ACTIVATION_OVERLAY_HIDE", function(spellId)
		overlaysMayDiffer()
		if isSecret(spellId) then return end
		if spellId == nil then
			-- Wipe ONLY center spell-activation overlays, NEVER active button glows!
			wipe(serverOverlayAuras)
			Core.evaluate()
		elseif type(spellId) == "number" then
			serverOverlayAuras[spellId] = nil
			Core.evaluate()
		end
	end)
	onUnit("UNIT_AURA", "player", "target", function(unit)
		if isSecret(unit) then
			markAurasDirty()
			scheduleEval()
			return
		end
		if unit == "player" then
			markAurasDirty("player")
			Core.evaluate()
		elseif unit == "target" then
			markAurasDirty("target")
			scheduleEval()
		end
	end)
	on("PLAYER_TARGET_CHANGED", function()
		markAurasDirty("target")
		closeTargetWindows()
		if ns.AuraEngine and ns.AuraEngine.onTargetChanged then
			local tExists, tHostile, tDead = readTargetState()
			ns.AuraEngine.onTargetChanged(tExists and tHostile and not tDead, true)
		end
		Core.evaluate()
	end)
	onUnit("UNIT_HEALTH", "target", nil, function(unit)
		if hasExecuteRule and (not isSecret(unit)) and unit == "target" and (not healthHidden or castableChanged()) then scheduleEval() end
	end)
	onUnit("UNIT_POWER_UPDATE", "player", nil, function(unit, power)
		if isSecret(unit) or unit ~= "player" then return end
		local unknown = isSecret(power) or power == nil
		if (usesComboPoints and (unknown or power == "COMBO_POINTS")) or (usesMana and (unknown or power == "MANA"))
			or castableChanged() then
			scheduleEval()
		end
	end)
	on("UPDATE_SHAPESHIFT_FORM", scheduleGlowScan)
	on("SPELL_UPDATE_USABLE", scheduleEval)
	on("PLAYER_REGEN_DISABLED", function()
		combatFlag = true
		if now() - judgedAt > 5 then judged = nil end -- (a Judgement can begin the fight; an old one is no news)
		markAurasDirty()
		wipe(knownSpellCache)
		-- Immediately cancel any active preview on entering combat so real combat procs are NEVER suppressed!
		if testMode or singlePreviewId then
			testMode = false
			previewClass = nil
			singlePreviewId = nil
			if ns.UI and ns.UI.cancelPreviewForCombat then ns.UI.cancelPreviewForCombat() end
		end
		setCombatTicker(true)
		Core.evaluate(true)
	end)
	on("PLAYER_REGEN_ENABLED", function()
		combatFlag = false
		judged = nil
		markAurasDirty()
		setCombatTicker(false)
		ns.KeyLock.afterFight()
		ns.KeepUp.onTotem() -- (no event tells of a totem that was destroyed while the game hid it)
		startAuraEngine()
		if pendingCdmSync then Core.syncBlizzardCdmVisibility() end
		if pendingCombatGlowScan or pendingCombatEnumMode or (ns.Glow and ns.Glow.consumePendingCombatScan and ns.Glow.consumePendingCombatScan()) then
			pendingCombatGlowScan = false
			scheduleGlowScan(pendingCombatEnumMode)
		end
		Core.evaluate(false)
	end)
	-- Auras can stay secret after the player's own fight. When that ends, what waited for them is done (evaluate does it).
	on("ADDON_RESTRICTION_STATE_CHANGED", function()
		startAuraEngine()
		ns.KeepUp.onTotem()
		scheduleEval()
	end)
	on("TRAIT_CONFIG_UPDATED", function() ns.KeepUp.onTalents() end)
	on("SPELLS_CHANGED", function()
		ns.KeepUp.onTalents()
		wipe(cdmCache)
		wipe(castTimePeakRatio)
		wipe(knownSpellCache)
		Core.rebuildNameCache()
		scheduleGlowScan()
	end)
	on("ACTIONBAR_SLOT_CHANGED", scheduleGlowScan)
	on("ACTIONBAR_PAGE_CHANGED", scheduleGlowScan)
	on("UPDATE_BONUS_ACTIONBAR", scheduleGlowScan)
	on("UPDATE_OVERRIDE_ACTIONBAR", scheduleGlowScan)
	on("UPDATE_MACROS", scheduleGlowScan)
	on("UPDATE_BINDINGS", scheduleGlowScan)
	on("UI_SCALE_CHANGED", scheduleGlowScan)
	on("DISPLAY_SIZE_CHANGED", scheduleGlowScan)
	on("SPELL_UPDATE_COOLDOWN", function()
		noteCooldowns()
		if ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
		scheduleEval()
	end)
	onUnit("UNIT_SPELLCAST_START", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_STOP", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_DELAYED", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_INTERRUPTED", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_FAILED", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_CHANNEL_START", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_CHANNEL_STOP", "player", nil, onPlayerCastChange)
	onUnit("UNIT_SPELLCAST_CHANNEL_UPDATE", "player", nil, onPlayerCastChange)
	on("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
		ns.Shield.onWorld(isLogin or isReload)
		ns.KeepUp.forget()
		markAurasDirty()
		wipe(serverOverlayAuras)
		wipe(serverGlowSpells)
		wipe(polledOverlays)
		wipe(knownSpellCache)
		overlaysMayDiffer()
		wipe(reactiveWindows)
		wipe(reactiveSuppress)
		wipe(castTimePeakRatio)
		combatFlag = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false
		setCombatTicker(combatFlag)
		Core.rebuildNameCache()
		if ns.Glow then
			ns.Glow.setWalkAtLogin(db.walkAtLogin)
			ns.Glow.scanButtons()
		end
		if ns.AuraEngine and ns.AuraEngine.syncButtonGlows then
			pcall(ns.AuraEngine.syncButtonGlows, db, resolvedGlowNames)
		end
		ns.KeyLock.sync(db)
		if C_Timer and C_Timer.After then
			local function delayedRescan(enumMode)
				if InCombatLockdown and InCombatLockdown() then
					pendingCombatGlowScan = true
					if enumMode == true or enumMode == "force" then
						pendingCombatEnumMode = true
					elseif enumMode == "auto" and not pendingCombatEnumMode then
						pendingCombatEnumMode = "auto"
					end
					return
				end
				if ns.Glow and ns.Glow.scanButtons then pcall(ns.Glow.scanButtons, enumMode) end
				if ns.AuraEngine and ns.AuraEngine.syncButtonGlows then
					pcall(ns.AuraEngine.syncButtonGlows, db, resolvedGlowNames)
				end
				ns.KeyLock.sync(db)
				pcall(Core.evaluate)
			end
			C_Timer.After(0.6, function() delayedRescan(false) end)
			C_Timer.After(2.2, function() delayedRescan("auto") end)
		end
		Core.evaluate()
	end)

	_G["SLASH_SPELLFOREVER1"] = "/sf"
	_G["SLASH_SPELLFOREVER2"] = "/spellforever"
	SlashCmdList["SPELLFOREVER"] = onSlash

	log("Loaded v" .. ns.VERSION .. " (" .. playerClass .. ")")
	Core.evaluate()
end)

_G.SpellForever_Toggle = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end

_G.SpellForever_ToggleTest = function()
	Core.togglePreview()
end

_G.SpellForever_OnAddonCompartmentClick = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end
