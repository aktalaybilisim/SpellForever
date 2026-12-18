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
	}
end

-- Effective rules kept between evaluations: building one costs about 2.6 KB, and evaluateRules needs every class rule
-- several times a second. An entry is rebuilt as soon as any override value differs, so nothing has to invalidate it.
-- Callers must treat the returned table as read-only.
local OVERRIDE_FIELDS = { "enabled", "showOverlay", "showGlow", "art", "position", "color", "sound", "minStacks", "priority" }
local NO_OVERRIDE = {}
local preparedRules = setmetatable({}, { __mode = "k" }) -- [base rule] = { effective, override values by OVERRIDE_FIELDS index }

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
		if classOk then
			local rule = preparedRule(rawRule, overrides and overrides[rawRule.id])
			local allowBurst = (rule.category ~= "burst") or (settings.showBurst ~= false)
			if rule.enabled and allowBurst then
				local resolved = state.resolvedNames and state.resolvedNames[rule.id]
				local fired, remaining, duration, stacks, icon, stanceHint = false, 0, 0, 0, nil, nil
				local matchedUnknownId = false
				local matchedViaFallback = false
				local matchedAuraSid = nil
				local triggeredAt = now

				if rule.trigger == "buff" then
					local aura = findMatchingAura(rule, state.playerBuffs, resolved)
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
					active[#active + 1] = {
						id = rule.id,
						rule = rule,
						name = rule.name,
						nameTr = rule.nameTr,
						icon = icon or rule.fallbackIcon,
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
						showGlow = (not handledNativeGlow) and rule.showGlow,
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

	for i = 1, #activations do
		local act = activations[i]
		if act.showOverlay and not (elsewhere and elsewhere(act.art, act.position)) then
			local pos = act.position
			if pos == "BOTH" then
				claimBoth(act)
			elseif pos == "LEFT" then
				claimAxis("LEFT", SIDE_LAYERS, act)
			elseif pos == "RIGHT" then
				claimAxis("RIGHT", SIDE_LAYERS, act)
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
-- Returns { id, rule, nth } for each that this class can see. `nth` counts them at the top and at the bottom.
function Parser.ownPictures(rules, customRules, settings, class, isFrame)
	local list, count = {}, { TOP = 0, BOTTOM = 0 }
	local function add(raw)
		if raw.class and raw.class ~= class and raw.class ~= "ALL" then return end
		local rule = preparedRule(raw, settings.rules and settings.rules[raw.id])
		if not (rule.enabled and rule.showOverlay and isFrame(rule.art, rule.position)) then return end
		if rule.category == "burst" and settings.showBurst == false then return end
		count[rule.position] = count[rule.position] + 1
		list[#list + 1] = { id = raw.id, rule = rule, nth = count[rule.position] }
	end
	for _, raw in ipairs(rules) do add(raw) end
	for _, raw in ipairs(type(customRules) == "table" and customRules or {}) do add(raw) end
	return list
end

-- Where such a picture stands until it is moved: over the group's own picture at the top (under it at the bottom), the
-- next ones further out. From the middle of the screen to its middle.
function Parser.ownHome(settings, position, nth, size)
	local scale, _, spread = Parser.overlaySize(settings)
	local away = spread * 0.75 + (74 + (nth - 1) * 95) * scale + 59 * size
	return settings.overlayOffsetX or 0, (settings.overlayOffsetY or 0) + (position == "BOTTOM" and -away or away)
end

-- Where it is, its size, and whether it was given a place. Without one it stays with the group.
function Parser.ownPlace(settings, id, position, nth)
	local size = clampScale(settings.ownSizes and settings.ownSizes[id] or settings.overlayScale)
	local at = settings.ownPlaces and settings.ownPlaces[id]
	if at then return at.x, at.y, size, true end
	local x, y = Parser.ownHome(settings, position, nth, size)
	return x, y, size, false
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
