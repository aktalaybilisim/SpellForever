local ADDON, ns = ...
local L = ns.L
local T = ns.T
local P = ns.Parser

local Core = {}
ns.Core = Core

local db
local LOG_MAX = 400
local RECENT_AURA_MAX = 24
local lastBlockedSay = -1000
local lastSoundAt = -1000

local playerClass = "MAGE"
local playerGUID = nil
local reactiveWindows = {}   -- [ruleId] = { expires, triggeredAt, targetName }
local serverOverlaySpells = {} -- [spellId] = { triggeredAt, name, icon } from SPELL_ACTIVATION_OVERLAY_* events
local cdmActiveRules = {}    -- [ruleId] = { triggeredAt, expires, duration, stacks, icon } from Blizzard Cooldown Manager
local cdmCache = {}          -- [cooldownID] = ruleId or false
local cdmHooked = {}         -- [viewer] = true
local cdmHiddenByUs = {}     -- [viewer] = true when Spell Forever faded Blizzard's viewer alpha to 0
local editModeHooked = false
local castTimePeakRatio = {} -- [spellId] = highest seen castTime/refCastTime ratio (for secret-safe Hot Streak!)
local cdmTicker = nil
local lastAuraSecretCount = 0
local resolvedNames = {}     -- [ruleId] = { [normLocalizedName] = true }
local resolvedGlowNames = {} -- [ruleId] = { [normLocalizedName] = true }
local activePrev = {}        -- [ruleId] = { triggeredAt, remaining, name }
local sessionStats = {}      -- [ruleId] = stat entry
local recentAuras = {}       -- newest-first list of recently observed buffs/procs for 1-click Catcher!
local testMode = false
local previewClass = nil
local singlePreviewId = nil
local singlePreviewUntil = 0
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
function Core.activeActivations() return currentActivations end

-- ---------------------------------------------------------------------------------------------
-- Cross-client safe API wrappers (WoW Forever 1.60.1, Classic Era 1.15.9, Retail Midnight 12.x)

local function isSecret(v)
	if issecretvalue and issecretvalue(v) then return true end
	if canaccessvalue and v ~= nil and not canaccessvalue(v) then return true end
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
	if not issecretvalue then return false end
	for i = 1, select("#", ...) do
		if issecretvalue((select(i, ...))) then return true end
	end
	return false
end

local function safeSpellName(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		if ok and name and not isSecret(name) then return name end
	end
	if GetSpellInfo then
		local ok, name = pcall(GetSpellInfo, id)
		if ok and name and not isSecret(name) then return name end
	end
	return nil
end

local function safeSpellIcon(id)
	if not id then return nil end
	if C_Spell and C_Spell.GetSpellTexture then
		local ok, tex = pcall(C_Spell.GetSpellTexture, id)
		if ok and tex and not isSecret(tex) then return tex end
	end
	if GetSpellTexture then
		local ok, tex = pcall(GetSpellTexture, id)
		if ok and tex and not isSecret(tex) then return tex end
	end
	if GetSpellInfo then
		local ok, _, _, tex = pcall(GetSpellInfo, id)
		if ok and tex and not isSecret(tex) then return tex end
	end
	return nil
end
Core.safeSpellIcon = safeSpellIcon
Core.safeSpellName = safeSpellName

local function safeIsSpellKnown(id)
	if not id then return false end
	if IsSpellKnown then
		local ok, v = pcall(IsSpellKnown, id)
		if ok and v then return true end
	end
	if IsPlayerSpell then
		local ok, v = pcall(IsPlayerSpell, id)
		if ok and v then return true end
	end
	if C_SpellBook and C_SpellBook.IsSpellKnown then
		local ok, v = pcall(C_SpellBook.IsSpellKnown, id)
		if ok and v then return true end
	end
	return false
end

local function safeIsSpellUsable(idOrName)
	if not idOrName then return false end
	if C_Spell and C_Spell.IsSpellUsable then
		local ok, usable, noMana = pcall(C_Spell.IsSpellUsable, idOrName)
		if ok and not isSecret(usable) and not isSecret(noMana) and (usable or noMana) then return true end
	end
	if IsUsableSpell then
		local ok, usable, noMana = pcall(IsUsableSpell, idOrName)
		if ok and not isSecret(usable) and not isSecret(noMana) and (usable or noMana) then return true end
	end
	return false
end

local function scanUnitAuras(unit, filter)
	local out = {}
	local secretSkipped = 0
	if not UnitExists or not UnitExists(unit) then return out, 0 end

	local function pushAura(name, icon, stacks, dur, exp, sid)
		local okName = (type(name) == "string" and name ~= "" and not isSecret(name))
		local okSid = (type(sid) == "number" and sid > 0 and not isSecret(sid))
		if not okName and not okSid then
			if isSecret(name) or isSecret(sid) then secretSkipped = secretSkipped + 1 end
			return
		end
		out[#out + 1] = {
			name = okName and name or (okSid and safeSpellName(sid)) or "",
			icon = (icon and not isSecret(icon)) and icon or nil,
			stacks = (type(stacks) == "number" and not isSecret(stacks)) and stacks or 0,
			duration = (type(dur) == "number" and not isSecret(dur)) and dur or 0,
			expirationTime = (type(exp) == "number" and not isSecret(exp)) and exp or 0,
			spellId = okSid and sid or nil,
		}
	end

	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		for i = 1, 40 do
			local ok, data = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
			if not ok or not data then break end
			pushAura(data.name, data.icon, data.applications, data.duration, data.expirationTime, data.spellId or data.spellID)
		end
	end

	-- Fallback to GetBuffDataByIndex / GetDebuffDataByIndex if GetAuraDataByIndex returned nothing
	if #out == 0 and secretSkipped == 0 and C_UnitAuras then
		local fn = (filter == "HELPFUL") and C_UnitAuras.GetBuffDataByIndex or C_UnitAuras.GetDebuffDataByIndex
		if fn then
			for i = 1, 40 do
				local ok, data = pcall(fn, unit, i)
				if not ok or not data then break end
				pushAura(data.name, data.icon, data.applications, data.duration, data.expirationTime, data.spellId or data.spellID)
			end
		end
	end

	-- Classic fallback to UnitAura
	if #out == 0 and secretSkipped == 0 and UnitAura then
		for i = 1, 40 do
			local ok, name, icon, count, _, dur, exp, _, _, _, sid = pcall(UnitAura, unit, i, filter)
			if not ok or not name then break end
			pushAura(name, icon, count, dur, exp, sid)
		end
	end

	return out, secretSkipped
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

local function collectServerOverlaySpells()
	local map = {}
	local t = now()
	for sid, info in pairs(serverOverlaySpells) do
		if info then map[sid] = info end
	end
	-- Also poll IsSpellOverlayed across the current class's rules (catches procs already active on /reload or secret auras!)
	for _, r in ipairs(ns.RULES) do
		if r.class == playerClass or r.class == "ALL" then
			if type(r.spellIds) == "table" then
				for _, id in ipairs(r.spellIds) do
					if not map[id] and isSpellOverlayedByClient(id) then
						map[id] = { triggeredAt = t, name = safeSpellName(id), icon = safeSpellIcon(id) }
					end
				end
			end
			if type(r.glowSpellIds) == "table" then
				for _, id in ipairs(r.glowSpellIds) do
					if not map[id] and isSpellOverlayedByClient(id) then
						map[id] = { triggeredAt = t, name = safeSpellName(id), icon = safeSpellIcon(id) }
					end
				end
			end
		end
	end
	-- Also poll every spell currently placed on the player's action bars (catches brand-new WoW Forever 1.60 custom spell IDs!)
	if ns.Glow and ns.Glow.getScannedSpellIds then
		for _, sid in ipairs(ns.Glow.getScannedSpellIds()) do
			if not map[sid] and isSpellOverlayedByClient(sid) then
				map[sid] = { triggeredAt = t, name = safeSpellName(sid), icon = safeSpellIcon(sid) }
			end
		end
	end
	return map
end

-- ---------------------------------------------------------------------------------------------
-- Read-only Blizzard Cooldown Manager bridge (WoW Forever 1.60 / Midnight 12.x combat proc source!)
-- Never modifies, skins, moves, or hides Blizzard's viewer frames — strictly read-only inspection
-- of BuffIconCooldownViewer / BuffBarCooldownViewer active icons.

local CDM_VIEWERS = { "BuffIconCooldownViewer", "BuffBarCooldownViewer" }

local function matchRuleBySpellId(sid)
	if type(sid) ~= "number" or sid <= 0 then return nil end
	local sName = safeSpellName(sid)
	local norm = sName and P.normName(sName) or ""
	local function checkList(list)
		if type(list) ~= "table" then return nil end
		for _, r in ipairs(list) do
			if r.class == playerClass or r.class == "ALL" or r.custom then
				if type(r.spellIds) == "table" then
					for _, id in ipairs(r.spellIds) do
						if id == sid then return r.id end
					end
				end
				if norm ~= "" and type(r.auraNames) == "table" then
					for _, an in ipairs(r.auraNames) do
						if P.normName(an) == norm then return r.id end
					end
				end
			end
		end
		return nil
	end
	return checkList(ns.RULES) or (db and checkList(db.customRules))
end

local function ruleForCooldownID(cooldownID)
	local cached = cdmCache[cooldownID]
	if cached ~= nil then return cached or nil end
	local matched = nil
	if C_CooldownViewer and C_CooldownViewer.GetCooldownViewerCooldownInfo then
		local ok, info = pcall(C_CooldownViewer.GetCooldownViewerCooldownInfo, cooldownID)
		if ok and type(info) == "table" then
			local ids = {}
			local function add(v) if type(v) == "number" and not isSecret(v) then ids[#ids + 1] = v end end
			add(info.spellID); add(info.overrideSpellID); add(info.overrideTooltipSpellID)
			if type(info.linkedSpellIDs) == "table" and not isSecret(info.linkedSpellIDs) then
				for _, lid in ipairs(info.linkedSpellIDs) do add(lid) end
			end
			for _, id in ipairs(ids) do
				matched = matchRuleBySpellId(id)
				if matched then break end
			end
		end
	end
	cdmCache[cooldownID] = matched or false
	return matched
end

local function isCdmItemActive(item)
	if not item then return false end
	local act = item.isActive
	if type(act) == "boolean" and not isSecret(act) then return act end
	local inst = item.auraInstanceID
	if isSecret(inst) then return true end
	if inst ~= nil then return true end
	return false
end

local function readCdmItemExtras(item)
	local stacks, icon = 0, nil
	if type(item.Icon) == "table" and item.Icon.GetTexture then
		local ok, tex = pcall(item.Icon.GetTexture, item.Icon)
		if ok and tex and not isSecret(tex) then icon = tex end
	end
	if type(item.Applications) == "table" and type(item.Applications.Applications) == "table" and item.Applications.Applications.GetText then
		local ok, txt = pcall(item.Applications.Applications.GetText, item.Applications.Applications)
		if ok and type(txt) == "string" and not isSecret(txt) then
			stacks = tonumber(txt) or 0
		end
	end
	return stacks, icon
end

-- Safely hides Blizzard's duplicate Cooldown Manager proc icons via SetAlpha(0) (zero taint, keeps viewer
-- alive in background so isActive still updates for action bar glows, and restores alpha=1 on Edit Mode or disable!).
function Core.syncBlizzardCdmVisibility()
	if not db then return end
	if EditModeManagerFrame and not editModeHooked and EditModeManagerFrame.HookScript then
		editModeHooked = true
		pcall(EditModeManagerFrame.HookScript, EditModeManagerFrame, "OnShow", function() Core.syncBlizzardCdmVisibility() end)
		pcall(EditModeManagerFrame.HookScript, EditModeManagerFrame, "OnHide", function() Core.syncBlizzardCdmVisibility() end)
	end
	local inEditMode = EditModeManagerFrame and EditModeManagerFrame.IsShown and EditModeManagerFrame:IsShown() or false
	local wantHide = (db.enabled ~= false) and (db.hideBlizzardCdm ~= false) and (not inEditMode)
	for _, viewerName in ipairs(CDM_VIEWERS) do
		local viewer = _G[viewerName]
		if viewer and viewer.SetAlpha then
			if wantHide then
				cdmHiddenByUs[viewer] = true
				local ok, cur = pcall(viewer.GetAlpha, viewer)
				if (not ok) or isSecret(cur) or cur ~= 0 then
					pcall(viewer.SetAlpha, viewer, 0)
				end
			elseif cdmHiddenByUs[viewer] then
				cdmHiddenByUs[viewer] = nil
				pcall(viewer.SetAlpha, viewer, 1)
			end
		end
	end
end

local function readCooldownManagerProcs()
	local nextMap = {}
	local t = now()
	Core.syncBlizzardCdmVisibility()
	local enabled = C_CooldownViewer and (not GetCVarBool or GetCVarBool("cooldownViewerEnabled"))
	if not enabled then
		wipe(cdmActiveRules)
		return cdmActiveRules
	end

	local function visitItem(item)
		local cid = item and item.cooldownID
		if type(cid) == "number" and not isSecret(cid) then
			local ruleId = ruleForCooldownID(cid)
			if ruleId and isCdmItemActive(item) then
				local prev = cdmActiveRules[ruleId]
				local stacks, icon = readCdmItemExtras(item)
				nextMap[ruleId] = {
					triggeredAt = (prev and prev.triggeredAt) or t,
					stacks = stacks,
					icon = icon,
				}
			end
		end
	end

	for _, viewerName in ipairs(CDM_VIEWERS) do
		local viewer = _G[viewerName]
		if viewer then
			if viewer.UpdateShownState and not cdmHooked[viewer] and hooksecurefunc then
				cdmHooked[viewer] = true
				pcall(hooksecurefunc, viewer, "UpdateShownState", function()
					Core.syncBlizzardCdmVisibility()
					if C_Timer and C_Timer.After then
						C_Timer.After(0, function() Core.evaluate() end)
					end
				end)
			end
			if viewer.IsShown and viewer:IsShown() then
				local pool = viewer.itemFramePool
				if pool and pool.EnumerateActive then
					for item in pool:EnumerateActive() do visitItem(item) end
				elseif viewer.GetChildren then
					for _, item in ipairs({ viewer:GetChildren() }) do visitItem(item) end
				end
			end
		end
	end

	cdmActiveRules = nextMap
	return cdmActiveRules
end

local function safeCastTime(spellId)
	if not (spellId and C_Spell and C_Spell.GetSpellInfo) then return nil end
	local query = safeSpellName(spellId) or spellId
	local ok, info = pcall(C_Spell.GetSpellInfo, query)
	if not (ok and type(info) == "table" and not isSecret(info)) and query ~= spellId then
		ok, info = pcall(C_Spell.GetSpellInfo, spellId)
	end
	if ok and type(info) == "table" and type(info.castTime) == "number" and not isSecret(info.castTime) then
		return info.castTime
	end
	return nil
end

-- Secret-safe cast-time ratio detector (e.g. Fire Mage Hot Streak: Pyroblast castTime drops vs Fireball!).
local function collectCastTimeRules()
	local map = {}
	for _, r in ipairs(ns.RULES) do
		if r.class == playerClass and type(r.castTimeRatio) == "table" then
			local cfg = r.castTimeRatio
			local ct = safeCastTime(cfg.spellId)
			local rt = safeCastTime(cfg.refSpellId)
			if ct and rt and rt > 0 then
				local ratio = ct / rt
				if ratio > (castTimePeakRatio[cfg.spellId] or 0) then
					castTimePeakRatio[cfg.spellId] = ratio
				end
				if ratio < castTimePeakRatio[cfg.spellId] * (cfg.cut or 0.46) then
					map[r.id] = true
				end
			end
		end
	end
	return map
end

local function isSpellFreeAndInstant(spellId)
	if not (spellId and C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellPowerCost) then return false end
	local ok, info = pcall(C_Spell.GetSpellInfo, spellId)
	if not (ok and type(info) == "table" and not isSecret(info)) then return false end
	if type(info.castTime) ~= "number" or isSecret(info.castTime) or info.castTime > 0 then return false end
	local ok2, costs = pcall(C_Spell.GetSpellPowerCost, spellId)
	if not (ok2 and type(costs) == "table" and not isSecret(costs)) then return false end
	for _, entry in ipairs(costs) do
		if type(entry) ~= "table" or isSecret(entry) then return false end
		if type(entry.cost) ~= "number" or isSecret(entry.cost) or entry.cost > 0 then return false end
	end
	return true
end

local function collectFreeInstantRules()
	local map = {}
	for _, r in ipairs(ns.RULES) do
		if r.class == playerClass and r.freeInstantSpellId and isSpellFreeAndInstant(r.freeInstantSpellId) then
			map[r.id] = true
		end
	end
	return map
end

local function setCombatTicker(onCombat)
	if onCombat and not cdmTicker and C_Timer and C_Timer.NewTicker then
		cdmTicker = C_Timer.NewTicker(0.25, function() Core.evaluate() end)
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

	for _, r in ipairs(ns.RULES) do indexRule(r) end
	if db and type(db.customRules) == "table" then
		for _, r in ipairs(db.customRules) do indexRule(r) end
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

local function recordRecentAuras(buffs, debuffs)
	local t = now()
	local function ingest(list, triggerType)
		for i = 1, #list do
			local a = list[i]
			if a.name and a.name ~= "" then
				-- Prioritize proc/short-duration buffs (<= 180s), still allow viewing others if list has room
				local key = tostring(a.spellId or P.normName(a.name))
				local foundIdx = nil
				for j = 1, #recentAuras do
					if recentAuras[j].key == key then foundIdx = j; break end
				end
				local entry = {
					key = key,
					spellId = a.spellId,
					name = a.name,
					icon = a.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
					duration = a.duration or 0,
					stacks = a.stacks or 0,
					trigger = triggerType,
					seenAt = t,
				}
				if foundIdx then
					table.remove(recentAuras, foundIdx)
				end
				table.insert(recentAuras, 1, entry)
				while #recentAuras > RECENT_AURA_MAX do
					table.remove(recentAuras)
				end
			end
		end
	end
	ingest(buffs, "buff")
	ingest(debuffs, "debuff")
end

-- ---------------------------------------------------------------------------------------------
-- State Snapshot & Evaluation

local function buildKnownAndUsable()
	local known, usable = {}, {}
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
		if isKnown then
			if type(r.spellIds) == "table" then
				for _, id in ipairs(r.spellIds) do
					if safeIsSpellUsable(id) then isUsable = true; break end
				end
			end
			if not isUsable and type(r.auraNames) == "table" then
				for _, n in ipairs(r.auraNames) do
					if safeIsSpellUsable(n) then isUsable = true; break end
				end
			end
		end
		usable[r.id] = isUsable
	end

	for _, r in ipairs(ns.RULES) do checkRule(r) end
	if db and type(db.customRules) == "table" then
		for _, r in ipairs(db.customRules) do checkRule(r) end
	end
	return known, usable
end

local function buildMockPreview()
	local list = {}
	local t = now()
	local overrides = db and db.rules or {}

	-- Single rule preview takes precedence
	if singlePreviewId and singlePreviewUntil > t then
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
			list[1] = {
				id = rule.id,
				rule = rule,
				name = rule.name,
				nameTr = rule.nameTr,
				icon = Core.getRuleIcon(rule),
				art = rule.art,
				position = previewPos,
				color = rule.color,
				stacks = rule.maxStacks > 1 and rule.maxStacks or 0,
				maxStacks = rule.maxStacks,
				remaining = math.max(0.2, singlePreviewUntil - t),
				duration = 4.0,
				urgent = (singlePreviewUntil - t) <= (db.urgencySeconds or 2.5),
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

	-- Full class showcase preview: pick a balanced mix (up to 2 side arcs + 1 top/bottom crown)
	-- so Live Preview and Spec Sets always demonstrate both side and top overlays cleanly!
	local targetClass = (previewClass and previewClass ~= "ALL") and previewClass or playerClass
	local sides, crowns = {}, {}
	for _, raw in ipairs(ns.RULES) do
		if raw.class == targetClass then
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

	local picked = {}
	if sides[1] then picked[#picked + 1] = sides[1] end
	if sides[2] then picked[#picked + 1] = sides[2] end
	if crowns[1] then picked[#picked + 1] = crowns[1] end
	if #picked < 3 and crowns[2] then picked[#picked + 1] = crowns[2] end
	if #picked < 3 and sides[3] then picked[#picked + 1] = sides[3] end
	table.sort(picked, function(a, b) return a.priority > b.priority end)

	local demos = { 8.5, 4.8, 2.1 }
	for i = 1, math.min(3, #picked) do
		local rule = picked[i]
		local rem = demos[i] or 5.0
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
			duration = 10.0,
			urgent = rem <= (db and db.urgencySeconds or 2.5),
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

local function updateProcAnalytics(activations)
	if testMode or (singlePreviewId and singlePreviewUntil > now()) then return end
	local t = now()
	local nextMap = {}

	for i = 1, #activations do
		local act = activations[i]
		local prev = activePrev[act.id]
		if not prev then
			-- Newly triggered proc!
			P.recordStat(sessionStats, act.id, ns.isTr() and act.nameTr or act.name, "fired")
			Core.playSound(act.sound)
			nextMap[act.id] = { triggeredAt = act.triggeredAt or t, remaining = act.remaining, name = act.name }
		else
			nextMap[act.id] = { triggeredAt = prev.triggeredAt, remaining = act.remaining, name = act.name }
		end
	end

	-- Detect procs that vanished since last evaluation
	for id, prev in pairs(activePrev) do
		if not nextMap[id] then
			if prev.remaining and prev.remaining > 0 and prev.remaining <= 0.45 then
				P.recordStat(sessionStats, id, prev.name, "expired")
			else
				-- Consumed before natural expiry -> counts as used with reaction time!
				P.recordStat(sessionStats, id, prev.name, "used", t - (prev.triggeredAt or t))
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
		if ok1 and ok2 and not isSecret(hp) and not isSecret(maxHp) and type(hp) == "number" and type(maxHp) == "number" and maxHp > 0 then
			hpPct = (hp / maxHp) * 100
		end
	end
	local ctype = nil
	if exists and UnitCreatureType then
		local ok, ct = pcall(UnitCreatureType, "target")
		if ok and type(ct) == "string" and not isSecret(ct) then ctype = ct end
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
		if ok and type(v) == "number" and not isSecret(v) then cp = v end
	elseif UnitPower then
		local ok, v = pcall(UnitPower, "player", 4)
		if ok and type(v) == "number" and not isSecret(v) then cp = v end
	end
	local stance = 0
	if GetShapeshiftForm then
		local ok, v = pcall(GetShapeshiftForm)
		if ok and type(v) == "number" then stance = v end
	end
	return manaPct, cp, stance
end

function Core.evaluate(forceCombat)
	if not db then return end
	local t = now()
	local isPreview = testMode or (singlePreviewId and singlePreviewUntil > t)
	if singlePreviewId and singlePreviewUntil <= t then
		singlePreviewId = nil
	end

	local inCombat
	if forceCombat ~= nil then
		inCombat = forceCombat and true or false
	else
		inCombat = combatFlag
			or (UnitAffectingCombat and UnitAffectingCombat("player"))
			or (InCombatLockdown and InCombatLockdown())
			or false
	end

	if ns.AuraEngine and ns.AuraEngine.isActive and ns.AuraEngine.isActive() then
		ns.AuraEngine.setCombatState(inCombat)
		ns.AuraEngine.setPaused(isPreview)
	end

	local activations
	if isPreview then
		activations = buildMockPreview()
	else
		-- Prune expired combat-log reactive windows
		for ruleId, win in pairs(reactiveWindows) do
			if not win.expires or win.expires <= t then
				reactiveWindows[ruleId] = nil
			end
		end

		local buffs, secB = scanUnitAuras("player", "HELPFUL")
		local debuffs, secD = scanUnitAuras("player", "HARMFUL")
		local tDebuffs = scanUnitAuras("target", "HARMFUL")
		lastAuraSecretCount = (secB or 0) + (secD or 0)
		recordRecentAuras(buffs, debuffs)

		local tExists, tHostile, tDead, tHpPct, tCreature = readTargetState()
		local manaPct, cp, stance = readPlayerResources()
		local known, usable = buildKnownAndUsable()
		local srvOverlays = collectServerOverlaySpells()
		local cdmMap = readCooldownManagerProcs()
		local freeMap = collectFreeInstantRules()
		local castMap = collectCastTimeRules()
		local nativeHandled = nil
		if ns.AuraEngine and ns.AuraEngine.isActive and ns.AuraEngine.isActive() then
			nativeHandled = {}
			for _, r in ipairs(ns.RULES) do
				if ns.AuraEngine.handlesRule(r.id) then nativeHandled[r.id] = true end
			end
			if type(db.customRules) == "table" then
				for _, r in ipairs(db.customRules) do
					if ns.AuraEngine.handlesRule(r.id) then nativeHandled[r.id] = true end
				end
			end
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
			usableSpells = usable,
			knownSpells = known,
			resolvedNames = resolvedNames,
			customRules = db.customRules,
		}

		activations = P.evaluateRules(ns.RULES, db.rules, state, db)
		for i = 1, #activations do
			local act = activations[i]
			if act.icon == act.rule.fallbackIcon or not act.icon then
				act.icon = Core.getRuleIcon(act.rule)
			end
		end
		updateProcAnalytics(activations)
	end

	currentActivations = activations

	local function keybindOf(act)
		if ns.Glow and ns.Glow.getKeybindForRule then
			return ns.Glow.getKeybindForRule(act.rule, resolvedGlowNames[act.id])
		end
		return ""
	end

	if ns.Overlay and ns.Overlay.render then
		ns.Overlay.render(activations, db, keybindOf, isPreview)
	end
	if ns.CursorHUD and ns.CursorHUD.render then
		local mousePreview = isPreview or (ns.UI and ns.UI.isMouseTabOpen and ns.UI.isMouseTabOpen()) or false
		ns.CursorHUD.render(activations, db, playerClass, inCombat, mousePreview)
	end
	if ns.Glow and ns.Glow.apply then
		ns.Glow.apply(activations, db, resolvedGlowNames)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Public Actions & Rule Management

function Core.changed()
	if not db then return end
	if ns.Overlay and ns.Overlay.applySettings then
		ns.Overlay.applySettings(db)
	end
	if ns.AuraEngine and ns.AuraEngine.applySettings then
		ns.AuraEngine.applySettings(db)
	end
	Core.syncBlizzardCdmVisibility()
	Core.evaluate()
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

function Core.setTestMode(on, cls)
	testMode = on and true or false
	previewClass = testMode and cls or nil
	singlePreviewId = nil
	Core.evaluate()
	if not testMode and ns.UI and ns.UI.onPreviewEnded then
		ns.UI.onPreviewEnded()
	end
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

function Core.stopPreview()
	testMode = false
	previewClass = nil
	singlePreviewId = nil
	singlePreviewUntil = 0
	Core.evaluate()
	if ns.UI and ns.UI.onPreviewEnded then ns.UI.onPreviewEnded() end
	if ns.UI and ns.UI.refresh then ns.UI.refresh() end
end

function Core.previewRule(ruleId)
	if not ruleId then return end
	singlePreviewId = ruleId
	singlePreviewUntil = now() + 4.0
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
	if C_Timer and C_Timer.After then
		C_Timer.After(4.1, function()
			if singlePreviewId == ruleId and singlePreviewUntil <= now() then
				singlePreviewId = nil
				Core.evaluate()
				if ns.UI and ns.UI.onPreviewEnded then ns.UI.onPreviewEnded() end
			end
		end)
	end
end

function Core.setRuleOverride(ruleId, field, value)
	if not db or not ruleId then return end
	if type(db.rules) ~= "table" then db.rules = {} end
	if type(db.rules[ruleId]) ~= "table" then db.rules[ruleId] = {} end
	db.rules[ruleId][field] = value
	Core.changed()
end

function Core.clearRuleOverride(ruleId, field)
	if not db or not ruleId or type(db.rules) ~= "table" then return end
	local r = db.rules[ruleId]
	if type(r) ~= "table" then return end
	if field then
		r[field] = nil
	else
		db.rules[ruleId] = nil
	end
	Core.changed()
end

-- Applies a 1-click Class & Spec visual theme set (e.g. Mage Frost / Fire / Arcane / Frostfire)
-- using DISTINCT primary/secondary visuals per skill so skills in the same class remain easily distinguishable!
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

	local sideIdx, crownIdx = 0, 0
	for _, r in ipairs(ns.RULES) do
		if r.class == classId then
			if type(db.rules[r.id]) ~= "table" then db.rules[r.id] = {} end
			local pos = db.rules[r.id].position or r.position
			local isHoriz = (pos == "TOP" or pos == "BOTTOM")
			if isHoriz then
				crownIdx = crownIdx + 1
				db.rules[r.id].art = (crownIdx == 1) and chosen.crown or (chosen.crownAlt or r.art)
			else
				sideIdx = sideIdx + 1
				db.rules[r.id].art = (sideIdx == 1) and chosen.side or (sideIdx == 2 and (chosen.sideAlt or r.art) or r.art)
			end
			db.rules[r.id].color = { chosen.color[1], chosen.color[2], chosen.color[3] }
		end
	end

	if classId == playerClass then
		db.cursorStyle = chosen.cursor or db.cursorStyle
		db.cursorColorMode = "custom"
		db.cursorCustomColor = { chosen.color[1], chosen.color[2], chosen.color[3] }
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
		sound = spec.sound or "proc",
		minStacks = tonumber(spec.minStacks) or 0,
		priority = 95,
		defaultEnabled = true,
	}
	db.customRules[#db.customRules + 1] = rule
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
	db.stripPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -135 }
	db.mainPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }
	Core.changed()
end

-- ---------------------------------------------------------------------------------------------
-- Reactive Detector via UNIT_COMBAT + UNIT_SPELLCAST_SUCCEEDED (100% legal on WoW Forever 1.60 / Classic / Midnight;
-- never registers restricted COMBAT_LOG_EVENT_UNFILTERED!).

local function openReactiveRules(eventFlag, destName)
	local t = now()
	local opened = false
	for _, raw in ipairs(ns.RULES) do
		if raw.class == playerClass and raw.trigger == "reactive" and raw.combatEvents and raw.combatEvents[eventFlag] then
			reactiveWindows[raw.id] = {
				expires = t + (raw.window or 5.0),
				triggeredAt = t,
				targetName = destName,
			}
			opened = true
		end
	end
	if opened then
		Core.evaluate()
		if C_Timer and C_Timer.After then
			C_Timer.After(5.1, function() Core.evaluate() end)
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
			if not hit and norm ~= "" and type(raw.auraNames) == "table" then
				for _, n in ipairs(raw.auraNames) do
					if P.normName(n) == norm then hit = true; break end
				end
			end
			if hit then
				P.recordStat(sessionStats, ruleId, ns.isTr() and raw.nameTr or raw.name, "used", t - (win.triggeredAt or t))
				reactiveWindows[ruleId] = nil
				activePrev[ruleId] = nil
				changed = true
			end
		end
	end
	if changed then Core.evaluate() end
end

local function onUnitCombat(unit, action)
	if not unit or not action or hasSecret(unit, action) then return end
	if unit == "target" and action == "DODGE" then
		openReactiveRules("targetDodge", "target")
	elseif unit == "player" then
		if action == "DODGE" then openReactiveRules("playerDodge", "player")
		elseif action == "PARRY" then openReactiveRules("playerParry", "player")
		elseif action == "BLOCK" then openReactiveRules("playerBlock", "player")
		end
	end
end

local function onSpellcastSucceeded(unit, _, spellId)
	if unit ~= "player" or not spellId or isSecret(spellId) then return end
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
	if addon ~= ADDON then return end
	local combat = InCombatLockdown and InCombatLockdown()
	log("BLOCKED (" .. kind .. "): " .. tostring(fn) .. " [combat=" .. (combat and "yes" or "no") .. "]")
	if debugstack then
		local ok, stack = pcall(debugstack, 2, 6, 0)
		if ok and type(stack) == "string" then log("  " .. stack:gsub("\n", " | ")) end
	end
	if combat or now() - lastBlockedSay < 30 then return end
	lastBlockedSay = now()
	Print(L("Oyun şu işlemi engelledi: ", "The game blocked this call: ") .. tostring(fn))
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

local function onSlash(raw)
	local cmd, rest = strtrim(raw or ""):match("^(%S*)%s*(.*)$")
	cmd = (cmd or ""):lower()
	rest = strtrim(rest or ""):lower()

	if cmd == "" or cmd == "pencere" or cmd == "window" or cmd == "config" then
		if ns.UI and ns.UI.toggle then ns.UI.toggle() else Print("v" .. ns.VERSION) end
	elseif cmd == "test" or cmd == "preview" or cmd == "onizle" then
		Core.setTestMode(not testMode)
		Print(testMode
			and L("Canlı önizleme AÇIK (kapatmak için tekrar /sf test).", "Live preview ON (/sf test again to stop).")
			or L("Canlı önizleme KAPALI.", "Live preview OFF."))
	elseif cmd == "lock" or cmd == "kilit" then
		db.stripLocked = not db.stripLocked
		Core.changed()
		Print(db.stripLocked
			and L("Aktif proc çubuğu kilitlendi.", "Active proc strip locked.")
			or L("Aktif proc çubuğu kilidi açıldı (sürükleyebilirsiniz).", "Active proc strip unlocked (drag to move)."))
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
		Core.changed()
		Print(L("Gerçek Türkçe harfler: ", "Native Turkish letters: ") .. tostring(db.realLetters))
	elseif cmd == "cursor" or cmd == "mouse" then
		db.cursorEnabled = not db.cursorEnabled
		Core.changed()
		Print(db.cursorEnabled
			and L("Mouse HUD AÇIK.", "Mouse HUD ON.")
			or L("Mouse HUD KAPALI.", "Mouse HUD OFF."))
	elseif cmd == "reset" then
		Core.resetPositions()
		Print(L("Konumlar ve ölçek varsayılana sıfırlandı.", "Positions and scale reset to defaults."))
	elseif cmd == "debug" or cmd == "tani" then
		local buffs, secB = scanUnitAuras("player", "HELPFUL")
		local debuffs, secD = scanUnitAuras("player", "HARMFUL")
		local srv = collectServerOverlaySpells()
		local cdm = readCooldownManagerProcs()
		local aeCount = (ns.AuraEngine and ns.AuraEngine.isActive and ns.AuraEngine.isActive()) and ns.AuraEngine.getRegisteredCount() or 0
		Print(format("class=%s enabled=%s auraEngine=%d aurasLocked=%s active=%d secretAuras=%d",
			tostring(playerClass), tostring(db.enabled), aeCount, tostring(aurasAreLocked()),
			#currentActivations, (secB or 0) + (secD or 0)))
		local bNames = {}
		for i = 1, #buffs do
			bNames[#bNames + 1] = (buffs[i].name or "?") .. "(#" .. tostring(buffs[i].spellId or "?") .. ")"
		end
		Print("Buffs(" .. #buffs .. "): " .. (#bNames > 0 and table.concat(bNames, ", ") or "-"))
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
			"Komutlar: /sf (pencere), /sf test (önizleme), /sf mouse (mouse HUD), /sf lock (çubuk kilidi), /sf on|off, /sf lang tr|en, /sf harf, /sf reset, /sf log",
			"Commands: /sf (window), /sf test (preview), /sf mouse (mouse HUD), /sf lock (strip lock), /sf on|off, /sf lang tr|en, /sf harf, /sf reset, /sf log"
		))
	end
end

-- ---------------------------------------------------------------------------------------------
-- Startup & Event Wiring

on("PLAYER_LOGIN", function()
	if type(_G.SpellForeverDB) ~= "table" then _G.SpellForeverDB = {} end
	db = _G.SpellForeverDB
	copyDefaults(db, ns.DEFAULTS)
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
		db.nativeBlizzDefaultV3 = true
	end
	ns.lang = db.lang
	ns.realLetters = db.realLetters
	ns.setBindingNames()

	if UnitClass then
		local _, cls = UnitClass("player")
		if cls and not isSecret(cls) then playerClass = cls end
	end
	if UnitGUID then
		local g = UnitGUID("player")
		if g and not isSecret(g) then playerGUID = g end
	end

	combatFlag = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false
	Core.rebuildNameCache()
	if ns.AuraEngine and ns.AuraEngine.init then
		if ns.AuraEngine.init() then
			ns.AuraEngine.registerClassRules(playerClass, db.customRules, db)
			ns.AuraEngine.applySettings(db)
		end
	end
	if ns.Overlay and ns.Overlay.init then
		ns.Overlay.init()
		ns.Overlay.applySettings(db)
	end
	Core.syncBlizzardCdmVisibility()
	if ns.CursorHUD and ns.CursorHUD.init then
		ns.CursorHUD.init()
	end
	if ns.Glow and ns.Glow.scanButtons then
		ns.Glow.scanButtons()
	end
	if ns.UI and ns.UI.init then
		ns.UI.init()
	end

	on("ADDON_ACTION_BLOCKED", function(...) onBlocked("BLOCKED", ...) end)
	on("ADDON_ACTION_FORBIDDEN", function(...) onBlocked("FORBIDDEN", ...) end)
	on("UNIT_COMBAT", onUnitCombat)
	on("UNIT_SPELLCAST_SUCCEEDED", onSpellcastSucceeded)
	on("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", function(spellId)
		if type(spellId) == "number" and not isSecret(spellId) then
			serverOverlaySpells[spellId] = { triggeredAt = now(), name = safeSpellName(spellId), icon = safeSpellIcon(spellId) }
			Core.evaluate()
		end
	end)
	on("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", function(spellId)
		if type(spellId) == "number" and not isSecret(spellId) then
			serverOverlaySpells[spellId] = nil
			Core.evaluate()
		end
	end)
	on("SPELL_ACTIVATION_OVERLAY_SHOW", function(spellId)
		if type(spellId) == "number" and not isSecret(spellId) then
			serverOverlaySpells[spellId] = { triggeredAt = now(), name = safeSpellName(spellId), icon = safeSpellIcon(spellId) }
			Core.evaluate()
		end
	end)
	on("SPELL_ACTIVATION_OVERLAY_HIDE", function(spellId)
		if spellId == nil then
			wipe(serverOverlaySpells)
			Core.evaluate()
		elseif type(spellId) == "number" and not isSecret(spellId) then
			serverOverlaySpells[spellId] = nil
			Core.evaluate()
		end
	end)
	on("UNIT_AURA", function(unit)
		if not isSecret(unit) and (unit == "player" or unit == "target") then Core.evaluate() end
	end)
	on("PLAYER_TARGET_CHANGED", function() Core.evaluate() end)
	on("UNIT_HEALTH", function(unit)
		if not isSecret(unit) and unit == "target" then Core.evaluate() end
	end)
	on("UNIT_POWER_UPDATE", function(unit)
		if not isSecret(unit) and unit == "player" then Core.evaluate() end
	end)
	on("UPDATE_SHAPESHIFT_FORM", function() Core.evaluate() end)
	on("SPELL_UPDATE_USABLE", function() Core.evaluate() end)
	on("PLAYER_REGEN_DISABLED", function()
		combatFlag = true
		setCombatTicker(true)
		Core.evaluate(true)
	end)
	on("PLAYER_REGEN_ENABLED", function()
		combatFlag = false
		setCombatTicker(false)
		Core.evaluate(false)
	end)
	on("SPELLS_CHANGED", function()
		wipe(cdmCache)
		Core.rebuildNameCache()
		if ns.Glow then ns.Glow.scanButtons() end
		Core.evaluate()
	end)
	on("ACTIONBAR_SLOT_CHANGED", function()
		if ns.Glow then ns.Glow.scanButtons() end
		Core.evaluate()
	end)
	on("ACTIONBAR_PAGE_CHANGED", function()
		if ns.Glow then ns.Glow.scanButtons() end
		Core.evaluate()
	end)
	on("UPDATE_BONUS_ACTIONBAR", function()
		if ns.Glow then ns.Glow.scanButtons() end
		Core.evaluate()
	end)
	on("UPDATE_BINDINGS", function()
		if ns.Glow then ns.Glow.scanButtons() end
		Core.evaluate()
	end)
	on("SPELL_UPDATE_COOLDOWN", function()
		if ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
	end)
	on("UNIT_SPELLCAST_START", function(unit)
		if unit == "player" and ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
	end)
	on("UNIT_SPELLCAST_STOP", function(unit)
		if unit == "player" and ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
	end)
	on("UNIT_SPELLCAST_CHANNEL_START", function(unit)
		if unit == "player" and ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
	end)
	on("UNIT_SPELLCAST_CHANNEL_STOP", function(unit)
		if unit == "player" and ns.CursorHUD and ns.CursorHUD.refreshCooldown then ns.CursorHUD.refreshCooldown() end
	end)
	on("PLAYER_ENTERING_WORLD", function()
		if UnitGUID then
			local g = UnitGUID("player")
			if g and not isSecret(g) then playerGUID = g end
		end
		combatFlag = (UnitAffectingCombat and UnitAffectingCombat("player")) or (InCombatLockdown and InCombatLockdown()) or false
		Core.rebuildNameCache()
		if ns.Glow then ns.Glow.scanButtons() end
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
	Core.setTestMode(not testMode)
end

_G.SpellForever_ToggleLock = function()
	if not db then return end
	db.stripLocked = not db.stripLocked
	Core.changed()
end

_G.SpellForever_OnAddonCompartmentClick = function()
	if ns.UI and ns.UI.toggle then ns.UI.toggle() end
end
