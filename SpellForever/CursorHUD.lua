local ADDON, ns = ...
local P = ns.Parser

-- Mouse Cursor HUD: class-themed & user-selectable cursor rings with dynamic proc flare,
-- floating mini proc badge beside cursor, and optional circular GCD / Cast sweep ring.
-- Zero-taint, non-secure, click-through (EnableMouse(false)), 0 CPU when hidden.
local CursorHUD = {}
ns.CursorHUD = CursorHUD

local FONT = "Fonts\\ARIALN.TTF"
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local GCD_SPELL_ID = 61304

local holder, ringTex, glowTex, cdFrame
local procBadge, procIcon, procTimer, procKey, procBorder
local currentState = { visible = false }
local currentAct = nil
local rotAngle = 0
local animTime = 0
local lastStyleKey = nil

local function makeFont(name, size, r, g, b)
	local f = CreateFont(name)
	f:SetFont(FONT, size, "OUTLINE")
	f:SetTextColor(r, g, b)
	return f
end

local F_CUR_TIME = makeFont("SpellForeverCurTime", 12, 1, 0.96, 0.82)
local F_CUR_KEY  = makeFont("SpellForeverCurKey",  10, 0.86, 0.94, 1)

local function isSecret(v)
	return issecretvalue and issecretvalue(v) or false
end

local function updateCastOrGcd()
	if not (cdFrame and currentState.visible and currentState.showGcd) then
		if cdFrame then cdFrame:Hide() end
		return
	end

	-- 1. Check active spell cast or channel first
	local startMs, endMs
	if UnitCastingInfo then
		local ok, _, _, _, sMs, eMs = pcall(UnitCastingInfo, "player")
		if ok and type(sMs) == "number" and type(eMs) == "number" and not isSecret(sMs) and not isSecret(eMs) and eMs > sMs then
			startMs, endMs = sMs, eMs
		end
	end
	if not startMs and UnitChannelInfo then
		local ok, _, _, _, sMs, eMs = pcall(UnitChannelInfo, "player")
		if ok and type(sMs) == "number" and type(eMs) == "number" and not isSecret(sMs) and not isSecret(eMs) and eMs > sMs then
			startMs, endMs = sMs, eMs
		end
	end
	if startMs and endMs then
		local startSec = startMs / 1000
		local durSec = (endMs - startMs) / 1000
		if durSec > 0.05 and cdFrame.SetCooldown then
			cdFrame:Show()
			pcall(cdFrame.SetCooldown, cdFrame, startSec, durSec)
			return
		end
	end

	-- 2. Otherwise check Global Cooldown (GCD dummy spell 61304)
	local startSec, durSec
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, GCD_SPELL_ID)
		if ok and type(info) == "table" and not isSecret(info.startTime) and not isSecret(info.duration) then
			startSec, durSec = info.startTime, info.duration
		end
	elseif GetSpellCooldown then
		local ok, s, d = pcall(GetSpellCooldown, GCD_SPELL_ID)
		if ok and not isSecret(s) and not isSecret(d) then
			startSec, durSec = s, d
		end
	end
	if type(startSec) == "number" and type(durSec) == "number" and startSec > 0 and durSec > 0 and durSec <= 2.0 then
		if cdFrame.SetCooldown then
			cdFrame:Show()
			pcall(cdFrame.SetCooldown, cdFrame, startSec, durSec)
			return
		end
	end

	cdFrame:Hide()
end

local function onCursorUpdate(_, elapsed)
	if not currentState.visible then
		holder:SetScript("OnUpdate", nil)
		holder:Hide()
		return
	end
	local dt = elapsed or 0.016
	animTime = animTime + dt

	-- Follow hardware cursor cleanly in UIParent coordinate space
	if GetCursorPosition then
		local ok, cx, cy = pcall(GetCursorPosition)
		if ok and type(cx) == "number" and type(cy) == "number" then
			local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
			if scale <= 0 then scale = 1 end
			holder:ClearAllPoints()
			holder:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx / scale, cy / scale)
		end
	end

	-- Smooth rotation + proc flare pulse
	local st = currentState
	local c = st.color or { 0.45, 0.80, 1.0 }
	local speed = st.spinSpeed or 0
	if speed > 0 and ringTex.SetRotation then
		rotAngle = (rotAngle + dt * speed) % (math.pi * 2)
		ringTex:SetRotation(rotAngle)
		glowTex:SetRotation(-rotAngle * 0.5)
	end

	local pulse = 1.0
	if st.procActive then
		local freq = st.urgent and 9.0 or 4.5
		pulse = 0.78 + 0.22 * math.sin(animTime * freq)
		glowTex:SetVertexColor(c[1], c[2], c[3], math.min(1, st.alpha * 0.65 * pulse))
		glowTex:Show()
	else
		glowTex:Hide()
	end
	ringTex:SetVertexColor(c[1], c[2], c[3], math.min(1, st.alpha * pulse))

	-- Live countdown on mini cursor proc badge
	if procBadge:IsShown() and currentAct and currentAct._expires then
		local rem = math.max(0, currentAct._expires - GetTime())
		procTimer:SetText(P.formatTimer(rem))
		if rem > 0 and rem <= 2.5 then
			procTimer:SetTextColor(1, 0.28, 0.22)
		else
			procTimer:SetTextColor(1, 0.96, 0.82)
		end
	end
end

function CursorHUD.init()
	if holder then return end

	holder = CreateFrame("Frame", "SpellForeverCursorHUD", UIParent)
	holder:SetFrameStrata("TOOLTIP")
	holder:SetSize(48, 48)
	holder:EnableMouse(false)

	-- Soft bloom glow behind ring when a proc is active
	glowTex = holder:CreateTexture(nil, "BACKGROUND")
	glowTex:SetPoint("TOPLEFT", holder, "TOPLEFT", -8, 8)
	glowTex:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 8, -8)
	glowTex:SetTexture(ns.TEX.cursor_halo)
	glowTex:SetBlendMode("ADD")
	glowTex:Hide()

	-- Main selectable cursor ring texture
	ringTex = holder:CreateTexture(nil, "ARTWORK")
	ringTex:SetAllPoints(holder)
	ringTex:SetBlendMode("ADD")
	ringTex:SetTexture(ns.TEX.cursor_rune_ring)

	-- Optional inner circular GCD / Cast sweep
	local okCd, cd = pcall(CreateFrame, "Cooldown", nil, holder, "CooldownFrameTemplate")
	if not (okCd and cd) then
		cd = CreateFrame("Cooldown", nil, holder)
	end
	cd:EnableMouse(false)
	cd:SetAllPoints(holder)
	if cd.SetSwipeTexture then pcall(cd.SetSwipeTexture, cd, ns.TEX.cursor_sweep) end
	if cd.SetSwipeColor then pcall(cd.SetSwipeColor, cd, 1, 1, 1, 0.62) end
	if cd.SetDrawEdge then pcall(cd.SetDrawEdge, cd, false) end
	if cd.SetDrawBling then pcall(cd.SetDrawBling, cd, false) end
	if cd.SetHideCountdownNumbers then pcall(cd.SetHideCountdownNumbers, cd, true) end
	cd:Hide()
	cdFrame = cd

	-- Compact floating active proc badge beside cursor
	procBadge = CreateFrame("Frame", nil, holder)
	procBadge:EnableMouse(false)
	procBadge:SetSize(26, 26)
	procBadge:SetPoint("LEFT", holder, "RIGHT", 4, 0)

	procBorder = procBadge:CreateTexture(nil, "BACKGROUND")
	procBorder:SetAllPoints(procBadge)
	procBorder:SetTexture(WHITE8)
	procBorder:SetVertexColor(1, 0.78, 0.22, 0.95)

	procIcon = procBadge:CreateTexture(nil, "ARTWORK")
	procIcon:SetPoint("TOPLEFT", procBadge, "TOPLEFT", 2, -2)
	procIcon:SetPoint("BOTTOMRIGHT", procBadge, "BOTTOMRIGHT", -2, 2)
	procIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

	procTimer = procBadge:CreateFontString(nil, "OVERLAY")
	procTimer:SetFontObject(F_CUR_TIME)
	procTimer:SetPoint("LEFT", procBadge, "RIGHT", 4, 4)

	procKey = procBadge:CreateFontString(nil, "OVERLAY")
	procKey:SetFontObject(F_CUR_KEY)
	procKey:SetPoint("LEFT", procBadge, "RIGHT", 4, -7)

	procBadge:Hide()
	holder:Hide()
end

function CursorHUD.render(activations, settings, playerClass, inCombat, keybindFn, isPreview)
	if not holder then CursorHUD.init() end
	local topAct = (type(activations) == "table" and activations[1]) or nil
	currentAct = topAct

	local st = P.resolveCursorHUD(settings, playerClass, topAct, inCombat, isPreview)
	currentState = st

	if not st.visible then
		holder:SetScript("OnUpdate", nil)
		procBadge:Hide()
		cdFrame:Hide()
		holder:Hide()
		return
	end

	-- Explicit pixel size (never blurred SetScale!)
	holder:SetSize(st.sizePx, st.sizePx)

	if lastStyleKey ~= st.textureKey then
		lastStyleKey = st.textureKey
		ringTex:SetTexture(ns.TEX[st.textureKey] or ns.TEX.cursor_rune_ring)
		if ringTex.SetRotation then ringTex:SetRotation(0) end
		rotAngle = 0
	end

	local c = st.color or { 0.45, 0.80, 1.0 }
	ringTex:SetVertexColor(c[1], c[2], c[3], st.alpha)
	if cdFrame.SetSwipeColor then pcall(cdFrame.SetSwipeColor, cdFrame, c[1], c[2], c[3], 0.58) end

	if st.showProcBadge and topAct then
		procIcon:SetTexture(topAct.icon)
		procBorder:SetVertexColor(c[1], c[2], c[3], 0.95)
		procTimer:SetText(P.formatTimer(topAct.remaining))
		local kb = keybindFn and keybindFn(topAct) or ""
		procKey:SetText(kb ~= "" and ("[" .. kb .. "]") or "")
		procBadge:Show()
	else
		procBadge:Hide()
	end

	updateCastOrGcd()
	holder:Show()
	holder:SetScript("OnUpdate", onCursorUpdate)
	onCursorUpdate(holder, 0)
end

function CursorHUD.refreshCooldown()
	if holder and currentState.visible then
		updateCastOrGcd()
	end
end

function CursorHUD.isVisible()
	return holder and holder:IsShown() or false
end

function CursorHUD.currentStyle()
	return currentState.style
end
