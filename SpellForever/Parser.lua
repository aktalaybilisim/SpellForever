local ADDON, ns = ...

-- Pure rule-matching, layout conflict resolution, formatting, and analytics logic.
-- Zero WoW API calls here so unit_test.lua can test every path directly.
local Parser = {}
ns.Parser = Parser

function Parser.stripEscapes(s)
	if type(s) ~= "string" then return "" end
	return (s:gsub("|H.-|h(.-)|h", "%1")
		:gsub("|A.-|a", "")
		:gsub("|T.-|t", "")
		:gsub("|c%x%x%x%x%x%x%x%x", "")
		:gsub("|r", ""))
end

function Parser.formatToPattern(fmt)
	if type(fmt) ~= "string" or fmt == "" then return nil end
	local escaped = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
	return "^" .. escaped:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)") .. "$"
end

function Parser.normName(s)
	if type(s) ~= "string" then return "" end
	return strtrim(s):lower()
end

-- Shortens WoW keybind labels so they sit cleanly on proc icons (e.g. "SHIFT-Q" -> "S-Q").
function Parser.shortenKeybind(k)
	if type(k) ~= "string" or k == "" then return "" end
	local s = strtrim(k):upper()
	if s == "●" or s == "?" then return "" end
	s = s:gsub("SHIFT%-", "S-")
	s = s:gsub("CTRL%-", "C-")
	s = s:gsub("ALT%-", "A-")
	s = s:gsub("NUMPAD", "N")
	s = s:gsub("MOUSEWHEELUP", "MWU")
	s = s:gsub("MOUSEWHEELDOWN", "MWD")
	s = s:gsub("MIDDLEMOUSE", "M3")
	s = s:gsub("BUTTON(%d+)", "M%1")
	s = s:gsub("BACKSPACE", "BS")
	s = s:gsub("SPACEBAR", "SPC")
	s = s:gsub("SPACE", "SPC")
	s = s:gsub("CAPSLOCK", "CAP")
	return s
end

-- Formats remaining duration cleanly without Lua 5.3 float formatting quirks.
function Parser.formatTimer(sec)
	if type(sec) ~= "number" or sec <= 0 then return "" end
	local tenths = math.floor(sec * 10 + 0.5)
	if tenths < 100 then
		local whole = math.floor(tenths / 10)
		local frac = tenths - whole * 10
		return format("%d.%d", whole, frac)
	end
	return format("%d", math.floor(sec + 0.5))
end

-- Merges base rule with optional per-rule user override table without mutating either.
function Parser.effectiveRule(rule, override)
	local ov = type(override) == "table" and override or {}
	local enabled = ov.enabled
	if enabled == nil then enabled = (rule.defaultEnabled ~= false) end
	return {
		id = rule.id,
		class = rule.class,
		category = rule.category or "proc",
		trigger = rule.trigger or "buff",
		name = rule.name,
		nameTr = rule.nameTr or rule.name,
		desc = rule.desc or "",
		descTr = rule.descTr or rule.desc or "",
		spellIds = rule.spellIds or {},
		auraNames = rule.auraNames or {},
		glowSpellIds = rule.glowSpellIds or {},
		glowSpellNames = rule.glowSpellNames or {},
		combatEvents = rule.combatEvents,
		window = rule.window,
		requiredStance = rule.requiredStance,
		stanceHint = rule.stanceHint,
		stanceHintTr = rule.stanceHintTr or rule.stanceHint,
		hpThreshold = rule.hpThreshold,
		usableAtLowHealth = rule.usableAtLowHealth,
		creatureTypes = rule.creatureTypes,
		resourceThreshold = rule.resourceThreshold,
		estDuration = rule.estDuration or 0,
		noTimer = rule.noTimer or false,
		freeInstantSpellId = rule.freeInstantSpellId,
		castTimeRatio = rule.castTimeRatio,
		splitByStacks = rule.splitByStacks or false,
		mineOnly = rule.mineOnly or false,
		combatOnly = rule.combatOnly or false,
		outerOffset = rule.outerOffset,
		iconSpellId = rule.iconSpellId,
		fallbackIcon = rule.fallbackIcon or "Interface\\Icons\\INV_Misc_QuestionMark",
		enabled = enabled,
		showOverlay = ov.showOverlay ~= false,
		showGlow = ov.showGlow ~= false,
		art = ov.art or rule.art or "arcane",
		position = ov.position or rule.position or "BOTH",
		color = ov.color or rule.color or { 0.45, 0.80, 1.00 },
		sound = ov.sound or rule.sound or "none",
		minStacks = ov.minStacks or rule.minStacks or 0,
		maxStacks = rule.maxStacks or 0,
		priority = ov.priority or rule.priority or 80,
		custom = rule.custom or false,
		kept = rule.kept or false,
		quiet = rule.quiet or false,
		each = rule.each or false,
		pressAgain = rule.pressAgain,
		againRules = rule.againRules,
	}
end

-- The procs among what is on: without the buffs you keep up (rule.kept) and those that ask for nothing (rule.quiet). The same
-- list where there are none.
function Parser.procsOf(list)
	local procs
	for i = 1, #(list or {}) do
		local kept = list[i].rule and (list[i].rule.kept or list[i].rule.quiet)
		if kept and not procs then
			procs = {}
			for k = 1, i - 1 do procs[k] = list[k] end
		elseif procs and not kept then
			procs[#procs + 1] = list[i]
		end
	end
	return procs or list
end

-- Effective rules kept between evaluations: building one costs about 2.6 KB, and evaluateRules needs every class rule
-- several times a second. An entry is rebuilt as soon as any override value differs, so nothing has to invalidate it.
-- Callers must treat the returned table as read-only.
local OVERRIDE_FIELDS = { "enabled", "showOverlay", "showGlow", "art", "position", "color", "sound", "minStacks", "priority" }
local NO_OVERRIDE = {}
local preparedRules = setmetatable({}, { __mode = "k" }) -- [base rule] = { effective, override values by OVERRIDE_FIELDS index }

function Parser.forgetRule(rule) preparedRules[rule] = nil end -- (the rule itself has changed)

local function preparedRule(rule, override)
	local ov = type(override) == "table" and override or NO_OVERRIDE
	local entry = preparedRules[rule]
	if entry then
		local same = true
		for i = 1, #OVERRIDE_FIELDS do
			if entry[i] ~= ov[OVERRIDE_FIELDS[i]] then same = false; break end
		end
		if same then return entry.effective end
	end
	entry = { effective = Parser.effectiveRule(rule, ov) }
	for i = 1, #OVERRIDE_FIELDS do entry[i] = ov[OVERRIDE_FIELDS[i]] end
	preparedRules[rule] = entry
	return entry.effective
end

local function listHasId(list, id)
	if not id or type(list) ~= "table" then return false end
	for i = 1, #list do
		if list[i] == id then return true end
	end
	return false
end

-- A rule's name lists as sets of normalised names, made once for each list. (Lists are only made new or appended to.)
local nameSets = setmetatable({}, { __mode = "k" }) -- [list] = { count, set }

local function listHasName(list, norm)
	if norm == "" or type(list) ~= "table" then return false end
	local kept = nameSets[list]
	if not kept or kept[1] ~= #list then
		kept = { #list, {} }
		for i = 1, #list do kept[2][Parser.normName(list[i])] = true end
		nameSets[list] = kept
	end
	return kept[2][norm] == true
end

-- Checks if an aura entry { spellId, name, stacks, duration, expirationTime } matches a rule.
function Parser.matchesAura(rule, aura, resolvedNames)
	if not aura then return false end
	if rule.mineOnly and aura.isMine == false then return false end
	local matched = false
	if aura.spellId and listHasId(rule.spellIds, aura.spellId) then
		matched = true
	else
		local n = aura.norm -- (kept on the aura: every rule asks for it)
		if not n then
			n = Parser.normName(aura.name)
			aura.norm = n
		end
		if n ~= "" then
			if listHasName(rule.auraNames, n) then
				matched = true
			elseif resolvedNames and resolvedNames[n] then
				matched = true
			end
		end
	end
	if not matched then return false end
	local minS = rule.minStacks or 0
	if minS > 0 then
		local st = aura.stacks or 0
		if st == 0 then st = 1 end
		if st < minS then return false end
	end
	return true
end

-- The names on the buttons, normalised, and without rank, "!" and punctuation: few names, asked again for every rule
local buttonNames = {} -- [name] = { normalised, bare or false when that is the same }

local function buttonName(name)
	if type(name) ~= "string" then return "", false end
	local kept = buttonNames[name]
	if not kept then
		local n = Parser.normName(name)
		local bare = strtrim((n:gsub("^!+", ""):gsub("%s*%([^()]*%)%s*$", ""):gsub("[%s,;:.!?]+$", "")))
		kept = { n, bare ~= "" and bare ~= n and bare }
		buttonNames[name] = kept
	end
	return kept[1], kept[2]
end

-- Checks if an action bar slot's spell matches a rule's glow target spells.
-- Handles Classic/Forever macro rank suffixes like "Cone of Cold(Rank 5)", "Ice Lance()", and "!Pyroblast".
function Parser.matchesGlowSpell(rule, spellId, spellName, resolvedGlowNames)
	if not rule then return false end
	if spellId and listHasId(rule.glowSpellIds, spellId) then return true end
	local n, base = buttonName(spellName)
	if n == "" then return false end
	if listHasName(rule.glowSpellNames, n) then return true end
	if resolvedGlowNames and resolvedGlowNames[n] then return true end
	if base then
		if listHasName(rule.glowSpellNames, base) then return true end
		if resolvedGlowNames and resolvedGlowNames[base] then return true end
	end
	return false
end

-- Of a buff you keep up (rule.pressAgain): the small rule of the spell that is on, for its button, and whether it is time
function Parser.pressAgain(rule, spellId, remaining)
	if not rule.pressAgain then return nil, true end
	local due = remaining > 0 and remaining <= rule.pressAgain
	for _, one in ipairs(spellId and rule.againRules or {}) do
		if listHasId(one.spellIds, spellId) then return one, due end
	end
	return nil, due
end

-- Parses user input in the Custom Rule builder:
--   "48108" / "#48108"       -> spellIds={48108}, auraNames={}
--   "Hot Streak"             -> spellIds={}, auraNames={"Hot Streak"}
--   "48108, Hot Streak"      -> spellIds={48108}, auraNames={"Hot Streak"}
--   "|Hspell:48108|h[...]|h" -> spellIds={48108}, auraNames={}
function Parser.parseCustomInput(raw)
	local ids, names = {}, {}
	if type(raw) ~= "string" then return ids, names end
	for part in raw:gmatch("[^,;]+") do
		local s = strtrim(part)
		if s ~= "" then
			local linkId = s:match("|Hspell:(%d+)")
			if linkId then
				local num = tonumber(linkId)
				if num and num > 0 then ids[#ids + 1] = num end
			else
				local clean = strtrim(Parser.stripEscapes(s))
				local digits = clean:match("^#?(%d+)$")
				if digits then
					local num = tonumber(digits)
					if num and num > 0 then ids[#ids + 1] = num end
				elseif clean ~= "" then
					names[#names + 1] = clean
				end
			end
		end
	end
	return ids, names
end

local function findMatchingAura(rule, auraList, resolvedNames)
	if type(auraList) ~= "table" then return nil end
	local best = nil
	for i = 1, #auraList do
		local a = auraList[i]
		if Parser.matchesAura(rule, a, resolvedNames) then
			if not best or (a.expirationTime or 0) > (best.expirationTime or 0) then
				best = a
			end
		end
	end
	return best
end

-- Every one of them, in the game's order (rule.each): { { icon, remaining, duration } }
local function eachAura(rule, auraList, resolvedNames, now)
	local list = {}
	for i = 1, #auraList do
		local a = auraList[i]
		if #list < 2 and Parser.matchesAura(rule, a, resolvedNames) then
			local ends = a.expirationTime or 0
			list[#list + 1] = { icon = a.icon, duration = a.duration or 0, remaining = ends > 0 and math.max(0, ends - now) or 0 }
		end
	end
	return list
end

-- Evaluates all rules (built-in + custom) for the player's class against a pure state snapshot.
function Parser.evaluateRules(baseRules, overrides, state, settings)
	settings = settings or {}
	if settings.enabled == false then return {} end
	if settings.combatOnly and not state.inCombat then return {} end

	local now = state.now or 0
	local urgency = settings.urgencySeconds or 2.5
	local playerClass = state.playerClass or ""
	local active = {}
	local allRules = {}

	if type(baseRules) == "table" then
		for i = 1, #baseRules do allRules[#allRules + 1] = baseRules[i] end
	end
	if type(state.customRules) == "table" then
		for i = 1, #state.customRules do allRules[#allRules + 1] = state.customRules[i] end
	end

	for i = 1, #allRules do
		local rawRule = allRules[i]
		local classOk = (rawRule.class == playerClass or rawRule.class == "ALL" or not rawRule.class)
		local waits = rawRule.kept and settings.keptInFight and not state.inCombat
		if classOk and not waits then
			local rule = preparedRule(rawRule, overrides and overrides[rawRule.id])
			local allowBurst = (rule.category ~= "burst") or (settings.showBurst ~= false)
			if rule.enabled and allowBurst then
				local resolved = state.resolvedNames and state.resolvedNames[rule.id]
				local fired, remaining, duration, stacks, icon, stanceHint = false, 0, 0, 0, nil, nil
				local matchedUnknownId = false
				local matchedViaFallback = false
				local matchedAuraSid = nil
				local triggeredAt = now
				local each = nil

				if rule.trigger == "buff" then
					local aura = findMatchingAura(rule, state.playerBuffs, resolved)
					if aura then
						fired = true
						if rule.each then each = eachAura(rule, state.playerBuffs, resolved, now) end
						matchedAuraSid = type(aura.spellId) == "number" and aura.spellId or nil
						if matchedAuraSid and not listHasId(rule.spellIds, matchedAuraSid) then
							matchedUnknownId = true
						end
						duration = aura.duration or 0
						if aura.expirationTime and aura.expirationTime > 0 then
							remaining = math.max(0, aura.expirationTime - now)
						end
						stacks = aura.stacks or 0
						icon = aura.icon
					elseif state.cdmActiveRules and state.cdmActiveRules[rule.id] then
						-- Read-only Blizzard Cooldown Manager active buff (works in combat on WoW Forever 1.60!)
						local cdm = state.cdmActiveRules[rule.id]
						local st = cdm.stacks or 0
						if st == 0 then st = 1 end
						if (rule.minStacks or 0) == 0 or st >= rule.minStacks then
							fired = true
							if cdm.unknownId then matchedUnknownId = true end
							triggeredAt = cdm.triggeredAt or now
							if cdm.expires and cdm.expires > now then
								duration = (cdm.duration and cdm.duration > 0) and cdm.duration or (rule.estDuration or 0)
								remaining = math.max(0, cdm.expires - now)
							elseif (rule.estDuration or 0) > 0 and (triggeredAt + rule.estDuration) > now then
								duration = rule.estDuration
								remaining = math.max(0, (triggeredAt + rule.estDuration) - now)
							else
								-- Buff is still visibly active in CDM past estDuration (refreshed while secret):
								-- keep overlay/strip full cleanly instead of collapsing Mask_V to an invisible stub!
								duration = 0
								remaining = 0
							end
							stacks = cdm.stacks or 0
							icon = cdm.icon
						end
					elseif state.freeInstantRules and state.freeInstantRules[rule.id] then
						fired = true
						matchedViaFallback = true
						stacks = rule.maxStacks or 0
					elseif state.castTimeRules and state.castTimeRules[rule.id] then
						fired = true
						matchedViaFallback = true
					end

				elseif rule.trigger == "debuff" then
					local aura = findMatchingAura(rule, state.playerDebuffs, resolved)
					if aura then
						fired = true
						matchedAuraSid = type(aura.spellId) == "number" and aura.spellId or nil
						if matchedAuraSid and not listHasId(rule.spellIds, matchedAuraSid) then
							matchedUnknownId = true
						end
						duration = aura.duration or 0
						if aura.expirationTime and aura.expirationTime > 0 then
							remaining = math.max(0, aura.expirationTime - now)
						end
						stacks = aura.stacks or 0
						icon = aura.icon
					end

				elseif rule.trigger == "target_debuff" then
					if state.targetExists and state.targetHostile and not state.targetDead then
						local aura = findMatchingAura(rule, state.targetDebuffs, resolved)
						if aura then
							fired = true
							matchedAuraSid = type(aura.spellId) == "number" and aura.spellId or nil
							if matchedAuraSid and not listHasId(rule.spellIds, matchedAuraSid) then
								matchedUnknownId = true
							end
							duration = aura.duration or 0
							if aura.expirationTime and aura.expirationTime > 0 then
								remaining = math.max(0, aura.expirationTime - now)
							end
							stacks = aura.stacks or 0
							icon = aura.icon
						end
					end

				elseif rule.trigger == "reactive" then
					local known = not state.knownSpells or state.knownSpells[rule.id] ~= false
					local offCd = not state.offCooldownSpells or state.offCooldownSpells[rule.id] ~= false
					if known and offCd then
						local win = state.reactiveWindows and state.reactiveWindows[rule.id]
						local winActive = win and win.expires and win.expires > now
						local usable = state.usableSpells and state.usableSpells[rule.id] == true
						local open = winActive or usable
						-- The dodge may have been of another player's attack: in the right stance the game knows whether ours is ready
						local castable = state.castableSpells and state.castableSpells[rule.id]
						if castable ~= nil and rule.combatEvents and rule.combatEvents.targetDodge and state.stance == rule.requiredStance then
							open = castable or (winActive and usable)
						end
						if open then
							fired = true
							if winActive then
								remaining = math.max(0, win.expires - now)
								duration = rule.window or 5.0
								triggeredAt = win.triggeredAt or now
							end
							if rule.requiredStance and state.stance and state.stance > 0 and state.stance ~= rule.requiredStance then
								stanceHint = rule.stanceHint
							end
						end
					end

				elseif rule.trigger == "usable" then
					local known = not state.knownSpells or state.knownSpells[rule.id] ~= false
					if known and (not rule.combatOnly or state.inCombat) and state.usableSpells and state.usableSpells[rule.id] == true then
						fired = true
					end

				elseif rule.trigger == "execute" then
					local known = not state.knownSpells or state.knownSpells[rule.id] ~= false
					local offCd = not state.offCooldownSpells or state.offCooldownSpells[rule.id] ~= false
					local thresh = rule.hpThreshold or 20
					local low = false
					if type(state.targetHpPct) == "number" then
						low = state.targetHpPct > 0 and state.targetHpPct <= thresh
					elseif rule.usableAtLowHealth then
						-- WoW Forever hides the target's health, but only lets these spells be cast when it is low enough
						low = state.castableSpells ~= nil and state.castableSpells[rule.id] == true
					end
					if known and offCd and state.targetExists and state.targetHostile and not state.targetDead and low then
						fired = true
					end

				elseif rule.trigger == "combo_points" then
					local minCP = rule.minStacks or 5
					if state.inCombat and (state.comboPoints or 0) >= minCP then
						fired = true
						stacks = state.comboPoints or 0
					end

				elseif rule.trigger == "target_type" then
					local known = not state.knownSpells or state.knownSpells[rule.id] ~= false
					if known and state.targetExists and state.targetHostile and not state.targetDead
						and listHasName(rule.creatureTypes, Parser.normName(state.targetCreatureType))
						and (not state.usableSpells or state.usableSpells[rule.id] ~= false) then
						fired = true
					end

				elseif rule.trigger == "resource_low" then
					local thresh = rule.resourceThreshold or 20
					if state.inCombat and type(state.manaPct) == "number" and state.manaPct <= thresh then
						fired = true
					end
				end

				if fired then
					local urgent = remaining > 0 and remaining <= urgency
					local pos = rule.position
					-- Stack-split rules (e.g. Fingers of Frost): at 1 stack (or 0-application final charge) Left stays bright while Right fades/dims!
					local spentRight = (rule.splitByStacks == true and pos == "BOTH" and (stacks == 1 or stacks == 0))
					-- Suppress Lua overlay/glow ONLY when AuraEngine natively watches this rule & spell ID (never on unknown ID!).
					-- Keep fallback (castTimeRatio / freeInstant) Lua glow active while letting AuraEngine own the center overlay.
					local watched = state.auraEngineWatched and state.auraEngineWatched[rule.id]
					local spellWatched = (not matchedAuraSid) or (not watched) or (watched[matchedAuraSid] == true)
					local handledNative = (not matchedUnknownId) and spellWatched and state.auraEngineRules and state.auraEngineRules[rule.id] == true
					local handledNativeGlow = (not matchedUnknownId) and (not matchedViaFallback) and spellWatched and state.auraEngineGlowRules and state.auraEngineGlowRules[rule.id] == true
					local glowRule, due = Parser.pressAgain(rule, matchedAuraSid, remaining)
					active[#active + 1] = {
						id = rule.id,
						rule = rule,
						glowRule = glowRule,
						name = rule.name,
						nameTr = rule.nameTr,
						icon = icon or rule.fallbackIcon,
						each = each,
						art = rule.art,
						position = pos,
						spentRight = spentRight,
						color = rule.color,
						stacks = stacks,
						maxStacks = rule.maxStacks or 0,
						remaining = remaining,
						duration = duration,
						urgent = urgent,
						stanceHint = stanceHint,
						stanceHintTr = stanceHint and rule.stanceHintTr or nil,
						sound = rule.sound,
						showOverlay = (not handledNative) and rule.showOverlay and pos ~= "NONE",
						showGlow = (not handledNativeGlow) and rule.showGlow and due,
						priority = rule.priority,
						triggeredAt = triggeredAt,
					}
				end
			end
		end
	end

	-- Fallback channel: Blizzard native server spell-activation glows (works even when combat auras are secret!).
	-- Separate exact-aura coverage from glow-spell coverage so overlapping rules (e.g. Frost Nova + Fingers of Frost +
	-- Frostfire Bolt) never swallow one another, and never suppress unknown-ID / glowHit matches via handledNative!
	if type(state.serverOverlaySpells) == "table" and next(state.serverOverlaySpells) ~= nil then
		local coveredExactIds = {}
		local coveredExactNames = {}
		local coveredGlowIds = {}
		local coveredGlowNames = {}
		local activeRuleIds = {}
		local function markRuleCovered(r)
			if type(r.spellIds) == "table" then
				for j = 1, #r.spellIds do coveredExactIds[r.spellIds[j]] = true end
			end
			if type(r.auraNames) == "table" then
				for j = 1, #r.auraNames do
					local n = Parser.normName(r.auraNames[j])
					if n ~= "" then coveredExactNames[n] = true end
				end
			end
			local rRes = state.resolvedNames and state.resolvedNames[r.id]
			if type(rRes) == "table" then
				for n in pairs(rRes) do coveredExactNames[n] = true end
			end
			if type(r.glowSpellIds) == "table" then
				for j = 1, #r.glowSpellIds do coveredGlowIds[r.glowSpellIds[j]] = true end
			end
			if type(r.glowSpellNames) == "table" then
				for j = 1, #r.glowSpellNames do
					local n = Parser.normName(r.glowSpellNames[j])
					if n ~= "" then coveredGlowNames[n] = true end
				end
			end
			local gRes = state.resolvedGlowNames and state.resolvedGlowNames[r.id]
			if type(gRes) == "table" then
				for n in pairs(gRes) do coveredGlowNames[n] = true end
			end
		end
		for i = 1, #active do
			local r = active[i].rule
			activeRuleIds[r.id] = true
			markRuleCovered(r)
		end

		local classArt = {
			MAGE = "arcane", WARRIOR = "blade", ROGUE = "blade", WARLOCK = "shadow",
			PRIEST = "holy", DRUID = "nature", SHAMAN = "nature", PALADIN = "holy", HUNTER = "nature",
		}
		local cInfo = ns.CLASS_BY_ID and ns.CLASS_BY_ID[playerClass]
		local cColor = (cInfo and cInfo.color) or { 0.45, 0.80, 1.00 }

		-- Collect & deterministically sort server spell IDs (exact rule.spellIds hits first so PoM+Pyroblast picks PoM!)
		local exactAny = {}
		for i = 1, #allRules do
			local rr = allRules[i]
			if (rr.class == playerClass or rr.class == "ALL" or not rr.class) and type(rr.spellIds) == "table" then
				for j = 1, #rr.spellIds do exactAny[rr.spellIds[j]] = true end
			end
		end
		local sids = {}
		for sid, info in pairs(state.serverOverlaySpells) do
			if info and type(sid) == "number" then sids[#sids + 1] = sid end
		end
		table.sort(sids, function(a, b)
			local ea, eb = exactAny[a] == true, exactAny[b] == true
			if ea ~= eb then return ea end
			return a < b
		end)

		for idx = 1, #sids do
			local sid = sids[idx]
			local info = state.serverOverlaySpells[sid]
			local sNorm = Parser.normName(type(info) == "table" and info.name or "")
			local alreadyExact = coveredExactIds[sid] or (sNorm ~= "" and coveredExactNames[sNorm])
			if info and (not alreadyExact) then
				local bestRule, bestScore, bestExact = nil, -1, false
				local alreadyGlowCovered = coveredGlowIds[sid] or (sNorm ~= "" and coveredGlowNames[sNorm])
				for i = 1, #allRules do
					local rawRule = allRules[i]
					local classOk = (rawRule.class == playerClass or rawRule.class == "ALL" or not rawRule.class)
					if classOk then
						local eff = preparedRule(rawRule, overrides and overrides[rawRule.id])
						if not activeRuleIds[eff.id] then
							local rNames = state.resolvedNames and state.resolvedNames[eff.id]
							local gNames = state.resolvedGlowNames and state.resolvedGlowNames[eff.id]
							local exact = listHasId(eff.spellIds, sid) or (sNorm ~= "" and (listHasName(eff.auraNames, sNorm) or (rNames and rNames[sNorm])))
							-- Only allow glow-button fallback on buff/reactive/usable rules (NEVER falsely trigger target_debuff/execute/combo_points!)
							-- and skip glowHit if another active rule already owns this glow button (prevents Pyroblast glow firing PoM while Hot Streak is up!).
							local canGlowHit = (not exact) and (not alreadyGlowCovered) and (eff.trigger == "buff")
							local glowHit = canGlowHit and (listHasId(eff.glowSpellIds, sid) or (sNorm ~= "" and (listHasName(eff.glowSpellNames, sNorm) or (gNames and gNames[sNorm]))))
							if exact or glowHit then
								local score = (exact and 1000 or 0) + (eff.priority or 80)
								if score > bestScore then
									bestScore = score
									bestRule = eff
									bestExact = exact
								end
							end
						end
					end
				end

				if bestRule then
					-- Respect user disable / showBurst=false: mark covered and do NOT synthesize a bypass overlay!
					markRuleCovered(bestRule)
					local allowBurst = (bestRule.category ~= "burst") or (settings.showBurst ~= false)
					if bestRule.enabled and allowBurst then
						activeRuleIds[bestRule.id] = true
						local watched = state.auraEngineWatched and state.auraEngineWatched[bestRule.id]
						local unknownExact = bestExact and ((not listHasId(bestRule.spellIds, sid)) or (watched and not watched[sid]))
						local handledNative = (not unknownExact) and state.auraEngineRules and state.auraEngineRules[bestRule.id] == true
						local handledNativeGlow = (not unknownExact) and state.auraEngineGlowRules and state.auraEngineGlowRules[bestRule.id] == true
						active[#active + 1] = {
							id = bestRule.id,
							rule = bestRule,
							name = bestRule.name,
							nameTr = bestRule.nameTr,
							icon = (type(info) == "table" and info.icon) or bestRule.fallbackIcon,
							art = bestRule.art,
							position = bestRule.position,
							color = bestRule.color,
							stacks = 0,
							maxStacks = bestRule.maxStacks or 0,
							remaining = 0,
							duration = 0,
							urgent = false,
							sound = bestRule.sound,
							showOverlay = (not handledNative) and bestRule.showOverlay and bestRule.position ~= "NONE",
							showGlow = (not handledNativeGlow) and bestRule.showGlow,
							priority = bestRule.priority,
							triggeredAt = (type(info) == "table" and info.triggeredAt) or now,
						}
					end
				elseif not alreadyGlowCovered then
					local sName = (type(info) == "table" and info.name) or ("Spell #" .. tostring(sid))
					local sIcon = (type(info) == "table" and info.icon) or "Interface\\Icons\\INV_Misc_QuestionMark"
					local dynRule = {
						id = "server_glow_" .. tostring(sid),
						class = playerClass,
						category = "proc",
						trigger = "server",
						name = sName,
						nameTr = sName,
						spellIds = { sid },
						auraNames = { sName },
						glowSpellIds = { sid },
						glowSpellNames = { sName },
						fallbackIcon = sIcon,
						art = classArt[playerClass] or "arcane",
						position = "BOTH",
						color = cColor,
						sound = "none",
						showOverlay = true,
						showGlow = true,
						priority = 92,
					}
					active[#active + 1] = {
						id = dynRule.id,
						rule = dynRule,
						name = sName,
						nameTr = sName,
						icon = sIcon,
						art = dynRule.art,
						position = "BOTH",
						color = cColor,
						stacks = 0,
						maxStacks = 0,
						remaining = 0,
						duration = 0,
						urgent = false,
						sound = "none",
						showOverlay = true,
						showGlow = true,
						priority = 92,
						triggeredAt = (type(info) == "table" and info.triggeredAt) or now,
					}
				end
			end
		end
	end

	-- Sort highest priority first, then shortest remaining timer first (most urgent!), then id.
	table.sort(active, function(a, b)
		if a.priority ~= b.priority then return a.priority > b.priority end
		local ra = a.remaining > 0 and a.remaining or 9999
		local rb = b.remaining > 0 and b.remaining or 9999
		if ra ~= rb then return ra < rb end
		return a.id < b.id
	end)

	return active
end

-- Assigns active overlays to concentric, non-overlapping spaced screen slots:
--   Side arcs:  LEFT_1/RIGHT_1 (inner) -> LEFT_2/RIGHT_2 (+64px outer) -> LEFT_3/RIGHT_3 (+128px outer)
--   Top crowns: TOP_1 (inner) -> TOP_2 (+54px above)
--   Bottom:     BOTTOM_1 (inner) -> BOTTOM_2 (-54px below)
-- Multiple simultaneous side procs appear side-by-side with spacing instead of stealing TOP/BOTTOM!
local SIDE_LAYERS  = { 1, 2, 3 }
local HORIZ_LAYERS = { 1, 2 }
local QUIET_LAYERS = { "_Q1", "_Q2" }

-- `elsewhere(art, position)`: true for the pictures with a place of their own (Parser.ownPictures); they take no slot.
function Parser.assignSlots(activations, elsewhere)
	local slots = {} -- slotKey (e.g. "LEFT_1", "RIGHT_1", "LEFT_2", "TOP_1") -> activation
	if type(activations) ~= "table" then return slots end

	local function claimBoth(act)
		for _, k in ipairs(SIDE_LAYERS) do
			local lk, rk = "LEFT_" .. k, "RIGHT_" .. k
			if not slots[lk] and not slots[rk] then
				slots[lk] = act
				slots[rk] = act
				return true
			end
		end
		return false
	end

	local function claimAxis(prefix, layers, act)
		for _, k in ipairs(layers) do
			local key = prefix .. "_" .. k
			if not slots[key] then
				slots[key] = act
				return true
			end
		end
		return false
	end

	-- (Parser.quietPlace)
	local function claimQuiet(act, pos)
		if not (act.rule and act.rule.quiet) then return false end
		local a, b = pos == "BOTH" and "LEFT" or pos, pos == "BOTH" and "RIGHT" or pos
		for _, k in ipairs(QUIET_LAYERS) do
			if not slots[a .. k] and not slots[b .. k] then
				slots[a .. k], slots[b .. k] = act, act
				return true
			end
		end
		return false
	end

	for i = 1, #activations do
		local act = activations[i]
		if act.showOverlay and not (elsewhere and elsewhere(act.art, act.position)) then
			local pos = act.at or act.position -- (`at`: where Overlay.render has it)
			if pos == "NONE" or claimQuiet(act, pos) then
				-- (it has its place, or none)
			elseif pos == "BOTH" then
				claimBoth(act)
			elseif pos == "LEFT" or pos == "RIGHT" then
				claimAxis(pos, SIDE_LAYERS, act)
				if Parser.bothOnOneSide(act.rule, pos) and (act.stacks or 0) >= 2 then claimAxis(pos, SIDE_LAYERS, act) end
			elseif pos == "TOP" then
				if not claimAxis("TOP", HORIZ_LAYERS, act) then
					claimAxis("BOTTOM", HORIZ_LAYERS, act)
				end
			elseif pos == "BOTTOM" then
				if not claimAxis("BOTTOM", HORIZ_LAYERS, act) then
					claimAxis("TOP", HORIZ_LAYERS, act)
				end
			end
		end
	end

	-- Back-compat convenience aliases for layer 1 (used by unit checks / external callers)
	slots.LEFT   = slots.LEFT_1
	slots.RIGHT  = slots.RIGHT_1
	slots.TOP    = slots.TOP_1
	slots.BOTTOM = slots.BOTTOM_1
	return slots
end

local function clampScale(v)
	return math.max(0.5, math.min(1.8, tonumber(v) or 1))
end

-- How big the on-screen group is. Returns the pictures' scale, the share by which everything between and around them
-- (gaps, countdowns) grows with it, and the spread at that size. `overlayScaleBase` is the Scale at which the spread and
-- the timer size in the settings were chosen: 1, or the Scale a profile had when Scale still grew the pictures only.
-- `size`: another scale than the group's.
function Parser.overlaySize(settings, size)
	local scale = clampScale(size or settings.overlayScale)
	local grow = scale / clampScale(settings.overlayScaleBase)
	return scale, grow, (tonumber(settings.overlaySpread) or 128) * grow
end

-- The order of the Live Buff Catcher. What is on you now comes first: procs, the newest on top, then the long buffs, the
-- longest on top (world buffs before your own armor). After those what was seen before, procs first.
function Parser.catcherOrder(a, b)
	if a.onYou ~= b.onYou then return a.onYou end
	if a.shortProc ~= b.shortProc then return a.shortProc end
	if a.onYou and not a.shortProc and a.duration ~= b.duration then return a.duration > b.duration end
	if a.gainedAt ~= b.gainedAt then return a.gainedAt > b.gainedAt end
	if a.name ~= b.name then return a.name < b.name end
	return (a.spellId or 0) < (b.spellId or 0)
end

-- The pictures with a place of their own: the game's frames with a buff's icon in them (`isFrame(art, position)`).
-- Returns { id, rule, nth } for each that this class can see. `nth` counts them at the top and at the bottom; it is 0 for a
-- row of runes (`row`), which stands closer to the character, and -1 for a pair of them (rule.each), beside its head.
function Parser.ownPictures(rules, customRules, settings, class, isFrame)
	local list, count = {}, { TOP = 0, BOTTOM = 0 }
	local function add(raw)
		if raw.class and raw.class ~= class and raw.class ~= "ALL" then return end
		local rule = preparedRule(raw, settings.rules and settings.rules[raw.id])
		if not (rule.enabled and rule.showOverlay) then return end
		local own, row = isFrame(rule.art, rule.position)
		if not own then return end
		if rule.category == "burst" and settings.showBurst == false then return end
		if row then
			list[#list + 1] = { id = raw.id, rule = rule, nth = 0, row = true }
			return
		end
		if rule.each then
			list[#list + 1] = { id = raw.id, rule = rule, nth = -1 }
			return
		end
		count[rule.position] = count[rule.position] + 1
		list[#list + 1] = { id = raw.id, rule = rule, nth = count[rule.position] }
	end
	for _, raw in ipairs(rules) do add(raw) end
	for _, raw in ipairs(type(customRules) == "table" and customRules or {}) do add(raw) end
	return list
end

-- What one sees of the side pictures, at 100%: they are empty at both sides. Half a bar's width and height; where a ring
-- begins and ends, counted from its frame's inner edge, and half its height; the second ring stands RING_STEP further out
-- and is a tenth bigger (Overlay.lua). Between two of them is BAR_GAP.
local BAR_HALF, BAR_HIGH, BAR_GAP = 24, 84, 10
local RING_FROM, RING_TO, RING_HIGH, RING_STEP = 22, 104, 118, 76
-- The first bar of a side stands beside the character (BODY: so much room for half of it, with the glow of a shield around
-- it), and BAR_DOWN lower than the pictures, as it does itself. The pictures make room for BESIDE bars of a side, as long
-- as the first of them would not push them more than ROOM further out.
local BODY, BAR_DOWN, BESIDE, ROOM = 61, 38, 2, 100

function Parser.barHalf(size) return BAR_HALF * size end

-- [side] = how many bars stand in its row (Bars.lua keeps it)
Parser.barCount = { LEFT = 0, RIGHT = 0 }

-- Where such a picture stands until it is moved: over the group's own picture at the top (under it at the bottom), the
-- next ones further out; the first bar of a side (LEFT, RIGHT) beside the character. From the middle of the screen to its
-- middle.
function Parser.ownHome(settings, position, nth, size)
	local scale, _, spread = Parser.overlaySize(settings)
	local midX, midY = settings.overlayOffsetX or 0, settings.overlayOffsetY or 0
	if position == "LEFT" or position == "RIGHT" then
		local aside = BODY * scale + BAR_HALF * size
		return midX + (position == "LEFT" and -aside or aside), midY - BAR_DOWN * scale
	end
	if nth == 0 then -- (at the feet, on the inner edge of the group's own picture there)
		local x, y = Parser.picturePlace(settings, position)
		return midX + x, midY + y + (position == "BOTTOM" and 42 or -42) * scale
	end
	if nth == -1 then return midX - (BODY + 36) * scale, midY + 64 * scale end -- (the first one; Parser.twinPlace)
	local away = spread * 0.75 + (74 + (nth - 1) * 95) * scale + 59 * size
	return midX, midY + (position == "BOTTOM" and -away or away)
end

-- The second frame of a pair (rule.each), whose first one has its middle at `x`: opposite it, on the other side of the
-- character. Where they would meet, beside it.
function Parser.twinPlace(settings, x, size)
	local midX = settings.overlayOffsetX or 0
	if math.abs(x - midX) < 40 * size then return x + 62 * size end
	return 2 * midX - x
end

-- The first bar of a side in `rows` (settings.barRows; nil: none was ever moved): how far out from the middle of the group
-- it is, its y, whether the row was moved, whether it is as high as the pictures, and how far it is to the next one
local function rowOf(settings, rows, position)
	local scale = Parser.overlaySize(settings)
	local size = clampScale(settings.ownSizes and settings.ownSizes.bars or settings.overlayScale)
	local row, x, y = rows and rows[position], Parser.ownHome(settings, position, 1, size)
	if row then x, y = row.x, row.y end
	local out = (x - (settings.overlayOffsetX or 0)) * (position == "LEFT" and -1 or 1)
	local level = math.abs(y - (settings.overlayOffsetY or 0)) < RING_HIGH * scale + BAR_HIGH * size
	return out, y, row ~= nil, level, 2 * BAR_HALF * size + BAR_GAP * scale, size
end

-- How far from the middle the frames of the side pictures begin: as the spread says, or further out, on both sides alike,
-- where bars stand beside the character and need the room
function Parser.sideDistance(settings, rows)
	local scale, _, spread = Parser.overlaySize(settings)
	local least = spread * 0.72
	local dist = least
	for side, count in pairs(Parser.barCount) do
		local out, _, _, level, step, size = rowOf(settings, rows, side)
		local need = out + BAR_HALF * size + (BAR_GAP - RING_FROM) * scale
		if count > 0 and level and out > 0 and need <= least + ROOM * scale then
			dist = math.max(dist, need + (math.min(count, BESIDE) - 1) * step)
		end
	end
	return dist
end

-- Where a picture for both sides goes: the settings can have all of them on one side
function Parser.sideOf(settings, position)
	local one = settings.sidePictures
	return position == "BOTH" and (one == "LEFT" or one == "RIGHT") and one or position
end

-- A buff of two charges, each with a picture of its own, both on one side: the second one stands behind the first
function Parser.bothOnOneSide(rule, position)
	return rule ~= nil and rule.splitByStacks == true and (position == "LEFT" or position == "RIGHT")
end

local function pictureScale(settings, side)
	return clampScale(settings.pictureSizes and settings.pictureSizes[side] or settings.overlayScale)
end

-- The middle of the first picture of a side (LEFT, RIGHT, TOP, BOTTOM) until it is moved, from the middle of the group, and
-- its scale
function Parser.pictureHome(settings, side)
	local _, _, spread = Parser.overlaySize(settings)
	local scale = pictureScale(settings, side)
	if side == "LEFT" or side == "RIGHT" then
		local away = Parser.sideDistance(settings, settings.barRows) + math.floor(118 * scale + 0.5) / 2
		return side == "LEFT" and -away or away, 0, scale
	end
	local away = spread * 0.75 + math.floor(120 * scale + 0.5) / 2
	return 0, side == "BOTTOM" and -away or away, scale
end

-- The same where it is now, and whether the player put it there (settings.picturePlaces: at size 100%, so the group grows and
-- shrinks as a whole)
function Parser.picturePlace(settings, side)
	local at = settings.picturePlaces and settings.picturePlaces[side]
	if not at then return Parser.pictureHome(settings, side) end
	local group = Parser.overlaySize(settings)
	return at.x * group, at.y * group, pictureScale(settings, side), true
end

-- A quiet picture (rule.quiet) is two thirds as big and stands inside of the first picture of its side, which has its middle at
-- x, y: where it stands then and its size. `nth`: 0, or 1 for a second one there (below the first, or beside it).
local QUIET = 0.65
function Parser.quietPlace(side, x, y, scale, nth)
	local horiz = side == "TOP" or side == "BOTTOM"
	local w, h = math.floor((horiz and 236 or 118) * QUIET * scale + 0.5), math.floor((horiz and 118 or 236) * QUIET * scale + 0.5)
	local at = horiz and y or x
	local away = math.abs(at)
	-- (their frames meet, the pictures in them do not: those are empty at the edges. Where the pictures are close to the
	-- character, this one stays beside it.)
	local new = math.max(away - (horiz and 64 or 84) * scale, math.min(away, (BODY + (horiz and 19 or 38)) * scale))
	if at < 0 then new = -new end
	if horiz then return x + (nth or 0) * w, new, w, h end
	return new, y - (nth or 0) * h, w, h
end

-- The pictures of a side as its bars see them, from the middle of the group outward: where the first one begins and ends, where
-- the second one ends, the height of their middle, half of how high they are, and whether the player put them there
local function ringOf(settings, rows, side)
	local scale, at = pictureScale(settings, side), settings.picturePlaces and settings.picturePlaces[side]
	local edge, y = nil, 0
	if at then
		local group = Parser.overlaySize(settings)
		edge, y = at.x * group * (side == "LEFT" and -1 or 1) - 59 * scale, at.y * group
	else
		edge = Parser.sideDistance(settings, rows)
	end
	return edge + RING_FROM * scale, edge + RING_TO * scale, edge + (RING_STEP + RING_TO * 1.1) * scale, y, RING_HIGH * scale, at ~= nil
end

-- The bars of a side stand in a row: level, with the same gap. One that would stand on the proc pictures stands behind
-- them instead, and so do those after it. Two always stay side by side: where the pictures are in their way, the player put
-- them there.
function Parser.barInRow(settings, rows, position, nth)
	local scale = Parser.overlaySize(settings)
	local out, y, moved, _, step, size = rowOf(settings, rows, position)
	local from, _, to, ringY, ringHigh, put = ringOf(settings, rows, position)
	local half, gap = BAR_HALF * size, BAR_GAP * scale
	local level = math.abs(y - (settings.overlayOffsetY or 0) - ringY) < ringHigh + BAR_HIGH * size
	local inside = math.floor((from - gap - half - out) / step + 1.001) -- so many have room before the pictures
	if put then inside = math.max(inside, BESIDE) end
	local at = out + (nth - 1) * step
	if level and inside >= 1 and nth > inside and at - half < to then at = to + gap + half + (nth - inside - 1) * step end
	return (settings.overlayOffsetX or 0) + (position == "LEFT" and -at or at), y, size, moved
end

-- The row as it is when its `nth` bar was dragged to x, y
function Parser.rowThrough(settings, position, nth, x, y)
	local rows = settings.barRows
	return { x = (Parser.barInRow(settings, rows, position, 1)) + x - (Parser.barInRow(settings, rows, position, nth)), y = y }
end

-- Both rows beside the character, as far from it as the one whose first bar is at x, y, and as high. Is that one not
-- beside the character at all: as far as at first.
function Parser.rowsAround(settings, x, y)
	local midX, midY = settings.overlayOffsetX or 0, settings.overlayOffsetY or 0
	local scale, _, spread = Parser.overlaySize(settings)
	local homeX, homeY, size = Parser.barInRow(settings, nil, "RIGHT", 1)
	local away = math.abs(x - midX)
	if away < BAR_HALF * size or away > spread * 0.72 + RING_TO * scale then away = homeX - midX end
	if math.abs(y - midY) > 2 * RING_HIGH * scale then y = homeY end
	return { LEFT = { x = midX - away, y = y }, RIGHT = { x = midX + away, y = y } }
end

-- Where it is, its size, and whether it was given a place. Without one it stays with the group, and a bar in the row of its side.
function Parser.ownPlace(settings, id, position, nth)
	local at = settings.ownPlaces and settings.ownPlaces[id]
	if not at and (position == "LEFT" or position == "RIGHT") then return Parser.barInRow(settings, settings.barRows, position, nth) end
	local size = clampScale(settings.ownSizes and settings.ownSizes[id] or settings.overlayScale)
	if at then return at.x, at.y, size, true end
	local x, y = Parser.ownHome(settings, position, nth, size)
	return x, y, size, false
end

-- What a dragged bar docks to (Snap.dock): the other bars, `bars` = { { x, y, size } }, and the side pictures, if `ring`.
-- Boxes of what one sees of them, from the middle of the screen.
function Parser.barDock(settings, bars, ring)
	local scale = Parser.overlaySize(settings)
	local boxes = {}
	for i, at in ipairs(bars) do
		local w, h = BAR_HALF * at[3], BAR_HIGH * at[3]
		boxes[i] = { l = at[1] - w, r = at[1] + w, b = at[2] - h, t = at[2] + h }
	end
	if ring then
		for side, way in pairs({ LEFT = -1, RIGHT = 1 }) do
			local from, to, _, y, high = ringOf(settings, settings.barRows, side)
			local x = settings.overlayOffsetX or 0
			y = y + (settings.overlayOffsetY or 0) - BAR_DOWN * scale -- (where bars are level)
			boxes[#boxes + 1] = { l = x + math.min(way * from, way * to), r = x + math.max(way * from, way * to), b = y - high, t = y + high }
		end
	end
	return { boxes = boxes, gap = BAR_GAP * scale }
end

-- A bar goes to that side of the group, as far from its middle as it was. One that was moved there already stays.
function Parser.flipPlace(settings, id, to)
	local at, middle = settings.ownPlaces[id], settings.overlayOffsetX or 0
	if not at then return end
	local away = math.abs(at.x - middle)
	at.x = middle + (to == "RIGHT" and away or -away)
end

-- Pure session proc analytics helpers.
function Parser.recordStat(stats, ruleId, ruleName, kind, reactionSec)
	if type(stats) ~= "table" or not ruleId then return end
	local s = stats[ruleId]
	if not s then
		s = { id = ruleId, name = ruleName or ruleId, fired = 0, used = 0, expired = 0, totalReact = 0, reactCount = 0 }
		stats[ruleId] = s
	end
	if ruleName and ruleName ~= "" then s.name = ruleName end
	if kind == "fired" then
		s.fired = s.fired + 1
	elseif kind == "used" then
		s.used = s.used + 1
		if type(reactionSec) == "number" and reactionSec >= 0 and reactionSec < 60 then
			s.totalReact = s.totalReact + reactionSec
			s.reactCount = s.reactCount + 1
		end
	elseif kind == "expired" then
		s.expired = s.expired + 1
	end
end

function Parser.summarizeStats(stats)
	local rows = {}
	if type(stats) ~= "table" then return rows end
	for _, s in pairs(stats) do
		local resolved = s.used + s.expired
		local pct = resolved > 0 and math.floor((s.used / resolved) * 100 + 0.5) or 0
		local avg = s.reactCount > 0 and (s.totalReact / s.reactCount) or 0
		rows[#rows + 1] = {
			id = s.id,
			name = s.name,
			fired = s.fired,
			used = s.used,
			expired = s.expired,
			useRatePct = pct,
			avgReaction = avg,
		}
	end
	table.sort(rows, function(a, b)
		if a.fired ~= b.fired then return a.fired > b.fired end
		return a.name < b.name
	end)
	return rows
end

-- Pure Mouse Cursor HUD resolver (testable without game API calls).
local CURSOR_SIZE_PX = { small = 36, medium = 48, large = 62, xlarge = 78 }
local CURSOR_DEFAULT_PRESETS = {
	MAGE    = { style = "rune_ring", color = { 0.41, 0.80, 0.94 } },
	WARRIOR = { style = "reticle",   color = { 0.92, 0.70, 0.34 } },
	ROGUE   = { style = "crescent",  color = { 1.00, 0.92, 0.32 } },
	WARLOCK = { style = "rune_ring", color = { 0.72, 0.38, 1.00 } },
	PRIEST  = { style = "halo",      color = { 1.00, 0.96, 0.76 } },
	DRUID   = { style = "crescent",  color = { 1.00, 0.54, 0.14 } },
	SHAMAN  = { style = "rune_ring", color = { 0.20, 0.68, 1.00 } },
	PALADIN = { style = "halo",      color = { 1.00, 0.78, 0.46 } },
	HUNTER  = { style = "reticle",   color = { 0.58, 0.88, 0.38 } },
}

function Parser.resolveCursorHUD(settings, playerClass, topActivation, inCombat, isPreview)
	settings = settings or {}
	local enabled = settings.enabled ~= false and settings.cursorEnabled ~= false
	if not enabled then
		return { visible = false }
	end

	local mode = settings.cursorMode or "combat"
	local procActive = topActivation ~= nil
	local visible = false
	if isPreview then
		visible = true
	elseif mode == "always" then
		visible = true
	elseif mode == "combat" then
		visible = inCombat == true or procActive
	elseif mode == "proc" then
		visible = procActive
	end

	local presets = ns.CLASS_CURSOR_PRESETS or CURSOR_DEFAULT_PRESETS
	local preset = presets[playerClass] or presets.MAGE
	local style = settings.cursorStyle or "comet_star"
	if style == "class_auto" then style = preset.style end

	local color
	if procActive and settings.cursorProcReact ~= false and topActivation.color then
		color = topActivation.color
	elseif settings.cursorColorMode == "class" then
		color = preset.color
	elseif type(settings.cursorCustomColor) == "table" then
		color = settings.cursorCustomColor
	else
		color = { 0.45, 0.88, 1.00 }
	end

	local sizePx = CURSOR_SIZE_PX[settings.cursorSize or "medium"] or 48
	local hideRing = (style == "trail_only")
	local spinSpeed = 0
	if settings.cursorSpin ~= false and not hideRing then
		if procActive and settings.cursorProcReact ~= false then
			spinSpeed = (style == "crescent" or style == "rune_ring" or style == "void_vortex" or style == "phoenix_sun") and 0.72 or 0.45
		elseif style == "crescent" or style == "void_vortex" or style == "phoenix_sun" then
			spinSpeed = 0.30
		elseif style == "rune_ring" or style == "hex_sigil" or style == "frost_flake" or style == "dragon_orb" then
			spinSpeed = 0.16
		elseif style == "comet_star" or style == "nova_flare" then
			spinSpeed = 0.22
		end
	end

	local trailId = settings.cursorTrail
	if trailId == nil then trailId = "comet_star" end
	local trailDef = (ns.CURSOR_TRAIL_BY_ID and ns.CURSOR_TRAIL_BY_ID[trailId]) or nil
	local trailLenId = settings.cursorTrailLength or "medium"
	local trailLen = { life = 0.68, step = 6.0, scale = 1.0 }
	if type(ns.CURSOR_TRAIL_LENGTHS) == "table" then
		for i = 1, #ns.CURSOR_TRAIL_LENGTHS do
			if ns.CURSOR_TRAIL_LENGTHS[i].id == trailLenId then
				trailLen = ns.CURSOR_TRAIL_LENGTHS[i]
				break
			end
		end
	end

	local isStarStyle = (style == "comet_star" or style == "nova_flare")
	return {
		visible = visible,
		inCombat = inCombat == true,
		isPreview = isPreview == true,
		style = style,
		hideRing = hideRing,
		textureKey = "cursor_" .. (hideRing and "comet_star" or style),
		color = color,
		sizePx = sizePx,
		alpha = settings.cursorAlpha or 0.85,
		spinSpeed = spinSpeed,
		procActive = procActive,
		procReact = procActive and (settings.cursorProcReact ~= false),
		urgent = procActive and topActivation.urgent == true or false,
		showGcd = settings.cursorGcd ~= false,
		sparkleCore = settings.cursorSparkleCore ~= false,
		drawExtraSparkle = (settings.cursorSparkleCore ~= false) and (not isStarStyle),
		hideOnMouselook = settings.cursorHideOnMouselook ~= false,
		idleFade = settings.cursorIdleFade ~= false,
		trailId = trailId,
		trailTex = trailDef and trailDef.tex or nil,
		trailColor = trailDef and trailDef.color or nil,
		trailDriftY = trailDef and trailDef.driftY or 0,
		trailSpread = trailDef and trailDef.spread or 6,
		trailSpin = trailDef and trailDef.spin or 2.4,
		trailLife = trailLen.life or 0.68,
		trailStep = trailLen.step or 6.0,
		trailScale = trailLen.scale or 1.0,
	}
end

local GLOW_CONTRAST_PALETTE = {
	{ 1.00, 0.80, 0.22 }, -- Shatter Gold
	{ 0.80, 0.46, 1.00 }, -- Arcane Violet
	{ 0.30, 0.96, 0.56 }, -- Emerald Mint
	{ 1.00, 0.44, 0.16 }, -- Blazing Amber
	{ 0.24, 0.88, 1.00 }, -- Ice Cyan
	{ 1.00, 0.32, 0.58 }, -- Crimson Rose
}

local function colorDistSq(a, b)
	local dr = (a[1] or 1) - (b[1] or 1)
	local dg = (a[2] or 1) - (b[2] or 1)
	local db = (a[3] or 1) - (b[3] or 1)
	return dr * dr + dg * dg + db * db
end

-- Ensures overlapping procs targeting the SAME action bar button remain visually distinct even when
-- two rules share a similar base color (e.g. from a Spec Set). Zero allocations: returns baseColor or static palette entry.
function Parser.distinctGlowColor(baseColor, usedColors)
	local c = (type(baseColor) == "table") and baseColor or GLOW_CONTRAST_PALETTE[5]
	if type(usedColors) ~= "table" or #usedColors == 0 then
		return c
	end
	local tooClose = false
	for i = 1, #usedColors do
		if colorDistSq(c, usedColors[i]) < 0.18 then
			tooClose = true
			break
		end
	end
	if not tooClose then
		return c
	end
	local best = GLOW_CONTRAST_PALETTE[1]
	local bestMinDist = -1
	for p = 1, #GLOW_CONTRAST_PALETTE do
		local cand = GLOW_CONTRAST_PALETTE[p]
		local minDist = 999
		for i = 1, #usedColors do
			local d = colorDistSq(cand, usedColors[i])
			if d < minDist then minDist = d end
		end
		if minDist > bestMinDist then
			bestMinDist = minDist
			best = cand
		end
	end
	return best
end
