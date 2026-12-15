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
-- Fast named prefixes: third-party groups are gated by `_G[prefix.."1"]` (1 lookup = 0 overhead if addon not installed!)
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
	{ prefix = "BT4Button",                  count = 180, optional = true, thirdParty = true },
	{ prefix = "DominosActionButton",        count = 168, optional = true, thirdParty = true },
	{ prefix = "GwActionButton",             count = 60,  optional = true, thirdParty = true },
	{ prefix = "AzeriteActionButton",        count = 60,  optional = true, thirdParty = true },
}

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
}

local glowRoot
local scannedButtons = {}    -- array of { btn, slot, spellId, spellName, keybind, thirdParty, source }
local enumeratedButtons = {} -- cached buttons discovered once out-of-combat via EnumerateFrames()
local enumeratedOnce = false
local hasThirdPartyBars = false
local hookedLAB = {}         -- [lib] = true for debounced LibActionButton callbacks
local labCallbackOwner = {}
local pendingLabRescan = false
local pendingCombatScan = false
local rescanCallback = nil
local discoveryStats = { total = 0, blizz = 0, lab = 0, named3p = 0, enum = 0, libs = "" }
local glowFrames = {}        -- [btn] = our own UIParent-child overlay frame (never stored on btn!)
local activeGlows = {}       -- [btn] = { frame, color, style, urgent, thirdParty }
local animFrame = CreateFrame("Frame")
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

local function safeSpellIdByName(name)
	if isSecret(name) or type(name) ~= "string" or name == "" then return nil end
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, name)
		if ok and (not isSecret(info)) and type(info) == "table" and (not isSecret(info.spellID)) and type(info.spellID) == "number" and info.spellID > 0 then
			return info.spellID
		end
	end
	if GetSpellInfo then
		local ok, _, _, _, _, _, _, sid = pcall(GetSpellInfo, name)
		if ok and (not isSecret(sid)) and type(sid) == "number" and sid > 0 then return sid end
	end
	return nil
end

local function parseMacroTextSpell(body)
	if isSecret(body) or type(body) ~= "string" or body == "" then return nil end
	for line in body:gmatch("[^\r\n]+") do
		local low = line:lower()
		local raw = line:match("^%s*#[Ss][Hh][Oo][Ww][Tt][Oo][Oo][Ll][Tt][Ii][Pp]%s+(.+)$")
			or line:match("^%s*/[Cc][Aa][Ss][Tt]%s+(.+)$")
			or line:match("^%s*/[Uu][Ss][Ee]%s+(.+)$")
		if raw and low then
			-- Strip macro conditionals ([mod:shift, @mouseover] etc.) and take the first spell clause
			local cleaned = raw:gsub("%b[]", ""):match("^%s*([^;]+)")
			if cleaned then
				cleaned = cleaned:gsub("^!", ""):match("^%s*(.-)%s*$")
				if cleaned and cleaned ~= "" then
					return cleaned
				end
			end
		end
	end
	return nil
end

local function readActionSlot(btn)
	if not btn then return nil end
	-- Prefer _state_action first (LibActionButton / Bartender4 / ElvUI live paged slot)
	local slot = btn._state_action
	if isSecret(slot) or type(slot) ~= "number" then
		slot = btn.action
	end
	if (isSecret(slot) or type(slot) ~= "number") and btn.CalculateAction then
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

local function resolveFromActionSlot(slot)
	if not slot or not GetActionInfo then return nil, nil end
	local ok, actionType, id, subType = pcall(GetActionInfo, slot)
	if not ok or isSecret(actionType) or isSecret(id) or isSecret(subType) or not actionType then return nil, nil end

	if actionType == "spell" then
		return id, safeSpellName(id)
	elseif actionType == "macro" then
		-- Since WoW 10.2 (incl. Forever 1.60.1 & Classic Era 1.15.9), spell macros return ("macro", spellID, "spell")!
		if subType == "spell" and type(id) == "number" and id > 0 then
			return id, safeSpellName(id)
		elseif GetMacroSpell then
			local macroIdx = id
			if GetActionText and GetMacroIndexByName then
				local tok, mText = pcall(GetActionText, slot)
				if tok and not isSecret(mText) and type(mText) == "string" and mText ~= "" then
					local iok, idx = pcall(GetMacroIndexByName, mText)
					if iok and not isSecret(idx) and type(idx) == "number" and idx > 0 then macroIdx = idx end
				end
			end
			local mok, mNameOrId, _, mId = pcall(GetMacroSpell, macroIdx)
			if mok and not isSecret(mNameOrId) and mNameOrId then
				if type(mNameOrId) == "number" then
					return mNameOrId, safeSpellName(mNameOrId)
				elseif type(mNameOrId) == "string" then
					local sid = (not isSecret(mId) and type(mId) == "number") and mId or safeSpellIdByName(mNameOrId)
					return sid, mNameOrId
				end
			end
		end
	end
	return nil, nil
end

local function resolveFromMacroIndex(macroIdx)
	if isSecret(macroIdx) or not macroIdx or not GetMacroSpell then return nil, nil end
	local mok, mNameOrId, _, mId = pcall(GetMacroSpell, macroIdx)
	if mok and not isSecret(mNameOrId) and mNameOrId then
		if type(mNameOrId) == "number" then
			return mNameOrId, safeSpellName(mNameOrId)
		elseif type(mNameOrId) == "string" then
			local sid = (not isSecret(mId) and type(mId) == "number") and mId or safeSpellIdByName(mNameOrId)
			return sid, mNameOrId
		end
	end
	return nil, nil
end

-- Universal 4-way spell extractor: works for Blizzard bars, LibActionButton (ElvUI/Bartender4/Azerite/GW2),
-- Dominos, Tukui, NDui, DragonflightUI, Neuron, ConsolePort, and custom SecureActionButtons!
local function inspectButton(btn, bindPrefix, index, thirdParty, source)
	if not btn then return nil end
	local spellId, spellName, slot

	-- 1. Direct LibActionButton / custom button GetSpellId()
	if btn.GetSpellId then
		local ok, sid = pcall(btn.GetSpellId, btn)
		if ok and (not isSecret(sid)) and type(sid) == "number" and sid > 0 then
			spellId = sid
			spellName = safeSpellName(sid)
		end
	end

	-- 2. LibActionButton GetAction() -> ("action", slot) | ("spell", sid) | ("macro", idx)
	if (not spellId and not spellName) and btn.GetAction then
		local ok, aType, aVal = pcall(btn.GetAction, btn)
		if ok and (not isSecret(aType)) and (not isSecret(aVal)) then
			if aType == "action" and type(aVal) == "number" and aVal > 0 then
				slot = aVal
				spellId, spellName = resolveFromActionSlot(slot)
			elseif aType == "spell" and type(aVal) == "number" and aVal > 0 then
				spellId = aVal
				spellName = safeSpellName(aVal)
			elseif aType == "macro" then
				spellId, spellName = resolveFromMacroIndex(aVal)
			end
		end
	end

	-- 3. Classic/Retail action slot (_state_action / .action / CalculateAction / GetAttribute("action"))
	if not spellId and not spellName then
		slot = readActionSlot(btn)
		if slot then
			spellId, spellName = resolveFromActionSlot(slot)
		end
	end

	-- 4. Direct SecureActionButton attributes (Neuron, ConsolePort, custom spell/macro buttons without a 1..120 slot)
	if (not spellId and not spellName) and btn.GetAttribute then
		local okT, bType = pcall(btn.GetAttribute, btn, "type")
		if (not okT) or isSecret(bType) or not bType then
			okT, bType = pcall(btn.GetAttribute, btn, "type1")
		end
		if okT and (not isSecret(bType)) and type(bType) == "string" then
			if bType == "spell" then
				local okS, sp = pcall(btn.GetAttribute, btn, "spell")
				if (not okS) or isSecret(sp) or not sp then okS, sp = pcall(btn.GetAttribute, btn, "spell1") end
				if okS and (not isSecret(sp)) then
					if type(sp) == "number" and sp > 0 then
						spellId = sp
						spellName = safeSpellName(sp)
					elseif type(sp) == "string" and sp ~= "" then
						spellName = sp
						spellId = safeSpellIdByName(sp)
					end
				end
			elseif bType == "macro" then
				local okM, m = pcall(btn.GetAttribute, btn, "macro")
				if (not okM) or isSecret(m) or not m then okM, m = pcall(btn.GetAttribute, btn, "macro1") end
				if okM and (not isSecret(m)) and m then
					spellId, spellName = resolveFromMacroIndex(m)
				end
			elseif bType == "macrotext" then
				local okM, body = pcall(btn.GetAttribute, btn, "macrotext")
				if (not okM) or isSecret(body) or not body then okM, body = pcall(btn.GetAttribute, btn, "macrotext1") end
				if okM and (not isSecret(body)) and type(body) == "string" then
					local parsed = parseMacroTextSpell(body)
					if parsed then
						spellName = parsed
						spellId = safeSpellIdByName(parsed)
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
		keybind = readButtonKeybind(btn, bindPrefix, index),
		thirdParty = thirdParty and true or false,
		source = source or "blizz",
	}
end

local function triggerDebouncedLabRescan()
	if InCombatLockdown and InCombatLockdown() then
		pendingCombatScan = true
		return
	end
	if pendingLabRescan then return end
	if C_Timer and C_Timer.After then
		pendingLabRescan = true
		C_Timer.After(0.20, function()
			pendingLabRescan = false
			if InCombatLockdown and InCombatLockdown() then
				pendingCombatScan = true
				return
			end
			if rescanCallback then
				pcall(rescanCallback)
			else
				pcall(Glow.scanButtons)
			end
		end)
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
		local okF, forbidden = false, false
		if f.IsForbidden then okF, forbidden = pcall(f.IsForbidden, f) end
		if not (okF and forbidden) then
			local okT, ot = false, nil
			if f.GetObjectType then okT, ot = pcall(f.GetObjectType, f) end
			if okT and (ot == "CheckButton" or ot == "Button") then
				local okN, fname = false, nil
				if f.GetName then okN, fname = pcall(f.GetName, f) end
				local nameStr = (okN and (not isSecret(fname)) and type(fname) == "string") and fname or ""
				if (not isBlacklistedName(nameStr)) and (not isInsideBlacklistedPanel(f)) then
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
						local hasUiParts = type(f.icon) == "table" or type(f.Icon) == "table"
							or type(f.HotKey) == "table" or type(f.hotkey) == "table"
							or type(f.GetAttribute) == "function"
						if (not isSecret(slot)) and type(slot) == "number" and slot >= 1 and slot <= 240 and hasUiParts then
							isCandidate = true
						elseif f.GetAttribute then
							local okA, bType = pcall(f.GetAttribute, f, "type")
							if (not okA) or isSecret(bType) or not bType then
								okA, bType = pcall(f.GetAttribute, f, "type1")
							end
							if okA and (not isSecret(bType)) and (bType == "action" or bType == "spell" or bType == "macro" or bType == "macrotext") then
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
					if isCandidate then
						enumeratedButtons[#enumeratedButtons + 1] = f
					end
				end
			end
		end
		f = enumFn(f)
	end
end

function Glow.setRescanCallback(fn)
	rescanCallback = (type(fn) == "function") and fn or nil
end

function Glow.scanButtons(forceEnum)
	wipe(scannedButtons)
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
				pcall(lib.RegisterCallback, lib, labCallbackOwner, "OnButtonCreated", triggerDebouncedLabRescan)
				pcall(lib.RegisterCallback, lib, labCallbackOwner, "OnButtonUpdate", triggerDebouncedLabRescan)
			end
			local okB, btns = pcall(lib.GetAllButtons, lib)
			if okB and type(btns) == "table" then
				for btn in pairs(btns) do
					addBtnObj(btn, nil, nil, true, "lab")
				end
			end
		end
	end

	-- 2. Named Blizzard + fast-gated third-party prefixes (zero wasted loops if addon isn't installed!)
	for _, group in ipairs(BUTTON_PREFIXES) do
		if (not group.optional) or _G[group.prefix .. "1"] then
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
	--    - "auto": runs AT MOST ONCE per session (2.2s after login) and ONLY when no LibActionButton or named 3p bars exist!
	--    - nil / false: zero EnumerateFrames() overhead (just re-inspects cached buttons if any)
	if forceEnum == true or forceEnum == "force"
		or (forceEnum == "auto" and not enumeratedOnce and labCnt == 0 and named3pCnt == 0) then
		refreshEnumeratedCache()
	end
	for i = 1, #enumeratedButtons do
		local btn = enumeratedButtons[i]
		if btn and not seen[btn] then
			addBtnObj(btn, nil, nil, true, "enum")
		end
	end

	hasThirdPartyBars = (labCnt + named3pCnt + enumCnt) > 0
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

function Glow.getKeybindForRule(rule, resolvedGlowNames)
	if not rule then return "" end
	local fallback = ""
	for i = 1, #scannedButtons do
		local info = scannedButtons[i]
		if info.keybind ~= "" and P.matchesGlowSpell(rule, info.spellId, info.spellName, resolvedGlowNames) then
			local okV, vis = pcall(function() return info.btn and info.btn.IsVisible and info.btn:IsVisible() end)
			if okV and not isSecret(vis) and vis then return info.keybind end
			if fallback == "" then fallback = info.keybind end
		end
	end
	return fallback
end

local function ensureGlowFrame(btn)
	local gf = glowFrames[btn]
	if gf then return gf end

	-- Parented strictly to our own non-secure glowRoot (UIParent), NEVER to Blizzard's protected button!
	gf = CreateFrame("Frame", nil, ensureGlowRoot())
	gf:EnableMouse(false)
	gf:SetSize(48, 48)

	-- Radiant ADD glow border matching native AuraEngine glows (crisp on 1 proc, thicker & brighter when 2 stack!)
	local ants = gf:CreateTexture(nil, "OVERLAY")
	ants:SetAllPoints(gf)
	ants:SetTexture(ns.TEX.glow_ants)
	ants:SetBlendMode("ADD")
	gf.ants = ants

	-- Soft inner halo bloom (gives the lush glowing aura around the button rim!)
	local bloom = gf:CreateTexture(nil, "ARTWORK")
	bloom:SetPoint("TOPLEFT", gf, "TOPLEFT", 4, -4)
	bloom:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -4, 4)
	bloom:SetTexture(ns.TEX.glow_ants)
	bloom:SetBlendMode("ADD")
	gf.bloom = bloom

	-- 4 crisp pixel edges anchored strictly to gf (inset 5px so edges align flush on the button rim)
	gf.edges = {}
	local tTop = gf:CreateTexture(nil, "OVERLAY")
	tTop:SetTexture(WHITE8)
	tTop:SetPoint("TOPLEFT", gf, "TOPLEFT", 5, -5)
	tTop:SetPoint("TOPRIGHT", gf, "TOPRIGHT", -5, -5)
	tTop:SetHeight(2)
	gf.edges[1] = tTop

	local tBot = gf:CreateTexture(nil, "OVERLAY")
	tBot:SetTexture(WHITE8)
	tBot:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 5, 5)
	tBot:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -5, 5)
	tBot:SetHeight(2)
	gf.edges[2] = tBot

	local tLeft = gf:CreateTexture(nil, "OVERLAY")
	tLeft:SetTexture(WHITE8)
	tLeft:SetPoint("TOPLEFT", gf, "TOPLEFT", 5, -5)
	tLeft:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 5, 5)
	tLeft:SetWidth(2)
	gf.edges[3] = tLeft

	local tRight = gf:CreateTexture(nil, "OVERLAY")
	tRight:SetTexture(WHITE8)
	tRight:SetPoint("TOPRIGHT", gf, "TOPRIGHT", -5, -5)
	tRight:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -5, 5)
	tRight:SetWidth(2)
	gf.edges[4] = tRight

	gf.sparks = {}
	for i = 1, 4 do
		local sp = gf:CreateTexture(nil, "OVERLAY")
		sp:SetTexture(ns.TEX.glow_spark)
		sp:SetBlendMode("ADD")
		sp:SetSize(14, 14)
		gf.sparks[i] = sp
	end

	gf:Hide()
	glowFrames[btn] = gf
	return gf
end

local function applyStyleVisibility(gf, style)
	local showAnts = (style == "ants" or style == "pulse")
	local showEdges = (style == "pixel" or style == "sparkle")
	local showSparks = (style == "sparkle" or style == "ants")

	if showAnts then gf.ants:Show(); gf.bloom:Show() else gf.ants:Hide(); gf.bloom:Hide() end
	for i = 1, 4 do
		if showEdges then gf.edges[i]:Show() else gf.edges[i]:Hide() end
	end
	for i = 1, 4 do
		if showSparks then gf.sparks[i]:Show() else gf.sparks[i]:Hide() end
	end
end

local function isHiddenByUiHider(btn)
	local p = btn
	for _ = 1, 4 do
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

local function hasCombatVisibilityDriver(btn)
	local p = btn
	for _ = 1, 3 do
		if not p then break end
		if p.GetAttribute then
			local ok, v = pcall(p.GetAttribute, p, "state-visibility")
			if ok and (not isSecret(v)) and type(v) == "string" and v:lower():find("combat", 1, true) then
				return true
			end
		end
		if not p.GetParent then break end
		local okP, par = pcall(p.GetParent, p)
		if not okP or isSecret(par) or not par or par == UIParent then break end
		p = par
	end
	return false
end

local function maxButtonFrameLevel(btn)
	local best = 4
	local function check(obj)
		if (not isSecret(obj)) and type(obj) == "table" and obj.GetFrameLevel then
			local ok, lv = pcall(obj.GetFrameLevel, obj)
			if ok and (not isSecret(lv)) and type(lv) == "number" and lv > best then
				best = lv
			end
		end
	end
	check(btn)
	check(btn.cooldown)
	check(btn.Cooldown)
	check(btn.Overlay)
	check(btn.Border)
	check(btn.__MSQ_Normal)
	check(btn.backdrop)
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
	if not vis then
		if not allowCombatHidden then return nil end
		-- Only allow out-of-combat hidden bars when it's a third-party bar or uses a [combat] visibility driver!
		if (not isThirdParty) and (not hasCombatVisibilityDriver(btn)) then return nil end
	elseif hasThirdPartyBars and (not isThirdParty) and btn.GetEffectiveAlpha then
		-- Skip Blizzard default buttons hidden via SetAlpha(0) by a third-party bar replacement!
		local okA, ea = pcall(btn.GetEffectiveAlpha, btn)
		if okA and (not isSecret(ea)) and type(ea) == "number" and ea < 0.05 then
			return nil
		end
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
		strata = strata,
		level = maxButtonFrameLevel(btn),
	}
end

local function syncGlowPosition(gf, btn, isThirdParty)
	local r = readButtonRect(btn, false, isThirdParty)
	if not r then
		gf:Hide()
		return false, 36, 36
	end
	local targetLevel = math.min(200, (r.level or 4) + 12)
	if gf._lastPx ~= r.px or gf._lastPy ~= r.py or gf._lastW ~= r.bw or gf._lastH ~= r.bh or gf._lastStrata ~= r.strata or gf._lastLevel ~= targetLevel then
		gf._lastPx, gf._lastPy, gf._lastW, gf._lastH = r.px, r.py, r.bw, r.bh
		gf._lastStrata, gf._lastLevel = r.strata, targetLevel
		gf:ClearAllPoints()
		gf:SetPoint("CENTER", UIParent, "BOTTOMLEFT", r.px, r.py)
		gf:SetSize(r.bw + 12, r.bh + 12)
		if gf.SetFrameStrata then pcall(gf.SetFrameStrata, gf, r.strata) end
		if gf.SetFrameLevel then pcall(gf.SetFrameLevel, gf, targetLevel) end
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
		animFrame:SetScript("OnUpdate", nil)
		return
	end
	local dt = elapsed or 0.016
	animTime = animTime + dt
	for btn, entry in pairs(activeGlows) do
		local gf = entry.frame
		-- Re-verify button screen rect at ~8 Hz instead of every single render frame (95%+ less CPU & GC!)
		entry._rectTimer = (entry._rectTimer or 0) + dt
		if entry._shown == nil or entry._rectTimer >= 0.12 then
			entry._rectTimer = 0
			entry._shown, entry._w, entry._h = syncGlowPosition(gf, btn, entry.thirdParty)
		end
		if entry._shown then
			local w, h = entry._w or 36, entry._h or 36
			local c = entry.color
			local r, g, b = c[1] or 1, c[2] or 0.8, c[3] or 0.2
			local speed = entry.urgent and 4.2 or 2.0
			local pulse = 0.76 + 0.24 * math.sin(animTime * speed)
			local style = entry.style

			if style == "ants" then
				gf.ants:SetVertexColor(r, g, b, 0.76 + 0.22 * pulse)
				gf.bloom:SetVertexColor(r, g, b, 0.24 + 0.18 * pulse)
				for i = 1, 4 do
					local px, py = perimeterPoint(animTime * (entry.urgent and 0.34 or 0.20) + (i - 1) * 0.25, w + 2, h + 2)
					gf.sparks[i]:ClearAllPoints()
					gf.sparks[i]:SetPoint("CENTER", gf, "CENTER", px, py)
					gf.sparks[i]:SetSize(12, 12)
					gf.sparks[i]:SetVertexColor(1, 0.96, 0.85, 0.50 + 0.36 * pulse)
				end
			elseif style == "pulse" then
				gf.ants:SetVertexColor(r, g, b, 0.56 + 0.40 * pulse)
				gf.bloom:SetVertexColor(r, g, b, 0.22 + 0.28 * pulse)
			elseif style == "pixel" then
				for i = 1, 4 do
					local phase = 0.62 + 0.36 * math.sin(animTime * speed + i * 1.57)
					gf.edges[i]:SetVertexColor(r, g, b, phase)
				end
			elseif style == "sparkle" then
				for i = 1, 4 do
					gf.edges[i]:SetVertexColor(r, g, b, 0.38 + 0.18 * pulse)
				end
				for i = 1, 4 do
					local px, py = perimeterPoint(animTime * (entry.urgent and 0.42 or 0.26) + (i - 1) * 0.25, w + 4, h + 4)
					gf.sparks[i]:ClearAllPoints()
					gf.sparks[i]:SetPoint("CENTER", gf, "CENTER", px, py)
					local sz = 13 + 2.5 * math.sin(animTime * 2.8 + i)
					gf.sparks[i]:SetSize(sz, sz)
					gf.sparks[i]:SetVertexColor(r * 0.5 + 0.5, g * 0.5 + 0.5, b * 0.5 + 0.5, 0.88)
				end
			end
		end
	end
end

function Glow.apply(activations, settings, resolvedGlowByRule)
	settings = settings or {}
	local wanted = {}
	local style = settings.glowStyle or "ants"

	if settings.glowEnabled ~= false and type(activations) == "table" and #activations > 0 then
		for i = 1, #activations do
			local act = activations[i]
			if act.showGlow then
				local resolved = resolvedGlowByRule and resolvedGlowByRule[act.id]
				for j = 1, #scannedButtons do
					local info = scannedButtons[j]
					if not wanted[info.btn] and P.matchesGlowSpell(act.rule, info.spellId, info.spellName, resolved) then
						wanted[info.btn] = {
							color = act.color,
							style = style,
							urgent = act.urgent,
							thirdParty = info.thirdParty,
						}
					end
				end
			end
		end
	end

	for btn, entry in pairs(activeGlows) do
		if not wanted[btn] then
			entry.frame:Hide()
			activeGlows[btn] = nil
		end
	end

	activeCount = 0
	for btn, spec in pairs(wanted) do
		local gf = ensureGlowFrame(btn)
		local prev = activeGlows[btn]
		if not prev or prev.style ~= spec.style then
			applyStyleVisibility(gf, spec.style)
		end
		local shown, bw, bh = syncGlowPosition(gf, btn, spec.thirdParty)
		activeGlows[btn] = {
			frame = gf,
			color = spec.color,
			style = spec.style,
			urgent = spec.urgent,
			thirdParty = spec.thirdParty,
			_shown = shown,
			_w = bw,
			_h = bh,
			_rectTimer = 0,
		}
		activeCount = activeCount + 1
	end

	if activeCount > 0 then
		animFrame:SetScript("OnUpdate", onAnimUpdate)
		onAnimUpdate(animFrame, 0)
	else
		animFrame:SetScript("OnUpdate", nil)
	end
end

function Glow.clearAll()
	for btn, entry in pairs(activeGlows) do
		entry.frame:Hide()
		activeGlows[btn] = nil
	end
	activeCount = 0
	animFrame:SetScript("OnUpdate", nil)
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
	-- Pass 1: visible on-screen buttons (covers all visible bars + Mouseover/Fade bars!)
	for i = 1, #scannedButtons do
		local info = scannedButtons[i]
		if info.btn and (not seen[info.btn]) and P.matchesGlowSpell(rule, info.spellId, info.spellName, resolvedGlowNames) then
			seen[info.btn] = true
			local rect = readButtonRect(info.btn, false, info.thirdParty)
			if rect then out[#out + 1] = rect end
		end
	end
	-- Pass 2: if no visible button matched, check out-of-combat hidden [combat] bars so they glow the instant combat starts!
	if #out == 0 then
		for i = 1, #scannedButtons do
			local info = scannedButtons[i]
			if info.btn and P.matchesGlowSpell(rule, info.spellId, info.spellName, resolvedGlowNames) then
				local rect = readButtonRect(info.btn, true, info.thirdParty)
				if rect then out[#out + 1] = rect end
			end
		end
	end
	return out
end

function Glow.getScannedSpellIds()
	local ids, seen = {}, {}
	for i = 1, #scannedButtons do
		local sid = scannedButtons[i].spellId
		if type(sid) == "number" and sid > 0 and not seen[sid] then
			seen[sid] = true
			ids[#ids + 1] = sid
		end
	end
	return ids
end
