local ADDON, ns = ...
local P = ns.Parser

-- Zero-taint action bar button scanner and multi-style animated glow engine.
-- NEVER parents frames to Blizzard's protected action buttons, NEVER passes a protected button
-- to SetPoint, NEVER writes fields onto buttons, and NEVER calls ActionButton_ShowOverlayGlow.
-- All glow frames live under our own UIParent child (`SpellForeverGlowRoot`) and track button
-- screen coordinates read-only via GetCenter() / GetWidth() / GetHeight() / IsVisible().
local Glow = {}
ns.Glow = Glow

local WHITE8 = "Interface\\Buttons\\WHITE8X8"
-- Fast named prefixes: optional groups check addonGlobal / probe slots before looping (0 overhead if not installed!)
local BUTTON_PREFIXES = {
	{ prefix = "ActionButton",               count = 12,  bind = "ACTIONBUTTON" },
	{ prefix = "MultiBarBottomLeftButton",   count = 12,  bind = "MULTIACTIONBAR1BUTTON" },
	{ prefix = "MultiBarBottomRightButton",  count = 12,  bind = "MULTIACTIONBAR2BUTTON" },
	{ prefix = "MultiBarRightButton",        count = 12,  bind = "MULTIACTIONBAR3BUTTON" },
	{ prefix = "MultiBarLeftButton",         count = 12,  bind = "MULTIACTIONBAR4BUTTON" },
	{ prefix = "MultiBar5Button",            count = 12,  bind = "MULTIACTIONBAR5BUTTON" },
	{ prefix = "MultiBar6Button",            count = 12,  bind = "MULTIACTIONBAR6BUTTON" },
	{ prefix = "MultiBar7Button",            count = 12,  bind = "MULTIACTIONBAR7BUTTON" },
	{ prefix = "MultiBar8Button",            count = 12,  optional = true },
	{ prefix = "BT4Button",                  count = 180, optional = true, thirdParty = true, addonGlobal = "Bartender4", probes = { "BT4Button1", "BT4Button13", "BT4Button25" } },
	{ prefix = "DominosActionButton",        count = 168, optional = true, thirdParty = true, addonGlobal = "Dominos",    probes = { "DominosActionButton1", "DominosActionButton13", "DominosActionButton73" } },
	{ prefix = "GwActionButton",             count = 60,  optional = true, thirdParty = true, probes = { "GwActionButton1", "GwActionButton13" } },
	{ prefix = "AzeriteActionButton",        count = 60,  optional = true, thirdParty = true, probes = { "AzeriteActionButton1", "AzeriteActionButton13" } },
}

-- The game's own bars whose keys we know (KeyLock.lua)
Glow.GAME_BARS = {}
for _, bar in ipairs(BUTTON_PREFIXES) do
	if bar.bind then Glow.GAME_BARS[#Glow.GAME_BARS + 1] = bar end
end

-- Grid-based third-party bars (each bar checks `_G[barPrefix..bar..btnSuffix.."1"]` before looping -> 0 wasted iterations!)
local BAR_GRIDS = {
	{ barPrefix = "ElvUI_Bar",      maxBars = 15, btnSuffix = "Button", maxBtns = 12 },
	{ barPrefix = "ElvBar",         maxBars = 10, btnSuffix = "Button", maxBtns = 12 },
	{ barPrefix = "TukuiActionBar", maxBars = 12, btnSuffix = "Button", maxBtns = 12 },
	{ barPrefix = "Tukui_Bar",      maxBars = 12, btnSuffix = "Button", maxBtns = 12 },
	{ barPrefix = "NDui_ActionBar", maxBars = 10, btnSuffix = "Button", maxBtns = 12 },
}

-- Known non-action-bar frame name prefixes excluded during one-time EnumerateFrames() fallback discovery.
local ENUM_BLACKLIST = {
	"SpellForever", "SpellBook", "SpellButton", "MacroButton", "MacroPopup",
	"ContainerFrame", "BagSlot", "Character", "PaperDoll", "Talent", "PlayerSpells",
	"Inspect", "Merchant", "Loot", "Quest", "Trade", "Bank", "Guild", "Auction",
	"HelpFrame", "WorldMap", "Minimap", "ChatFrame", "Compact", "PartyMember",
	"TargetFrame", "PlayerFrame", "FocusFrame", "NamePlate", "WeakAuras",
	"Plater", "Cell", "Grid", "VuhDo", "ElvUI_Unit", "ElvUF_", "oUF_", "SUF",
	"HealBot", "PitBull", "Plexus", "Aptechka", "ZPerl", "XPerl", "Clique",
	"Boss", "Arena",
}

local glowRoot
local scannedButtons = {}    -- array of { btn, slot, spellId, spellName, extraNames, keybind, thirdParty, source }
local scannedSpellIds = nil -- (see Glow.getScannedSpellIds)
local enumeratedButtons = {} -- cached buttons discovered once out-of-combat via EnumerateFrames()
local enumeratedOnce = false
local hasReplacedBlizzBars = false
local hookedLAB = {}         -- [lib] = true for debounced LibActionButton callbacks
local lastLabSig = setmetatable({}, { __mode = "k" })
local labCallbackOwner = {}
local pendingLabRescan = false
local pendingCombatScan = false
local rescanCallback = nil
local discoveryStats = { total = 0, blizz = 0, lab = 0, named3p = 0, enum = 0, libs = "" }
local glowFrames = {}        -- [btn] = our own UIParent-child overlay frame (never stored on btn!)
local activeGlows = {}       -- [btn] = { frame, color, style, urgent, thirdParty, _shown, _w, _h, _rectTimer }
local animFrame = CreateFrame("Frame")
local animRunning = false
local animTime = 0
local activeCount = 0

local function isSecret(v)
	if ns.isSecret then return ns.isSecret(v) end
	if issecretvalue and issecretvalue(v) then return true end
	if issecrettable and issecrettable(v) then return true end
	if canaccessvalue and not canaccessvalue(v) then return true end
	return false
end

local function ensureGlowRoot()
	if glowRoot then return glowRoot end
	glowRoot = CreateFrame("Frame", "SpellForeverGlowRoot", UIParent)
	glowRoot:SetAllPoints(UIParent)
	glowRoot:SetFrameStrata("MEDIUM")
	glowRoot:EnableMouse(false)
	return glowRoot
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

local function cleanSpellToken(s)
	if type(s) ~= "string" then return nil end
	local c = s:gsub("^%s*!+", ""):gsub("%s*%([^()]*%)%s*$", ""):match("^%s*(.-)%s*$")
	if not c or c == "" then return nil end
	-- Skip pure numeric equipment slot numbers (/use 13, /use 14, /use 10)
	if c:match("^%d+$") then return nil end
	return c
end

local function safeSpellIdByName(name)
	if isSecret(name) or type(name) ~= "string" or name == "" then return nil end
	local query = cleanSpellToken(name) or name
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, query)
		if ok and (not isSecret(info)) and type(info) == "table" and (not isSecret(info.spellID)) and type(info.spellID) == "number" and info.spellID > 0 then
			return info.spellID
		end
	end
	if GetSpellInfo then
		local ok, _, _, _, _, _, _, sid = pcall(GetSpellInfo, query)
		if ok and (not isSecret(sid)) and type(sid) == "number" and sid > 0 then return sid end
	end
	return nil
end

-- Extracts ALL candidate spell names from macrotext / macro body:
-- Handles #showtooltip, /cast, /use, /castsequence (with reset=...), [conditionals], `;` fallback clauses,
-- `(Rank X)` / `()` suffixes, `!Toggle`, and skips trinket slots like `/use 13` / `/use 14`!
local function parseMacroTextSpells(body)
	if isSecret(body) or type(body) ~= "string" or body == "" then return nil end
	local out, seen = {}, {}
	local function addClause(rawClause)
		local tok = cleanSpellToken(rawClause)
		if tok then
			local low = tok:lower()
			if not seen[low] and #out < 6 then
				seen[low] = true
				out[#out + 1] = tok
			end
		end
	end
	for line in body:gmatch("[^\r\n]+") do
		local rawSeq = line:match("^%s*/[Cc][Aa][Ss][Tt][Ss][Ee][Qq][Uu][Ee][Nn][Cc][Ee]%s+(.+)$")
		if rawSeq then
			local stripped = rawSeq:gsub("%b[]", ""):gsub("[Rr][Ee][Ss][Ee][Tt]=[^%s,]+", "")
			for clause in stripped:gmatch("[^;,]+") do
				addClause(clause)
			end
		else
			local raw = line:match("^%s*#[Ss][Hh][Oo][Ww][Tt][Oo][Oo][Ll][Tt][Ii][Pp]%s+(.+)$")
				or line:match("^%s*/[Cc][Aa][Ss][Tt]%s+(.+)$")
				or line:match("^%s*/[Uu][Ss][Ee]%s+(.+)$")
			if raw then
				local stripped = raw:gsub("%b[]", "")
				for clause in stripped:gmatch("[^;]+") do
					addClause(clause)
				end
			end
		end
	end
	return (#out > 0) and out or nil
end

-- Every button made from the game's secure template can be asked for its slot (CalculateAction), and one that has none answers
-- 1: a spell on another addon's bar then counted as the spell in slot 1 and lit up with it. Only a button with a number of
-- its own that is not set to do something else has a slot to work out; an "action" attribute is read directly.
local function worksOutSlot(btn)
	if not (btn.CalculateAction and btn.GetID) then return false end
	local ok, id = pcall(btn.GetID, btn)
	if not ok or isSecret(id) or type(id) ~= "number" or id <= 0 then return false end
	if not btn.GetAttribute then return true end
	for _, key in ipairs({ "type", "type1", "*type1" }) do
		local okT, does = pcall(btn.GetAttribute, btn, key)
		if okT and not isSecret(does) and type(does) == "string" and does ~= "" then return does == "action" end
	end
	return true
end

local function readActionSlot(btn)
	if not btn then return nil end
	-- Prefer _state_action first (LibActionButton / Bartender4 / ElvUI live paged slot)
	local slot = btn._state_action
	if isSecret(slot) or type(slot) ~= "number" then
		slot = btn.action
	end
	if (isSecret(slot) or type(slot) ~= "number") and worksOutSlot(btn) then
		local ok, v = pcall(btn.CalculateAction, btn)
		if ok and not isSecret(v) and type(v) == "number" then slot = v end
	end
	if (isSecret(slot) or type(slot) ~= "number") and btn.GetAttribute then
		local ok, v = pcall(btn.GetAttribute, btn, "action")
		if ok and not isSecret(v) and type(v) == "number" then slot = v end
	end
	if not isSecret(slot) and type(slot) == "number" and slot > 0 then return slot end
	return nil
end

Glow.readActionSlot = readActionSlot

local function readButtonKeybind(btn, bindPrefix, index)
	if btn then
		if btn.GetHotkey then
			local ok, hk = pcall(btn.GetHotkey, btn)
			if ok and not isSecret(hk) and type(hk) == "string" and hk ~= "" then
				local short = P.shortenKeybind(hk)
				if short ~= "" then return short end
			end
		end
		local hkObj = btn.HotKey
		if isSecret(hkObj) or type(hkObj) ~= "table" then hkObj = btn.hotkey end
		if (not isSecret(hkObj)) and type(hkObj) == "table" and hkObj.GetText then
			local ok, txt = pcall(hkObj.GetText, hkObj)
			if ok and not isSecret(txt) and type(txt) == "string" and txt ~= "" then
				local short = P.shortenKeybind(txt)
				if short ~= "" then return short end
			end
		end
	end
	if bindPrefix and index and GetBindingKey then
		local ok, key = pcall(GetBindingKey, bindPrefix .. index)
		if ok and not isSecret(key) and type(key) == "string" and key ~= "" then
			return P.shortenKeybind(key)
		end
	end
	return ""
end

local function resolveFromMacroBody(macroIdx)
	if isSecret(macroIdx) or not macroIdx or not GetMacroBody then return nil, nil, nil end
	local bok, body = pcall(GetMacroBody, macroIdx)
	if bok and (not isSecret(body)) and type(body) == "string" and body ~= "" then
		local parsed = parseMacroTextSpells(body)
		if parsed then
			local first = parsed[1]
			return safeSpellIdByName(first), first, parsed
		end
	end
	return nil, nil, nil
end

local function resolveFromMacroIndex(macroIdx)
	if isSecret(macroIdx) or not macroIdx then return nil, nil, nil end
	local _, _, bodyExtra = resolveFromMacroBody(macroIdx)
	if GetMacroSpell then
		local mok, mNameOrId, _, mId = pcall(GetMacroSpell, macroIdx)
		if mok and not isSecret(mNameOrId) and mNameOrId then
			if type(mNameOrId) == "number" then
				return mNameOrId, safeSpellName(mNameOrId), bodyExtra
			elseif type(mNameOrId) == "string" then
				local sid = (not isSecret(mId) and type(mId) == "number") and mId or safeSpellIdByName(mNameOrId)
				return sid, mNameOrId, bodyExtra
			end
		end
	end
	-- Conditional macros ([harm], [@mouseover], [combat]) return nil from GetMacroSpell out of combat -> parse macro body!
	return resolveFromMacroBody(macroIdx)
end

local function resolveFromActionSlot(slot)
	if not slot or not GetActionInfo then return nil, nil, nil end
	local ok, actionType, id, subType = pcall(GetActionInfo, slot)
	if not ok or isSecret(actionType) or isSecret(id) or isSecret(subType) or not actionType then return nil, nil, nil end

	if actionType == "spell" then
		return id, safeSpellName(id), nil
	elseif actionType == "macro" then
		local macroIdx = (subType ~= "spell") and id or nil
		if GetActionText and GetMacroIndexByName then
			local tok, mText = pcall(GetActionText, slot)
			if tok and not isSecret(mText) and type(mText) == "string" and mText ~= "" then
				local iok, idx = pcall(GetMacroIndexByName, mText)
				if iok and not isSecret(idx) and type(idx) == "number" and idx > 0 then macroIdx = idx end
			end
		end
		-- Since WoW 10.2 (incl. Forever 1.60.1 & Classic Era 1.15.9), spell macros return ("macro", spellID, "spell")!
		-- Still inspect GetMacroBody(macroIdx) so multi-clause conditional macros (/cast [mod:shift] Ice Lance; Frostfire Bolt) glow ALL clauses!
		if subType == "spell" and type(id) == "number" and id > 0 then
			local extra
			if macroIdx then
				local _, _, bExtra = resolveFromMacroBody(macroIdx)
				extra = bExtra
			end
			return id, safeSpellName(id), extra
		else
			return resolveFromMacroIndex(macroIdx)
		end
	end
	return nil, nil, nil
end

local function getSecureAttr(btn, a1, a2, a3)
	if not (btn and btn.GetAttribute) then return nil end
	local ok, v = pcall(btn.GetAttribute, btn, a1)
	if ok and (not isSecret(v)) and v ~= nil and v ~= "" then return v end
	if a2 then
		ok, v = pcall(btn.GetAttribute, btn, a2)
		if ok and (not isSecret(v)) and v ~= nil and v ~= "" then return v end
	end
	if a3 then
		ok, v = pcall(btn.GetAttribute, btn, a3)
		if ok and (not isSecret(v)) and v ~= nil and v ~= "" then return v end
	end
	return nil
end

-- Universal 4-way spell extractor: works for Blizzard bars, LibActionButton (ElvUI/Bartender4/Azerite/GW2),
-- Dominos, Tukui, NDui, DragonflightUI, Neuron, ConsolePort, and custom SecureActionButtons!
local function inspectButton(btn, bindPrefix, index, thirdParty, source)
	if not btn then return nil end
	local spellId, spellName, extraNames, slot

	-- 1. Direct LibActionButton / custom button GetSpellId()
	if btn.GetSpellId then
		local ok, sid = pcall(btn.GetSpellId, btn)
		if ok and (not isSecret(sid)) and type(sid) == "number" and sid > 0 then
			spellId = sid
			spellName = safeSpellName(sid)
		end
	end

	-- 2. LibActionButton GetAction() -> ("action", slot) | ("spell", sid|name) | ("macro", idx)
	if (not spellId and not spellName) and btn.GetAction then
		local ok, aType, aVal = pcall(btn.GetAction, btn)
		if ok and (not isSecret(aType)) and (not isSecret(aVal)) then
			if aType == "action" and type(aVal) == "number" and aVal > 0 then
				slot = aVal
				spellId, spellName, extraNames = resolveFromActionSlot(slot)
			elseif aType == "spell" then
				if type(aVal) == "number" and aVal > 0 then
					spellId = aVal
					spellName = safeSpellName(aVal)
				elseif type(aVal) == "string" and aVal ~= "" then
					spellName = aVal
					spellId = safeSpellIdByName(aVal)
				end
			elseif aType == "macro" then
				spellId, spellName, extraNames = resolveFromMacroIndex(aVal)
			end
		end
	end

	-- 3. Classic/Retail action slot (_state_action / .action / CalculateAction / GetAttribute("action"))
	if not spellId and not spellName then
		slot = readActionSlot(btn)
		if slot then
			spellId, spellName, extraNames = resolveFromActionSlot(slot)
		end
	end

	-- 4. Direct SecureActionButton attributes (Neuron, ConsolePort, custom spell/macro buttons without a 1..120 slot)
	if (not spellId and not spellName) and btn.GetAttribute then
		local bType = getSecureAttr(btn, "type", "type1", "*type1")
		if type(bType) == "string" then
			if bType == "spell" then
				local sp = getSecureAttr(btn, "spell", "spell1", "*spell1")
				if type(sp) == "number" and sp > 0 then
					spellId = sp
					spellName = safeSpellName(sp)
				elseif type(sp) == "string" and sp ~= "" then
					spellName = sp
					spellId = safeSpellIdByName(sp)
				end
			elseif bType == "macro" then
				local m = getSecureAttr(btn, "macro", "macro1", "*macro1")
				if m then
					spellId, spellName, extraNames = resolveFromMacroIndex(m)
				end
			elseif bType == "macrotext" then
				local body = getSecureAttr(btn, "macrotext", "macrotext1", "*macrotext1")
				if type(body) == "string" then
					local parsed = parseMacroTextSpells(body)
					if parsed then
						spellName = parsed[1]
						spellId = safeSpellIdByName(spellName)
						if #parsed > 1 then extraNames = parsed end
					end
				end
			end
		end
	end

	if not spellId and not spellName then return nil end

	return {
		btn = btn,
		slot = slot,
		spellId = spellId,
		spellName = spellName,
		extraNames = extraNames,
		keybind = readButtonKeybind(btn, bindPrefix, index),
		thirdParty = thirdParty and true or false,
		source = source or "blizz",
	}
end

local function buttonMatchesRule(info, rule, resolvedGlowNames)
	if P.matchesGlowSpell(rule, info.spellId, info.spellName, resolvedGlowNames) then
		return true
	end
	local extras = info.extraNames
	if extras then
		for i = 1, #extras do
			if P.matchesGlowSpell(rule, nil, extras[i], resolvedGlowNames) then
				return true
			end
		end
	end
	return false
end

-- The scanned buttons a rule lights. Asked for every proc on every evaluation, so the answer is kept until the next scan
-- (scanButtons) or until the rule's spells or their names in the client's language are others.
local matchCache = {} -- [rule ID] = { glowSpellIds, glowSpellNames, resolved names, buttons }

local function matchingButtons(rule, resolvedGlowNames)
	local kept = rule.id and matchCache[rule.id]
	if kept and kept.ids == rule.glowSpellIds and kept.names == rule.glowSpellNames and kept.resolved == resolvedGlowNames then
		return kept.list
	end
	local list = {}
	for i = 1, #scannedButtons do
		local info = scannedButtons[i]
		if info.btn and buttonMatchesRule(info, rule, resolvedGlowNames) then list[#list + 1] = info end
	end
	if rule.id then
		matchCache[rule.id] = { ids = rule.glowSpellIds, names = rule.glowSpellNames, resolved = resolvedGlowNames, list = list }
	end
	return list
end

local function triggerDebouncedLabRescan()
	-- In a fight too, or a bar with paging of its own keeps the glow on the old page's button. Once more after the fight.
	if InCombatLockdown and InCombatLockdown() then pendingCombatScan = true end
	if pendingLabRescan then return end
	if C_Timer and C_Timer.After then
		pendingLabRescan = true
		C_Timer.After(0.20, function()
			pendingLabRescan = false
			if InCombatLockdown and InCombatLockdown() then pendingCombatScan = true end
			if rescanCallback then
				pcall(rescanCallback)
			else
				pcall(Glow.scanButtons)
			end
		end)
	end
end

-- O(1) signature filter for LibActionButton's high-frequency OnButtonUpdate (cooldown/range/usability ticks):
-- Only schedules a debounced rescan when the button's slot or bound spell actually changed!
local function computeLabSig(btn)
	if isSecret(btn) or type(btn) ~= "table" then return nil end
	local s1 = btn._state_action
	if isSecret(s1) or type(s1) ~= "number" then s1 = btn.action end
	if isSecret(s1) or type(s1) ~= "number" then s1 = 0 end
	local s2 = 0
	if btn.GetSpellId then
		local ok, sid = pcall(btn.GetSpellId, btn)
		if ok and (not isSecret(sid)) and type(sid) == "number" then s2 = sid end
	end
	return s1 * 10000000 + s2
end

local function onLabButtonUpdate(_, btn)
	if not btn then
		triggerDebouncedLabRescan()
		return
	end
	local sig = computeLabSig(btn)
	if sig ~= nil and lastLabSig[btn] ~= sig then
		lastLabSig[btn] = sig
		triggerDebouncedLabRescan()
	end
end

function Glow.consumePendingCombatScan()
	if not pendingCombatScan then return false end
	pendingCombatScan = false
	return true
end

local function isBlacklistedName(name)
	if type(name) ~= "string" or name == "" then return false end
	for i = 1, #ENUM_BLACKLIST do
		local p = ENUM_BLACKLIST[i]
		if name:sub(1, #p) == p then return true end
	end
	return false
end

local function isInsideBlacklistedPanel(btn)
	local p = btn
	for _ = 1, 5 do
		if not (p and p.GetParent) then break end
		local ok, par = pcall(p.GetParent, p)
		if not ok or isSecret(par) or not par then break end
		if par == UIParent then break end
		if par.GetName then
			local okN, pn = pcall(par.GetName, par)
			if okN and (not isSecret(pn)) and type(pn) == "string" and isBlacklistedName(pn) then
				return true
			end
		end
		p = par
	end
	return false
end

-- Lightweight one-time out-of-combat EnumerateFrames() fallback for exotic UI addons that neither use
-- LibActionButton nor standard global prefixes (e.g. Neuron, ConsolePort, custom anonymous bars).
local function refreshEnumeratedCache()
	if InCombatLockdown and InCombatLockdown() then return end
	local enumFn = _G.EnumerateFrames
	if type(enumFn) ~= "function" then return end
	wipe(enumeratedButtons)
	enumeratedOnce = true

	local f = enumFn()
	while f do
		if not isSecret(f) then
			local okF, forbidden = true, false
			if f.IsForbidden then okF, forbidden = pcall(f.IsForbidden, f) end
			if okF and (not isSecret(forbidden)) and (not forbidden) then
				local okT, ot = false, nil
				if f.GetObjectType then okT, ot = pcall(f.GetObjectType, f) end
				if okT and (not isSecret(ot)) and (ot == "CheckButton" or ot == "Button") then
					local okN, fname = false, nil
					if f.GetName then okN, fname = pcall(f.GetName, f) end
					local nameStr = (okN and (not isSecret(fname)) and type(fname) == "string") and fname or ""
					if not isBlacklistedName(nameStr) then
						-- Exclude click-casting unit frames (Clique / HealBot / PitBull / Plexus / custom unit frames)
						local isUnitFrame = (not isSecret(f.unit)) and (f.unit ~= nil)
						if (not isUnitFrame) and f.GetAttribute then
							local okU, uAttr = pcall(f.GetAttribute, f, "unit")
							if okU and (not isSecret(uAttr)) and uAttr ~= nil and uAttr ~= "" then
								isUnitFrame = true
							end
						end
						if not isUnitFrame then
							-- Check fast action-button signatures BEFORE walking parent chain (faster!)
							local isCandidate = false
							if f.GetSpellId and f.GetAction then
								local okS, sid = pcall(f.GetSpellId, f)
								if okS and (not isSecret(sid)) and type(sid) == "number" and sid > 0 then
									isCandidate = true
								else
									local okA, aType = pcall(f.GetAction, f)
									if okA and (not isSecret(aType)) and type(aType) == "string" and aType ~= "" then
										isCandidate = true
									end
								end
							end
							if not isCandidate then
								local slot = f._state_action
								if isSecret(slot) or type(slot) ~= "number" then slot = f.action end
								local fIcon, fIconU, fHK, fhk, fGA = f.icon, f.Icon, f.HotKey, f.hotkey, f.GetAttribute
								local hasUiParts = ((not isSecret(fIcon)) and type(fIcon) == "table")
									or ((not isSecret(fIconU)) and type(fIconU) == "table")
									or ((not isSecret(fHK)) and type(fHK) == "table")
									or ((not isSecret(fhk)) and type(fhk) == "table")
									or ((not isSecret(fGA)) and type(fGA) == "function")
								if (not isSecret(slot)) and type(slot) == "number" and slot >= 1 and slot <= 240 and hasUiParts then
									isCandidate = true
								elseif f.GetAttribute then
									local bType = getSecureAttr(f, "type", "type1", "*type1")
									if bType == "action" or bType == "spell" or bType == "macro" or bType == "macrotext" then
										local okW, bw = false, nil
										if f.GetWidth then okW, bw = pcall(f.GetWidth, f) end
										local okH, bh = false, nil
										if f.GetHeight then okH, bh = pcall(f.GetHeight, f) end
										if okW and okH and (not isSecret(bw)) and (not isSecret(bh))
											and type(bw) == "number" and type(bh) == "number"
											and bw >= 18 and bw <= 96 and bh >= 18 and bh <= 96
											and math.abs(bw - bh) <= 10 then
											isCandidate = true
										end
									end
								end
							end
							if isCandidate and (not isInsideBlacklistedPanel(f)) then
								enumeratedButtons[#enumeratedButtons + 1] = f
							end
						end
					end
				end
			end
		end
		f = enumFn(f)
	end
end

local function isPrefixGroupPresent(group)
	if not group.optional then return true end
	if group.addonGlobal and _G[group.addonGlobal] ~= nil then return true end
	if _G[group.prefix .. "1"] ~= nil then return true end
	if group.probes then
		for i = 1, #group.probes do
			if _G[group.probes[i]] ~= nil then return true end
		end
	end
	return false
end

local function anyButtonVisible()
	for i = 1, #scannedButtons do
		local btn = scannedButtons[i].btn
		local ok, vis = pcall(btn.IsVisible, btn)
		if ok and not isSecret(vis) and vis then
			-- (some addons hide the game's bars by making them see-through)
			local okA, alpha = pcall(btn.GetEffectiveAlpha, btn)
			if not okA or isSecret(alpha) or type(alpha) ~= "number" or alpha > 0.05 then return true end
		end
	end
	return false
end

-- For a player whose bars only the walk over every frame finds (/sf scan did): it runs after each login
local walkAtLogin = false
function Glow.setWalkAtLogin(on) walkAtLogin = on and true or false end

function Glow.setRescanCallback(fn)
	rescanCallback = (type(fn) == "function") and fn or nil
end

function Glow.scanButtons(forceEnum)
	wipe(scannedButtons)
	wipe(matchCache)
	scannedSpellIds = nil
	local seen = {}
	local blizzCnt, labCnt, named3pCnt, enumCnt = 0, 0, 0, 0
	local libNames = {}

	local function addBtnObj(btn, bindPrefix, idx, thirdParty, source)
		if not btn or seen[btn] then return end
		seen[btn] = true
		local info = inspectButton(btn, bindPrefix, idx, thirdParty, source)
		if info then
			scannedButtons[#scannedButtons + 1] = info
			if source == "lab" then labCnt = labCnt + 1
			elseif source == "named3p" then named3pCnt = named3pCnt + 1
			elseif source == "enum" then enumCnt = enumCnt + 1
			else blizzCnt = blizzCnt + 1 end
		end
	end

	-- 1. Universal LibStub LibActionButton* discovery (ElvUI, Bartender4, AzeriteUI, GW2_UI, NDui, Tukui, KkthnxUI, SUI...)
	local libStub = _G.LibStub
	if libStub then
		local labLibs = {}
		local function checkLib(name, lib)
			if type(name) == "string" and name:sub(1, 15) == "LibActionButton" and type(lib) == "table" and lib.GetAllButtons and not labLibs[lib] then
				labLibs[lib] = name
			end
		end
		if libStub.IterateLibraries then
			local ok, iter, state, k = pcall(libStub.IterateLibraries, libStub)
			if ok and iter then
				for major, lib in iter, state, k do checkLib(major, lib) end
			end
		end
		-- Direct fallback lookups in case a LibStub wrapper lacks IterateLibraries
		local knownMajors = { "LibActionButton-1.0", "LibActionButton-1.0-ElvUI", "LibActionButton-1.0-Tukui", "LibActionButton-1.0-Azerite", "LibActionButton-1.0-GW2" }
		for i = 1, #knownMajors do
			local ok, lib = pcall(libStub, knownMajors[i], true)
			if ok and lib then checkLib(knownMajors[i], lib) end
		end
		for lib, majorName in pairs(labLibs) do
			libNames[#libNames + 1] = majorName
			if not hookedLAB[lib] and lib.RegisterCallback then
				hookedLAB[lib] = true
				-- CallbackHandler-1.0 signature is dot-called: lib.RegisterCallback(owner, eventName, func) (NO leading lib arg!)
				pcall(lib.RegisterCallback, labCallbackOwner, "OnButtonCreated", triggerDebouncedLabRescan)
				pcall(lib.RegisterCallback, labCallbackOwner, "OnButtonContentsChanged", triggerDebouncedLabRescan)
				pcall(lib.RegisterCallback, labCallbackOwner, "OnButtonUpdate", onLabButtonUpdate)
			end
			local okB, btns = pcall(lib.GetAllButtons, lib)
			if okB and type(btns) == "table" then
				for btn in pairs(btns) do
					local sig = computeLabSig(btn)
					if sig ~= nil then lastLabSig[btn] = sig end
					addBtnObj(btn, nil, nil, true, "lab")
				end
			end
		end
	end

	-- 2. Named Blizzard + fast-gated third-party prefixes (zero wasted loops if addon isn't installed!)
	for _, group in ipairs(BUTTON_PREFIXES) do
		if isPrefixGroupPresent(group) then
			local src = group.thirdParty and "named3p" or "blizz"
			for i = 1, group.count do
				local btn = _G[group.prefix .. i]
				if btn then addBtnObj(btn, group.bind, i, group.thirdParty, src) end
			end
		end
	end

	for _, grid in ipairs(BAR_GRIDS) do
		for bar = 1, grid.maxBars do
			local base = grid.barPrefix .. bar .. grid.btnSuffix
			if _G[base .. "1"] then
				for i = 1, grid.maxBtns do
					local btn = _G[base .. i]
					if btn then addBtnObj(btn, nil, nil, true, "named3p") end
				end
			end
		end
	end

	-- 3. Cached one-time out-of-combat EnumerateFrames() fallback:
	--    - "force" / true: explicit /sf scan refreshes cache out of combat
	--    - "auto": runs AT MOST ONCE per session (2.2s after login) and ONLY when no bars are known to be on the screen: no
	--      LibActionButton, no named 3p bars, and the game's own ones hidden (it looks at every frame there is: a hitch),
	--      or an earlier /sf scan found bars that nothing else finds
	--    - nil / false: zero EnumerateFrames() overhead (just re-inspects cached buttons if any)
	if forceEnum == true or forceEnum == "force"
		or (forceEnum == "auto" and not enumeratedOnce
			and (walkAtLogin or (labCnt == 0 and named3pCnt == 0 and not anyButtonVisible()))) then
		refreshEnumeratedCache()
	end
	for i = 1, #enumeratedButtons do
		local btn = enumeratedButtons[i]
		if btn and not seen[btn] then
			addBtnObj(btn, nil, nil, true, "enum")
		end
	end

	-- Only treat default Blizzard Bar 1 as replaced when an actual full bar-replacement UI exists
	-- (Dominos & DragonflightUI reuse Blizzard ActionButton1..12, so never suppress Bar 1 for them!)
	hasReplacedBlizzBars = (labCnt > 0)
		or (_G["ElvUI_Bar1Button1"] ~= nil)
		or (_G["ElvBar1Button1"] ~= nil)
		or (_G["BT4Button1"] ~= nil)
		or (_G["TukuiActionBar1Button1"] ~= nil)
		or (_G["Tukui_Bar1Button1"] ~= nil)
		or (_G["NDui_ActionBar1Button1"] ~= nil)
	discoveryStats.total = #scannedButtons
	discoveryStats.blizz = blizzCnt
	discoveryStats.lab = labCnt
	discoveryStats.named3p = named3pCnt
	discoveryStats.enum = enumCnt
	discoveryStats.libs = #libNames > 0 and table.concat(libNames, ",") or "-"
end

function Glow.getDiscoveryStats()
	return discoveryStats
end

-- The key of the button to press, and the spell on it
function Glow.getKeybindForRule(rule, resolvedGlowNames)
	if not rule then return "" end
	local fallback, spell = "", nil
	local list = matchingButtons(rule, resolvedGlowNames)
	for i = 1, #list do
		local info = list[i]
		if info.keybind ~= "" then
			local btn = info.btn
			if btn and btn.IsVisible then
				local okV, vis = pcall(btn.IsVisible, btn)
				if okV and not isSecret(vis) and vis then return info.keybind, info.spellId end
			end
			if fallback == "" then fallback, spell = info.keybind, info.spellId end
		end
	end
	return fallback, spell
end

local function hasBlizzAtlas(name)
	local ct = _G and _G.C_Texture
	if not (ct and ct.GetAtlasInfo and name) then return false end
	local ok, info = pcall(ct.GetAtlasInfo, name)
	return ok and (not isSecret(info)) and type(info) == "table"
end

-- cell: the size of one picture in pixels, for a sheet that its rows and columns do not fill
local function addFlipBook(tex, rows, cols, frames, dur, cell)
	if not (tex and tex.CreateAnimationGroup) then return nil end
	local ok, ag = pcall(tex.CreateAnimationGroup, tex)
	if not (ok and ag and ag.CreateAnimation) then return nil end
	if ag.SetLooping then pcall(ag.SetLooping, ag, "REPEAT") end
	local ok2, fb = pcall(ag.CreateAnimation, ag, "FlipBook")
	if ok2 and fb and fb.SetFlipBookRows then
		if fb.SetTarget then pcall(fb.SetTarget, fb, tex) end
		if fb.SetDuration then pcall(fb.SetDuration, fb, dur or 1.0) end
		pcall(fb.SetFlipBookRows, fb, rows)
		if fb.SetFlipBookColumns then pcall(fb.SetFlipBookColumns, fb, cols) end
		if fb.SetFlipBookFrames then pcall(fb.SetFlipBookFrames, fb, frames) end
		if cell and fb.SetFlipBookFrameWidth and fb.SetFlipBookFrameHeight then
			pcall(fb.SetFlipBookFrameWidth, fb, cell)
			pcall(fb.SetFlipBookFrameHeight, fb, cell)
		end
		pcall(ag.Play, ag)
		return ag
	end
	return nil
end

local function setDesatSafe(tex, flag)
	if tex and tex.SetDesaturated then pcall(tex.SetDesaturated, tex, flag) end
end

local function stepSpriteGrid(tex, frameIdx, rows, cols, frames, cell)
	local f = frameIdx % (frames or rows * cols)
	local col = f % cols
	local row = math.floor(f / cols)
	local cw, ch = cell or 1 / cols, cell or 1 / rows
	tex:SetTexCoord(col * cw, (col + 1) * cw, row * ch, (row + 1) * ch)
end

-- IconAlertAnts is 256 x 256 with 22 pictures of 48 x 48, five to a row: the last 16 pixels of each side are empty
local ANTS_FRAMES, ANTS_CELL = 22, 48
local function stepAnts(tex, frameIdx)
	stepSpriteGrid(tex, frameIdx, 5, 5, ANTS_FRAMES, ANTS_CELL / 256)
end

ns.Glow.addFlipBook = addFlipBook -- (Data.lua, newCall)

local function ensureGlowFrame(btn)
	local gf = glowFrames[btn]
	if gf then return gf end

	-- 100% Native Blizzard in-game action bar glow assets on our own non-secure glowRoot (UIParent).
	-- Strictly flush (bw x bh) with tight native-asset alignment + Blizzard Indicator-Gray multi-proc orbs!
	local A = ns.GLOW_ASSETS or {}
	gf = CreateFrame("Frame", nil, ensureGlowRoot())
	gf:EnableMouse(false)
	gf:SetSize(40, 40)

	-- 1) WoW Proc Glow: HD Blizzard 30-frame Proc-Loop FlipBook (or Classic 25-frame IconAlertAnts fallback)
	local procLoop = gf:CreateTexture(nil, "OVERLAY")
	procLoop:SetPoint("CENTER", gf, "CENTER", 0, 0)
	if hasBlizzAtlas(A.procLoopAtlas) and procLoop.SetAtlas then
		pcall(procLoop.SetAtlas, procLoop, A.procLoopAtlas, false)
		procLoop:SetBlendMode("BLEND")
		setDesatSafe(procLoop, true)
		gf._procLoopScale = 1.24
		gf._procLoopNativeAnim = addFlipBook(procLoop, 6, 5, 30, 1.40) ~= nil
		if not gf._procLoopNativeAnim then stepSpriteGrid(procLoop, 0, 6, 5) end
		-- The same picture once more as light: the tint alone takes away its bright core
		local hot = gf:CreateTexture(nil, "OVERLAY", nil, 1)
		hot:SetAllPoints(procLoop)
		pcall(hot.SetAtlas, hot, A.procLoopAtlas, false)
		hot:SetBlendMode("ADD")
		setDesatSafe(hot, true)
		if gf._procLoopNativeAnim then addFlipBook(hot, 6, 5, 30, 1.40) else stepSpriteGrid(hot, 0, 6, 5) end
		gf.procHot = hot
	else
		procLoop:SetTexture(A.classicAnts or "Interface\\SpellActivationOverlay\\IconAlertAnts")
		procLoop:SetBlendMode("BLEND")
		setDesatSafe(procLoop, true)
		gf._procLoopScale = 1.14
		gf._procLoopIsAnts = true
		gf._procLoopNativeAnim = addFlipBook(procLoop, 5, 5, ANTS_FRAMES, 1.18, ANTS_CELL) ~= nil
		if not gf._procLoopNativeAnim then stepAnts(procLoop, 0) end
	end
	gf.procLoop = procLoop

	-- 2) WoW Soft Aura: HD Blizzard bags-glow-white (or Classic UI-ActionButton-Border fallback)
	local bagAura = gf:CreateTexture(nil, "OVERLAY")
	bagAura:SetPoint("CENTER", gf, "CENTER", 0, 0)
	if hasBlizzAtlas(A.bagGlowAtlas) and bagAura.SetAtlas then
		pcall(bagAura.SetAtlas, bagAura, A.bagGlowAtlas, false)
		bagAura:SetBlendMode("BLEND")
		gf._bagAuraScale = 1.04
		gf._bagAuraIsAdd = false
	else
		bagAura:SetTexture(A.classicBorder or "Interface\\Buttons\\UI-ActionButton-Border")
		bagAura:SetBlendMode("ADD")
		gf._bagAuraScale = 1.26
		gf._bagAuraIsAdd = true
	end
	gf.bagAura = bagAura

	-- 3) WoW Autocast: HD Blizzard PetAutoCast-Ants (or Classic UI-ActionButton-Border) + 4 star4 sparkles
	local autoRim = gf:CreateTexture(nil, "OVERLAY")
	autoRim:SetPoint("CENTER", gf, "CENTER", 0, 0)
	if hasBlizzAtlas(A.autoAntsAtlas) and autoRim.SetAtlas then
		pcall(autoRim.SetAtlas, autoRim, A.autoAntsAtlas, false)
		autoRim:SetBlendMode("BLEND")
		setDesatSafe(autoRim, true)
		gf._autoRimScale = 1.04
		gf._autoRimIsAdd = false
	else
		autoRim:SetTexture(A.classicBorder or "Interface\\Buttons\\UI-ActionButton-Border")
		autoRim:SetBlendMode("ADD")
		gf._autoRimScale = 1.24
		gf._autoRimIsAdd = true
	end
	gf.autoRim = autoRim

	-- 4) WoW Alt Proc: HD Proc-Alt-Loop-Flipbook / PetAutoCast-Corners / Classic IconAlert innerGlow
	local procAlt = gf:CreateTexture(nil, "OVERLAY")
	procAlt:SetPoint("CENTER", gf, "CENTER", 0, 0)
	if hasBlizzAtlas(A.procAltAtlas) and procAlt.SetAtlas then
		pcall(procAlt.SetAtlas, procAlt, A.procAltAtlas, false)
		procAlt:SetBlendMode("BLEND")
		setDesatSafe(procAlt, true)
		gf._procAltScale = 1.24
		gf._procAltIsAdd = false
		gf._procAltRows, gf._procAltCols = 6, 5
		gf._procAltNativeAnim = addFlipBook(procAlt, 6, 5, 30, 1.40) ~= nil
		if not gf._procAltNativeAnim then stepSpriteGrid(procAlt, 0, 6, 5) end
	elseif hasBlizzAtlas(A.autoCornAtlas) and procAlt.SetAtlas then
		pcall(procAlt.SetAtlas, procAlt, A.autoCornAtlas, false)
		procAlt:SetBlendMode("BLEND")
		setDesatSafe(procAlt, true)
		gf._procAltScale = 1.04
		gf._procAltIsAdd = false
		gf._procAltNativeAnim = true
	else
		procAlt:SetTexture(A.classicAlert or "Interface\\SpellActivationOverlay\\IconAlert")
		procAlt:SetTexCoord(0.0078125, 0.5078125, 0.27734375, 0.52734375)
		procAlt:SetBlendMode("ADD")
		setDesatSafe(procAlt, true)
		gf._procAltScale = 1.08
		gf._procAltIsAdd = true
		gf._procAltNativeAnim = true
	end
	gf.procAlt = procAlt

	-- 5) WoW Classic Ants: Authentic 5x5 IconAlertAnts marching ants
	local classicAnts = gf:CreateTexture(nil, "OVERLAY")
	classicAnts:SetPoint("CENTER", gf, "CENTER", 0, 0)
	classicAnts:SetTexture(A.classicAnts or "Interface\\SpellActivationOverlay\\IconAlertAnts")
	classicAnts:SetBlendMode("BLEND")
	setDesatSafe(classicAnts, true)
	gf._classicAntsScale = 1.14
	gf._classicAntsNativeAnim = addFlipBook(classicAnts, 5, 5, ANTS_FRAMES, 1.12, ANTS_CELL) ~= nil
	if not gf._classicAntsNativeAnim then stepAnts(classicAnts, 0) end
	gf.classicAnts = classicAnts

	-- 6) WoW Button Flash: HD IconFrame-Mouseover (or Classic CheckButtonHilight fallback)
	local flashTex = gf:CreateTexture(nil, "OVERLAY")
	flashTex:SetPoint("CENTER", gf, "CENTER", 0, 0)
	if hasBlizzAtlas(A.mouseoverAtlas) and flashTex.SetAtlas then
		pcall(flashTex.SetAtlas, flashTex, A.mouseoverAtlas, false)
		flashTex:SetBlendMode("BLEND")
		setDesatSafe(flashTex, true)
		gf._flashScale = 1.02
		gf._flashIsAdd = false
	else
		flashTex:SetTexture(A.classicHilight or "Interface\\Buttons\\CheckButtonHilight")
		flashTex:SetBlendMode("ADD")
		gf._flashScale = 1.00
		gf._flashIsAdd = true
	end
	gf.flashTex = flashTex

	-- 7) 4 Genuine Blizzard Star Sparkles (Interface\Cooldown\star4)
	gf.sparks = {}
	for i = 1, 4 do
		local sp = gf:CreateTexture(nil, "OVERLAY", nil, 3)
		sp:SetTexture(A.classicStar or "Interface\\Cooldown\\star4")
		sp:SetBlendMode("ADD")
		sp:SetSize(10, 10)
		gf.sparks[i] = sp
	end

	-- 8) 4 reusable Native Blizzard Multi-Proc Orb Gems (Interface\COMMON\Indicator-Gray)
	local orbTex = A.pipOrb or "Interface\\COMMON\\Indicator-Gray"
	gf.pips = {}
	for i = 1, 4 do
		local pf = CreateFrame("Frame", nil, gf)
		pf:EnableMouse(false)
		pf:SetSize(8, 8)
		pf:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 2 + (i - 1) * 7, 2)
		local pbg = pf:CreateTexture(nil, "ARTWORK")
		pbg:SetTexture(orbTex)
		pbg:SetAllPoints(pf)
		pbg:SetVertexColor(0, 0, 0, 0.74)
		local pfill = pf:CreateTexture(nil, "OVERLAY")
		pfill:SetTexture(orbTex)
		pfill:SetPoint("TOPLEFT", pf, "TOPLEFT", 1, -1)
		pfill:SetPoint("BOTTOMRIGHT", pf, "BOTTOMRIGHT", -1, 1)
		setDesatSafe(pfill, true)
		pf.fill = pfill
		pf:Hide()
		gf.pips[i] = pf
	end

	gf:Hide()
	glowFrames[btn] = gf
	return gf
end

local function normalizeGlowStyle(style)
	if style == "ants" or style == "pulse" or style == "sparkle" or style == "brackets" or style == "pixel" or style == "bar" then
		return style
	end
	return "ants"
end

local function sizeNativeLayers(gf, bw, bh)
	local w, h = bw or 36, bh or 36
	gf.procLoop:SetSize(w * (gf._procLoopScale or 1.24), h * (gf._procLoopScale or 1.24))
	gf.bagAura:SetSize(w * (gf._bagAuraScale or 1.04), h * (gf._bagAuraScale or 1.04))
	gf.autoRim:SetSize(w * (gf._autoRimScale or 1.04), h * (gf._autoRimScale or 1.04))
	gf.procAlt:SetSize(w * (gf._procAltScale or 1.24), h * (gf._procAltScale or 1.24))
	gf.classicAnts:SetSize(w * (gf._classicAntsScale or 1.14), h * (gf._classicAntsScale or 1.14))
	gf.flashTex:SetSize(w * (gf._flashScale or 1.02), h * (gf._flashScale or 1.02))
end

local function applyStyleVisibility(gf, style)
	local st = normalizeGlowStyle(style)
	if st == "ants" then gf.procLoop:Show() else gf.procLoop:Hide() end
	if gf.procHot then gf.procHot:SetShown(st == "ants") end
	if st == "pulse" then gf.bagAura:Show() else gf.bagAura:Hide() end
	if st == "sparkle" then gf.autoRim:Show() else gf.autoRim:Hide() end
	if st == "brackets" then gf.procAlt:Show() else gf.procAlt:Hide() end
	if st == "pixel" then gf.classicAnts:Show() else gf.classicAnts:Hide() end
	if st == "bar" then gf.flashTex:Show() else gf.flashTex:Hide() end
	for i = 1, 4 do
		if st == "sparkle" then gf.sparks[i]:Show() else gf.sparks[i]:Hide() end
	end
end

local function applyGlowPips(gf, colors, count, allowPips)
	local showCount = (allowPips and count and count >= 2) and math.min(4, count) or 0
	for i = 1, 4 do
		local pf = gf.pips[i]
		if pf then
			if i <= showCount then
				local c = colors[i] or colors[1]
				local r, g, b = (c and c[1]) or 1, (c and c[2]) or 0.8, (c and c[3]) or 0.2
				pf.fill:SetVertexColor(r, g, b, 0.84)
				pf:Show()
			else
				pf:Hide()
			end
		end
	end
end

local function isHiddenByUiHider(btn)
	local p = btn
	for _ = 1, 6 do
		if not (p and p.GetParent) then break end
		local ok, par = pcall(p.GetParent, p)
		if not ok or isSecret(par) or not par or par == UIParent then break end
		if par.GetName then
			local okN, pn = pcall(par.GetName, par)
			if okN and (not isSecret(pn)) and type(pn) == "string" then
				local low = pn:lower()
				if low:find("hider", 1, true) or low:find("hidden", 1, true) then
					return true
				end
			end
		end
		p = par
	end
	return false
end

local function strHasCombat(v)
	return (not isSecret(v)) and type(v) == "string" and v:lower():find("combat", 1, true) ~= nil
end

-- Detects frames hidden out of combat by a Blizzard RegisterStateDriver visibility rule or third-party [combat] bar config,
-- while rejecting permanently disabled bars or wrong-stance bars so they never spawn phantom glows!
local function hasCombatVisibilityDriver(btn)
	local p = btn
	for _ = 1, 4 do
		if not p then break end
		if p.GetAttribute then
			local okH, sh = pcall(p.GetAttribute, p, "statehidden")
			if okH and (not isSecret(sh)) and sh == true then
				return true
			end
			local ok, v = pcall(p.GetAttribute, p, "state-visibility")
			if ok and strHasCombat(v) then
				return true
			end
		end
		local dbTbl = p.db
		if (not isSecret(dbTbl)) and type(dbTbl) == "table" and strHasCombat(dbTbl.visibility) then
			return true
		end
		local cfgTbl = p.config
		if (not isSecret(cfgTbl)) and type(cfgTbl) == "table" and strHasCombat(cfgTbl.visibility) then
			return true
		end
		local setsTbl = p.sets
		if (not isSecret(setsTbl)) and type(setsTbl) == "table" and strHasCombat(setsTbl.showstates) then
			return true
		end
		if not p.GetParent then break end
		local okP, par = pcall(p.GetParent, p)
		if not okP or isSecret(par) or not par or par == UIParent then break end
		p = par
	end
	return false
end

local function maxLevelOf(obj, best)
	if (not isSecret(obj)) and type(obj) == "table" and obj.GetFrameLevel then
		local ok, lv = pcall(obj.GetFrameLevel, obj)
		if ok and (not isSecret(lv)) and type(lv) == "number" and lv > best then
			return lv
		end
	end
	return best
end

local function maxButtonFrameLevel(btn)
	local best = 4
	best = maxLevelOf(btn, best)
	best = maxLevelOf(btn.cooldown, best)
	best = maxLevelOf(btn.Cooldown, best)
	best = maxLevelOf(btn.ChargeCooldown, best)
	best = maxLevelOf(btn.TextOverlayContainer, best)
	best = maxLevelOf(btn.Overlay, best)
	best = maxLevelOf(btn.Border, best)
	best = maxLevelOf(btn.__MSQ_Normal, best)
	best = maxLevelOf(btn.backdrop, best)
	return best
end

local function readButtonRect(btn, allowCombatHidden, isThirdParty)
	if not btn then return nil end
	if isHiddenByUiHider(btn) then return nil end

	local vis = true
	if btn.IsVisible then
		local okV, v = pcall(btn.IsVisible, btn)
		vis = (okV and (not isSecret(v)) and v) and true or false
	end
	local ea = 1.0
	if btn.GetEffectiveAlpha then
		local okA, a = pcall(btn.GetEffectiveAlpha, btn)
		if okA and (not isSecret(a)) and type(a) == "number" then ea = a end
	end
	if not vis then
		if not allowCombatHidden then return nil end
		-- Only allow out-of-combat hidden bars driven by a real state visibility driver (never permanently disabled bars!)
		if not hasCombatVisibilityDriver(btn) then return nil end
	elseif hasReplacedBlizzBars and (not isThirdParty) and (not allowCombatHidden) and ea < 0.05 then
		-- Skip Blizzard default buttons hidden via SetAlpha(0) by a full third-party bar replacement (ElvUI/BT4/Tukui/NDui)!
		return nil
	end

	if not btn.GetCenter then return nil end
	local okC, cx, cy = pcall(btn.GetCenter, btn)
	if not okC or isSecret(cx) or isSecret(cy) or type(cx) ~= "number" or type(cy) ~= "number" then return nil end
	local uiScale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
	local okS, bScale = false, nil
	if btn.GetEffectiveScale then okS, bScale = pcall(btn.GetEffectiveScale, btn) end
	if not okS or isSecret(bScale) or type(bScale) ~= "number" then bScale = uiScale end
	local ratio = (uiScale > 0) and (bScale / uiScale) or 1
	local okW, rawW = false, nil
	if btn.GetWidth then okW, rawW = pcall(btn.GetWidth, btn) end
	local okH, rawH = false, nil
	if btn.GetHeight then okH, rawH = pcall(btn.GetHeight, btn) end
	local bw = ((okW and not isSecret(rawW) and type(rawW) == "number" and rawW) or 36) * ratio
	local bh = ((okH and not isSecret(rawH) and type(rawH) == "number" and rawH) or 36) * ratio
	local px, py = cx * ratio, cy * ratio
	if bw < 12 or bh < 12 then return nil end
	-- Skip off-screen buttons parked outside the viewport by UI addons
	if UIParent and UIParent.GetWidth and UIParent.GetHeight then
		local okUW, uw = pcall(UIParent.GetWidth, UIParent)
		local okUH, uh = pcall(UIParent.GetHeight, UIParent)
		if okUW and okUH and (not isSecret(uw)) and (not isSecret(uh)) and type(uw) == "number" and type(uh) == "number" and uw > 100 and uh > 100 then
			if px < -40 or py < -40 or px > uw + 40 or py > uh + 40 then return nil end
		end
	end
	local strata = "MEDIUM"
	if btn.GetFrameStrata then
		local okSt, bStrata = pcall(btn.GetFrameStrata, btn)
		if okSt and (not isSecret(bStrata)) and type(bStrata) == "string" and bStrata ~= "" then
			strata = bStrata
		end
	end
	return {
		btn = btn,
		px = px,
		py = py,
		bw = bw,
		bh = bh,
		alpha = ea,
		strata = strata,
		level = maxButtonFrameLevel(btn),
	}
end

local function syncGlowPosition(gf, btn, isThirdParty)
	local r = readButtonRect(btn, false, isThirdParty)
	if not r or (r.alpha and r.alpha < 0.05) then
		gf:Hide()
		return false, 36, 36
	end
	local targetLevel = math.min(9000, (r.level or 4) + 16)
	if gf._lastPx ~= r.px or gf._lastPy ~= r.py or gf._lastW ~= r.bw or gf._lastH ~= r.bh or gf._lastStrata ~= r.strata or gf._lastLevel ~= targetLevel then
		gf._lastPx, gf._lastPy, gf._lastW, gf._lastH = r.px, r.py, r.bw, r.bh
		gf._lastStrata, gf._lastLevel = r.strata, targetLevel
		gf:ClearAllPoints()
		gf:SetPoint("CENTER", UIParent, "BOTTOMLEFT", r.px, r.py)
		gf:SetSize(r.bw, r.bh)
		sizeNativeLayers(gf, r.bw, r.bh)
		if gf.SetFrameStrata then pcall(gf.SetFrameStrata, gf, r.strata) end
		if gf.SetFrameLevel then pcall(gf.SetFrameLevel, gf, targetLevel) end
	end
	if gf._lastAlpha ~= r.alpha then
		gf._lastAlpha = r.alpha
		if gf.SetAlpha then pcall(gf.SetAlpha, gf, gf._quiet and 0 or r.alpha) end
	end
	if not gf:IsShown() then gf:Show() end
	return true, r.bw, r.bh
end

local function perimeterPoint(u, w, h)
	local p = (u % 1.0) * 4.0
	if p < 1.0 then
		return (p - 0.5) * w, h * 0.5
	elseif p < 2.0 then
		return w * 0.5, (0.5 - (p - 1.0)) * h
	elseif p < 3.0 then
		return (0.5 - (p - 2.0)) * w, -h * 0.5
	else
		return -w * 0.5, ((p - 3.0) - 0.5) * h
	end
end

local function onAnimUpdate(_, elapsed)
	if activeCount == 0 then
		animRunning = false
		animFrame:SetScript("OnUpdate", nil)
		return
	end
	local dt = elapsed or 0.016
	animTime = animTime + dt
	for btn, entry in pairs(activeGlows) do
		local gf = entry.frame
		-- Re-verify button screen rect at ~8 Hz instead of every single render frame (95%+ less CPU & GC!)
		entry._rectTimer = (entry._rectTimer or 0) + dt
		local wait = entry.act and entry.act.wait and true or nil -- (the spell cools down: no light until it is ready)
		if gf._quiet ~= wait then gf._quiet, entry._shown = wait, nil end
		if entry._shown == nil or entry._rectTimer >= 0.12 then
			entry._rectTimer = 0
			entry._shown, entry._w, entry._h = syncGlowPosition(gf, btn, entry.thirdParty)
		end
		if entry._shown then
			local w, h = entry._w or 36, entry._h or 36
			local c = entry.color
			local r, g, b = c[1] or 1, c[2] or 0.8, c[3] or 0.2
			local far = entry.act and entry.act.far -- (the target is too far away: Core.lua, markRange)
			if far then r, g, b = 1, 0.20, 0.14 end
			local speed = entry.urgent and 3.0 or 1.55
			local pulse = 0.5 + 0.5 * math.sin(animTime * speed)
			local style = entry.style

			if style == "ants" then
				local hot = gf.procHot
				gf.procLoop:SetVertexColor(r, g, b, 0.86 + 0.14 * pulse)
				if hot then hot:SetVertexColor(r * 0.7 + 0.3, g * 0.7 + 0.3, b * 0.7 + 0.3, far and 0 or 0.35 + 0.35 * pulse) end
				if not gf._procLoopNativeAnim then
					local frameIdx = math.floor(animTime * (entry.urgent and 28 or 21))
					if gf._procLoopIsAnts then stepAnts(gf.procLoop, frameIdx) else stepSpriteGrid(gf.procLoop, frameIdx, 6, 5) end
					if hot then stepSpriteGrid(hot, frameIdx, 6, 5) end
				end
			elseif style == "pulse" then
				local mul = gf._bagAuraIsAdd and 0.80 or 1.0
				gf.bagAura:SetVertexColor(r, g, b, (0.60 + 0.40 * pulse) * mul)
			elseif style == "sparkle" then
				local mul = gf._autoRimIsAdd and 0.80 or 1.0
				gf.autoRim:SetVertexColor(r, g, b, (0.70 + 0.30 * pulse) * mul)
				for i = 1, 4 do
					local px, py = perimeterPoint(animTime * (entry.urgent and 0.28 or 0.17) + (i - 1) * 0.25, math.max(8, w - 3), math.max(8, h - 3))
					gf.sparks[i]:ClearAllPoints()
					gf.sparks[i]:SetPoint("CENTER", gf, "CENTER", px, py)
					local sz = 9.0 + 1.5 * math.sin(animTime * 2.0 + i)
					gf.sparks[i]:SetSize(sz, sz)
					gf.sparks[i]:SetVertexColor(r * 0.55 + 0.45, g * 0.55 + 0.45, b * 0.55 + 0.45, 0.56)
				end
			elseif style == "brackets" then
				local mul = gf._procAltIsAdd and 0.80 or 1.0
				gf.procAlt:SetVertexColor(r, g, b, (0.86 + 0.14 * pulse) * mul)
				if not gf._procAltNativeAnim then
					stepSpriteGrid(gf.procAlt, math.floor(animTime * (entry.urgent and 28 or 21)), gf._procAltRows or 6, gf._procAltCols or 5)
				end
			elseif style == "pixel" then
				gf.classicAnts:SetVertexColor(r, g, b, 0.86 + 0.14 * pulse)
				if not gf._classicAntsNativeAnim then
					stepAnts(gf.classicAnts, math.floor(animTime * (entry.urgent and 30 or 22)))
				end
			elseif style == "bar" then
				local mul = gf._flashIsAdd and 0.80 or 1.0
				gf.flashTex:SetVertexColor(r, g, b, (0.60 + 0.40 * pulse) * mul)
			end
		end
	end
end

-- Pooled scratch tables for Glow.apply() (zero hot-path table allocations during combat!)
local lastResolved -- (for the countdown, below)
local countingOn = {} -- [button] = true: it counts down, below
local wantedMap = {}
local wantedSpecPool = setmetatable({}, { __mode = "k" })

function Glow.apply(activations, settings, resolvedGlowByRule)
	settings = settings or {}
	lastResolved = resolvedGlowByRule
	wipe(wantedMap)
	local style = normalizeGlowStyle(settings.glowStyle)
	local allowPips = (settings.glowPips ~= false)

	if settings.glowEnabled ~= false and type(activations) == "table" and #activations > 0 then
		for i = 1, #activations do
			local act = activations[i]
			if act.showGlow then
				local rule = act.glowRule or act.rule
				local resolved = resolvedGlowByRule and resolvedGlowByRule[rule.id]
				local list = matchingButtons(rule, resolved)
				for j = 1, #list do
					local info = list[j]
					local btn = info.btn
					local spec = wantedMap[btn]
					-- (five combo points light every finisher, but not the one that is still up)
					if countingOn[btn] and act.rule.trigger == "combo_points" then
						spec = nil
					elseif not spec then
						spec = wantedSpecPool[btn]
						if not spec then
							spec = { colors = {} }
							wantedSpecPool[btn] = spec
						else
							wipe(spec.colors)
						end
						spec.color = act.color
						spec.act = act
						spec.style = style
						spec.urgent = act.urgent == true
						spec.thirdParty = info.thirdParty
						spec.colors[1] = act.color
						spec.pipCount = 1
						wantedMap[btn] = spec
					else
						if act.urgent then spec.urgent = true end
						if spec.pipCount < 4 then
							local col = P.distinctGlowColor and P.distinctGlowColor(act.color, spec.colors) or act.color
							spec.pipCount = spec.pipCount + 1
							spec.colors[spec.pipCount] = col
						end
					end
				end
			end
		end
	end

	for btn, entry in pairs(activeGlows) do
		if not wantedMap[btn] then
			entry.frame:Hide()
			activeGlows[btn] = nil
		end
	end

	activeCount = 0
	for btn, spec in pairs(wantedMap) do
		local gf = ensureGlowFrame(btn)
		local entry = activeGlows[btn]
		if not entry or entry.style ~= spec.style then
			applyStyleVisibility(gf, spec.style)
		end
		local shown, bw, bh = syncGlowPosition(gf, btn, spec.thirdParty)
		applyGlowPips(gf, spec.colors, spec.pipCount, allowPips)
		if entry then
			entry.frame = gf
			entry.color = spec.color
			entry.act = spec.act
			entry.style = spec.style
			entry.urgent = spec.urgent
			entry.thirdParty = spec.thirdParty
			entry._shown = shown
			entry._w = bw
			entry._h = bh
			entry._rectTimer = 0
		else
			activeGlows[btn] = {
				frame = gf,
				color = spec.color,
				act = spec.act,
				style = spec.style,
				urgent = spec.urgent,
				thirdParty = spec.thirdParty,
				_shown = shown,
				_w = bw,
				_h = bh,
				_rectTimer = 0,
			}
		end
		activeCount = activeCount + 1
	end

	if activeCount > 0 then
		if not animRunning then
			animRunning = true
			animFrame:SetScript("OnUpdate", onAnimUpdate)
		end
		onAnimUpdate(animFrame, 0)
	elseif animRunning then
		animRunning = false
		animFrame:SetScript("OnUpdate", nil)
	end
end

function Glow.clearAll()
	for btn, entry in pairs(activeGlows) do
		entry.frame:Hide()
		activeGlows[btn] = nil
	end
	activeCount = 0
	if animRunning then
		animRunning = false
		animFrame:SetScript("OnUpdate", nil)
	end
end

-- The countdown on a button, in the look of the game's own cooldown: on the button of the Seal that is on (Core.lua), of a shout,
-- of a totem (KeepUp.lua), until it is time to press it again. The frames are ours and stand over the button, as the glow does.
local COUNT_LOOK = 0.15 -- (so often: is it still the same button, in the same place)
local countFrames, countFrame = {}, CreateFrame("Frame")
local counts = {} -- { key, rule = whose buttons, start, length }: a shaman has up to four at once

local function newCountFrame()
	local cd = CreateFrame("Cooldown", nil, ensureGlowRoot(), "CooldownFrameTemplate")
	cd:EnableMouse(false)
	cd:SetDrawBling(false)
	cd:SetDrawEdge(false)
	cd:SetSwipeColor(0, 0, 0, 0.64)
	return cd
end

local function seatCountFrame(cd, info)
	local r = readButtonRect(info.btn, false, info.thirdParty)
	if not r or (r.alpha and r.alpha < 0.05) then return false end
	-- (in the button's own scale, so that the number is as big as on the buttons beside it)
	local ok, scale = pcall(info.btn.GetEffectiveScale, info.btn)
	local base = UIParent:GetEffectiveScale()
	scale = ok and not isSecret(scale) and type(scale) == "number" and scale > 0 and type(base) == "number" and base > 0 and scale / base or 1
	if cd._px ~= r.px or cd._py ~= r.py or cd._bw ~= r.bw or cd._scale ~= scale or cd._level ~= r.level or cd._strata ~= r.strata then
		cd._px, cd._py, cd._bw, cd._scale, cd._level, cd._strata = r.px, r.py, r.bw, scale, r.level, r.strata
		cd:SetScale(scale)
		cd:ClearAllPoints()
		cd:SetPoint("CENTER", UIParent, "BOTTOMLEFT", r.px / scale, r.py / scale)
		cd:SetSize(math.max(1, r.bw / scale - 6), math.max(1, r.bh / scale - 6))
		pcall(cd.SetFrameStrata, cd, r.strata or "MEDIUM")
		pcall(cd.SetFrameLevel, cd, math.min(9000, (r.level or 4) + 1))
	end
	cd:SetAlpha(r.alpha or 1)
	return true
end

local function placeCountdown()
	local n = 0
	wipe(countingOn)
	for _, count in ipairs(counts) do
		local list = matchingButtons(count.rule, lastResolved and lastResolved[count.rule.id])
		for i = 1, #list do
			local cd = countFrames[n + 1] or newCountFrame()
			countFrames[n + 1] = cd
			countingOn[list[i].btn] = true
			if seatCountFrame(cd, list[i]) then
				n = n + 1
				cd._btn = list[i].btn
				if cd._start ~= count.start or cd._length ~= count.length then
					cd._start, cd._length = count.start, count.length
					-- (the game's own option decides about the number, as it does for every cooldown)
					cd:SetHideCountdownNumbers(not (GetCVarBool and GetCVarBool("countdownForCooldowns")))
					cd:SetCooldown(count.start, count.length)
				end
				cd:Show()
			end
		end
	end
	for i = n + 1, #countFrames do
		countFrames[i]._start, countFrames[i]._btn = nil, nil
		countFrames[i]:Hide()
	end
end

local sinceLook = 0
local function countTick(_, elapsed)
	sinceLook = sinceLook + elapsed
	if sinceLook < COUNT_LOOK then return end
	sinceLook = 0
	for i = #counts, 1, -1 do
		if GetTime() >= counts[i].start + counts[i].length then table.remove(counts, i) end
	end
	if #counts == 0 then countFrame:SetScript("OnUpdate", nil) end
	placeCountdown()
end

-- key: which countdown. rule: whose buttons. nil: it is over.
function Glow.countdown(key, rule, start, length)
	local at
	for i, count in ipairs(counts) do if count.key == key then at = i end end
	if rule then
		counts[at or #counts + 1] = { key = key, rule = rule, start = start, length = length }
	elseif at then
		table.remove(counts, at)
	else
		return
	end
	countFrame:SetScript("OnUpdate", #counts > 0 and countTick or nil)
	placeCountdown()
end

function Glow.countdowns()
	local out = {}
	for _, cd in ipairs(countFrames) do if cd._btn then out[#out + 1] = cd end end
	return out
end

function Glow.getActiveCount()
	return activeCount
end

function Glow.getScannedCount()
	return #scannedButtons
end

function Glow.getMatchingButtonRects(rule, resolvedGlowNames)
	local out = {}
	if not rule then return out end
	local seen = {}
	local list = matchingButtons(rule, resolvedGlowNames)
	-- Pass 1: visible on-screen buttons (covers all visible bars + Mouseover/Fade bars!)
	for i = 1, #list do
		local info = list[i]
		if not seen[info.btn] then
			local rect = readButtonRect(info.btn, false, info.thirdParty)
			if rect then
				seen[info.btn] = true
				out[#out + 1] = rect
			end
		end
	end
	-- A bar that is hidden in the fight itself has no place for a glow
	if InCombatLockdown and InCombatLockdown() then return out end
	-- Pass 2: also include out-of-combat hidden [combat] bars (deduplicated against Pass 1) so multi-spell rules
	-- with one spell on a visible bar and another on a [combat]-hidden bar light up BOTH!
	for i = 1, #list do
		local info = list[i]
		if not seen[info.btn] then
			local rect = readButtonRect(info.btn, true, info.thirdParty)
			if rect then
				seen[info.btn] = true
				out[#out + 1] = rect
			end
		end
	end
	return out
end

-- The same table until the next scan
function Glow.getScannedSpellIds()
	if scannedSpellIds then return scannedSpellIds end
	local ids, seen = {}, {}
	for i = 1, #scannedButtons do
		local sid = scannedButtons[i].spellId
		if type(sid) == "number" and sid > 0 and not seen[sid] then
			seen[sid] = true
			ids[#ids + 1] = sid
		end
	end
	scannedSpellIds = ids
	return ids
end
