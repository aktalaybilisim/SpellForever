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
local BUTTON_PREFIXES = {
	{ prefix = "ActionButton",               count = 12, bind = "ACTIONBUTTON" },
	{ prefix = "MultiBarBottomLeftButton",   count = 12, bind = "MULTIACTIONBAR1BUTTON" },
	{ prefix = "MultiBarBottomRightButton",  count = 12, bind = "MULTIACTIONBAR2BUTTON" },
	{ prefix = "MultiBarRightButton",        count = 12, bind = "MULTIACTIONBAR3BUTTON" },
	{ prefix = "MultiBarLeftButton",         count = 12, bind = "MULTIACTIONBAR4BUTTON" },
	{ prefix = "MultiBar5Button",            count = 12, bind = "MULTIACTIONBAR5BUTTON" },
	{ prefix = "MultiBar6Button",            count = 12, bind = "MULTIACTIONBAR6BUTTON" },
	{ prefix = "MultiBar7Button",            count = 12, bind = "MULTIACTIONBAR7BUTTON" },
	{ prefix = "BT4Button",                  count = 120 },
	{ prefix = "DominosActionButton",        count = 120 },
}

local glowRoot
local scannedButtons = {}   -- array of { btn, slot, spellId, spellName, keybind }
local glowFrames = {}       -- [btn] = our own UIParent-child overlay frame (never stored on btn!)
local activeGlows = {}      -- [btn] = { frame, color, style, urgent }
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

local function readActionSlot(btn)
	if not btn then return nil end
	-- Prefer _state_action first (LibActionButton / Bartender4 / ElvUI live paged slot)
	local slot = btn._state_action
	if isSecret(slot) or type(slot) ~= "number" then
		slot = btn.action
	end
	if (isSecret(slot) or type(slot) ~= "number") and btn.GetAttribute then
		local ok, v = pcall(btn.GetAttribute, btn, "action")
		if ok and not isSecret(v) and type(v) == "number" then slot = v end
	end
	if not isSecret(slot) and type(slot) == "number" and slot > 0 then return slot end
	return nil
end

local function readButtonKeybind(btn, bindPrefix, index)
	if btn and btn.HotKey and btn.HotKey.GetText then
		local ok, txt = pcall(btn.HotKey.GetText, btn.HotKey)
		if ok and not isSecret(txt) and type(txt) == "string" and txt ~= "" then
			local short = P.shortenKeybind(txt)
			if short ~= "" then return short end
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

local function inspectButton(btn, bindPrefix, index)
	local slot = readActionSlot(btn)
	if not slot or not GetActionInfo then return nil end
	local ok, actionType, id, subType = pcall(GetActionInfo, slot)
	if not ok or isSecret(actionType) or isSecret(id) or isSecret(subType) or not actionType then return nil end

	local spellId, spellName
	if actionType == "spell" then
		spellId = id
		spellName = safeSpellName(id)
	elseif actionType == "macro" then
		-- Since WoW 10.2 (incl. Forever 1.60.1 & Classic Era 1.15.9), spell macros return ("macro", spellID, "spell")!
		if subType == "spell" and type(id) == "number" and id > 0 then
			spellId = id
			spellName = safeSpellName(id)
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
					spellId = mNameOrId
					spellName = safeSpellName(mNameOrId)
				elseif type(mNameOrId) == "string" then
					spellName = mNameOrId
					spellId = (not isSecret(mId) and type(mId) == "number") and mId or nil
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
	}
end

function Glow.scanButtons()
	wipe(scannedButtons)
	local seen = {}

	local function addBtn(name, bindPrefix, idx)
		local btn = _G[name]
		if btn and not seen[btn] then
			seen[btn] = true
			local info = inspectButton(btn, bindPrefix, idx)
			if info then scannedButtons[#scannedButtons + 1] = info end
		end
	end

	for _, group in ipairs(BUTTON_PREFIXES) do
		for i = 1, group.count do
			addBtn(group.prefix .. i, group.bind, i)
		end
	end

	for bar = 1, 15 do
		local base = "ElvUI_Bar" .. bar .. "Button"
		if _G[base .. "1"] then
			for i = 1, 12 do addBtn(base .. i) end
		end
	end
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

local function readButtonRect(btn)
	if not (btn and btn.IsVisible) then return nil end
	local okV, vis = pcall(btn.IsVisible, btn)
	if not okV or isSecret(vis) or not vis then return nil end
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
	local strata = "MEDIUM"
	if btn.GetFrameStrata then
		local okSt, bStrata = pcall(btn.GetFrameStrata, btn)
		if okSt and (not isSecret(bStrata)) and type(bStrata) == "string" and bStrata ~= "" then
			strata = bStrata
		end
	end
	local level = 4
	if btn.GetFrameLevel then
		local okLv, bLvl = pcall(btn.GetFrameLevel, btn)
		if okLv and (not isSecret(bLvl)) and type(bLvl) == "number" then
			level = bLvl
		end
	end
	return {
		btn = btn,
		px = cx * ratio,
		py = cy * ratio,
		bw = bw,
		bh = bh,
		strata = strata,
		level = level,
	}
end

local function syncGlowPosition(gf, btn)
	local r = readButtonRect(btn)
	if not r then
		gf:Hide()
		return false, 36, 36
	end
	if gf._lastPx ~= r.px or gf._lastPy ~= r.py or gf._lastW ~= r.bw or gf._lastH ~= r.bh or gf._lastStrata ~= r.strata or gf._lastLevel ~= r.level then
		gf._lastPx, gf._lastPy, gf._lastW, gf._lastH = r.px, r.py, r.bw, r.bh
		gf._lastStrata, gf._lastLevel = r.strata, r.level
		gf:ClearAllPoints()
		gf:SetPoint("CENTER", UIParent, "BOTTOMLEFT", r.px, r.py)
		gf:SetSize(r.bw + 12, r.bh + 12)
		if gf.SetFrameStrata then pcall(gf.SetFrameStrata, gf, r.strata) end
		if gf.SetFrameLevel then pcall(gf.SetFrameLevel, gf, r.level + 8) end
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
	animTime = animTime + (elapsed or 0.016)
	for btn, entry in pairs(activeGlows) do
		local gf = entry.frame
		local shown, w, h = syncGlowPosition(gf, btn)
		if shown then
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
		activeGlows[btn] = {
			frame = gf,
			color = spec.color,
			style = spec.style,
			urgent = spec.urgent,
		}
		syncGlowPosition(gf, btn)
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
	for i = 1, #scannedButtons do
		local info = scannedButtons[i]
		if info.btn and (not seen[info.btn]) and P.matchesGlowSpell(rule, info.spellId, info.spellName, resolvedGlowNames) then
			seen[info.btn] = true
			local rect = readButtonRect(info.btn)
			if rect then out[#out + 1] = rect end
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
