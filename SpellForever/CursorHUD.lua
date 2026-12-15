local ADDON, ns = ...
local P = ns.Parser

-- Mouse Cursor HUD & Comet Sparkle Studio:
-- 14 selectable cursor rings/cores + twinkling Sparkle Comet Head + 12 zero-GC shooting-star
-- particle trails (including Rainbow Prism) + dynamic proc flare + optional GCD/Cast sweep.
-- Zero-taint, non-secure, click-through (EnableMouse(false)), 0 CPU when hidden.
local CursorHUD = {}
ns.CursorHUD = CursorHUD

local GCD_SPELL_ID = 61304
local MAX_PARTICLES = 32

local holder, ringTex, glowTex, sparkleHead, cdFrame
local trailRoot
local trailPool = {}
local nextPoolIdx = 1
local currentState = { visible = false }
local rotAngle = 0
local animTime = 0
local lastStyleKey = nil
local lastTrailTexKey = nil
local prevX, prevY = nil, nil
local emitCarry = 0
local rainbowHue = 0
local isCastingNow = false
local castEndTime = nil
local cdActive = false
local cdEndTime = nil
local idleTime = 0
local curFade = 1.0
local wasSuppressed = false
local lastMoveX, lastMoveY = nil, nil
local lmbHoldTime = 0
local lmbOrbiting = false

local BLIZZ_SUPPRESS_FRAMES = {
	"WorldMapFrame",
	"EditModeManagerFrame",
	"TaxiFrame",
	"FlightMapFrame",
	"CinematicFrame",
	"MovieFrame",
}

local function isSecret(v)
	if ns.isSecret then return ns.isSecret(v) end
	if issecretvalue and issecretvalue(v) then return true end
	if issecrettable and issecrettable(v) then return true end
	if canaccessvalue and not canaccessvalue(v) then return true end
	return false
end

local function hsvToRgb(h)
	h = (h % 1) * 6
	local i = math.floor(h)
	local f = h - i
	if i == 0 then return 1, 0.25 + 0.75 * f, 0.25
	elseif i == 1 then return 1 - 0.75 * f, 1, 0.25
	elseif i == 2 then return 0.25, 1, 0.25 + 0.75 * f
	elseif i == 3 then return 0.25, 1 - 0.75 * f, 1
	elseif i == 4 then return 0.25 + 0.75 * f, 0.25, 1
	else return 1, 0.25, 1 - 0.75 * f end
end

local function clearTrail()
	for i = 1, #trailPool do
		local p = trailPool[i]
		p.active = false
		p.tex:Hide()
	end
	prevX, prevY = nil, nil
	emitCarry = 0
end

local function spawnParticle(px, py, vx, vy, st)
	if not (trailRoot and st.trailTex) then return end
	local p = trailPool[nextPoolIdx]
	nextPoolIdx = (nextPoolIdx % MAX_PARTICLES) + 1
	if not p then return end

	local spread = st.trailSpread or 6
	local jx = (math.random() * 2 - 1) * spread
	local jy = (math.random() * 2 - 1) * spread

	p.active = true
	p.x = px + jx * 0.45
	p.y = py + jy * 0.45
	-- Gentle silky drift along tail + soft sparkle float
	p.vx = -vx * 0.08 + jx * 1.0
	p.vy = -vy * 0.08 + jy * 1.0 + (st.trailDriftY or 0) * 0.60
	p.age = 0
	p.life = (st.trailLife or 0.68) * (0.86 + math.random() * 0.28)
	p.size0 = math.max(12, math.floor((st.sizePx or 48) * 0.42 * (st.trailScale or 1.0) * (0.82 + math.random() * 0.36)))
	p.rot = math.random() * math.pi * 2
	p.spin = (math.random() < 0.5 and 1 or -1) * (st.trailSpin or 2.4) * 0.42

	if st.trailColor == "rainbow" then
		rainbowHue = (rainbowHue + 0.032) % 1.0
		p.r, p.g, p.b = hsvToRgb(rainbowHue)
	elseif st.procReact and st.color then
		p.r, p.g, p.b = st.color[1], st.color[2], st.color[3]
	elseif type(st.trailColor) == "table" then
		p.r, p.g, p.b = st.trailColor[1], st.trailColor[2], st.trailColor[3]
	else
		local c = st.color or { 0.55, 0.90, 1.0 }
		p.r, p.g, p.b = c[1], c[2], c[3]
	end

	local texPath = ns.TEX[st.trailTex] or ns.TEX.particle_star
	if p.texKey ~= st.trailTex then
		p.texKey = st.trailTex
		p.tex:SetTexture(texPath)
	end
	p.tex:SetSize(p.size0, p.size0)
	p.tex:ClearAllPoints()
	p.tex:SetPoint("CENTER", trailRoot, "BOTTOMLEFT", p.x, p.y)
	p.tex:SetVertexColor(p.r, p.g, p.b, math.min(1, (st.alpha or 0.85) * 0.35))
	if p.tex.SetRotation then p.tex:SetRotation(p.rot) end
	p.tex:Show()
end

local function updateTrail(dt, cx, cy, st, emitAllowed, alphaMult)
	-- 1. Emit comet particles smoothly along cursor movement vector (paused during mouselook/drag/idle-zero!)
	if st.trailTex and emitAllowed and (alphaMult or 1) > 0.05 then
		if prevX and prevY then
			local dx, dy = cx - prevX, cy - prevY
			local dist = math.sqrt(dx * dx + dy * dy)
			if dist > 0.5 and dist < 600 then
				local step = st.trailStep or 6.0
				emitCarry = emitCarry + dist
				local spawns = 0
				local vx = dx / math.max(dt, 0.012)
				local vy = dy / math.max(dt, 0.012)
				-- Clamp velocity contribution so flicking across monitor keeps tight comet tail
				local speed = math.sqrt(vx * vx + vy * vy)
				if speed > 180 then
					local k = 180 / speed
					vx, vy = vx * k, vy * k
				end
				while emitCarry >= step and spawns < 4 do
					emitCarry = emitCarry - step
					spawns = spawns + 1
					local frac = 1.0 - (emitCarry / math.max(dist, 1))
					if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
					spawnParticle(prevX + dx * frac, prevY + dy * frac, vx, vy, st)
				end
				if emitCarry > step * 3 then emitCarry = 0 end
			elseif dist >= 600 then
				emitCarry = 0
			end
		end
		prevX, prevY = cx, cy
	elseif not st.trailTex and prevX then
		clearTrail()
	else
		prevX, prevY = nil, nil
		emitCarry = 0
	end

	-- 2. Advance, twinkle, shrink, and fade active comet particles smoothly (even while emission is paused!)
	local baseAlpha = (st.alpha or 0.85) * (alphaMult or 1.0)
	for i = 1, #trailPool do
		local p = trailPool[i]
		if p.active then
			p.age = p.age + dt
			if p.age >= p.life then
				p.active = false
				p.tex:Hide()
			else
				local u = p.age / p.life
				local rem = 1.0 - u
				p.x = p.x + p.vx * dt
				p.y = p.y + p.vy * dt
				p.vx = p.vx * (1.0 - math.min(0.85, dt * 2.2))
				p.vy = p.vy * (1.0 - math.min(0.85, dt * 2.2))
				p.rot = p.rot + p.spin * dt

				local sz = math.max(4, p.size0 * (0.28 + 0.72 * rem))
				local twinkle = 0.88 + 0.12 * math.sin(animTime * 4.2 + i * 1.9)
				local fadeIn = math.min(1.0, u * 4.5)
				local fadeOut = rem * rem * (0.45 + 0.55 * rem)
				local a = math.min(1, baseAlpha * fadeIn * fadeOut * 1.05 * twinkle)
				p.tex:SetSize(sz, sz)
				p.tex:ClearAllPoints()
				p.tex:SetPoint("CENTER", trailRoot, "BOTTOMLEFT", p.x, p.y)
				p.tex:SetVertexColor(p.r, p.g, p.b, a)
				if p.tex.SetRotation then p.tex:SetRotation(p.rot) end
			end
		end
	end
end

local function hideCooldown()
	cdActive = false
	cdEndTime = nil
	if not cdFrame then return end
	if cdFrame.Clear then pcall(cdFrame.Clear, cdFrame) end
	cdFrame:Hide()
end

local function showCooldownIfAllowed()
	if not cdFrame then return end
	if (not wasSuppressed) and curFade > 0.05 then
		cdFrame:SetAlpha(curFade)
		cdFrame:Show()
	else
		cdFrame:Hide()
	end
end

local function isPointerOverWorldFrame()
	if GetMouseFoci then
		local ok, foci = pcall(GetMouseFoci)
		if ok and not isSecret(foci) and type(foci) == "table" then
			local top = foci[1]
			if not isSecret(top) then
				return top == nil or top == WorldFrame
			end
		end
	elseif GetMouseFocus then
		local ok, focus = pcall(GetMouseFocus)
		if ok and not isSecret(focus) then
			return focus == nil or focus == WorldFrame
		end
	end
	return false
end

local function shouldSuppressBlizzardConflict(st, dt)
	if not st.hideOnMouselook then
		lmbHoldTime = 0
		lmbOrbiting = false
		return false
	end
	if IsMouselooking then
		local ok, ml = pcall(IsMouselooking)
		if ok and not isSecret(ml) and ml then return true end
	end
	if IsMouseButtonDown then
		local ok, down = pcall(IsMouseButtonDown, "LeftButton")
		if ok and not isSecret(down) and down then
			if lmbOrbiting or isPointerOverWorldFrame() then
				lmbHoldTime = lmbHoldTime + (dt or 0)
				if lmbHoldTime >= 0.12 then
					lmbOrbiting = true
					return true
				end
			else
				lmbHoldTime = 0
				lmbOrbiting = false
			end
		else
			lmbHoldTime = 0
			lmbOrbiting = false
		end
	end
	if GetCursorInfo then
		local ok, ctype = pcall(GetCursorInfo)
		if ok and not isSecret(ctype) and ctype ~= nil then return true end
	end
	if SpellIsTargeting then
		local ok, tgt = pcall(SpellIsTargeting)
		if ok and not isSecret(tgt) and tgt then return true end
	end
	for i = 1, #BLIZZ_SUPPRESS_FRAMES do
		local f = _G[BLIZZ_SUPPRESS_FRAMES[i]]
		if f and f.IsShown then
			local ok, shown = pcall(f.IsShown, f)
			if ok and not isSecret(shown) and shown then return true end
		end
	end
	return false
end

local function updateCastOrGcd()
	isCastingNow = false
	castEndTime = nil
	if not (cdFrame and currentState.visible) then
		hideCooldown()
		return
	end

	-- 1. ALWAYS inspect active cast/channel first so OOC cast wake-up works even when cursorGcd == false!
	local startMs, endMs, isCast
	if UnitCastingInfo then
		local ok, cName, _, _, sMs, eMs = pcall(UnitCastingInfo, "player")
		if ok and (isSecret(cName) or cName ~= nil) then
			isCastingNow = true
			if (not isSecret(sMs)) and (not isSecret(eMs)) and type(sMs) == "number" and type(eMs) == "number" and eMs > sMs then
				startMs, endMs, isCast = sMs, eMs, true
				castEndTime = eMs / 1000
			end
		end
	end
	if not isCastingNow and UnitChannelInfo then
		local ok, cName, _, _, sMs, eMs = pcall(UnitChannelInfo, "player")
		if ok and (isSecret(cName) or cName ~= nil) then
			isCastingNow = true
			if (not isSecret(sMs)) and (not isSecret(eMs)) and type(sMs) == "number" and type(eMs) == "number" and eMs > sMs then
				startMs, endMs, isCast = sMs, eMs, false
				castEndTime = eMs / 1000
			end
		end
	end

	if not currentState.showGcd then
		hideCooldown()
		return
	end

	if startMs and endMs then
		local startSec = startMs / 1000
		local durSec = (endMs - startMs) / 1000
		if durSec > 0.05 and cdFrame.SetCooldown then
			cdActive = true
			cdEndTime = startSec + durSec
			if cdFrame.SetReverse then pcall(cdFrame.SetReverse, cdFrame, isCast == true) end
			pcall(cdFrame.SetCooldown, cdFrame, startSec, durSec)
			showCooldownIfAllowed()
			return
		end
	end

	-- 2. Otherwise check Global Cooldown (GCD dummy spell 61304)
	if cdFrame.SetReverse then pcall(cdFrame.SetReverse, cdFrame, false) end
	local startSec, durSec, hasSecretGcd = nil, nil, false
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, GCD_SPELL_ID)
		if ok and isSecret(info) then
			hasSecretGcd = true
		elseif ok and type(info) == "table" then
			if (not isSecret(info.startTime)) and (not isSecret(info.duration)) then
				startSec, durSec = info.startTime, info.duration
			else
				hasSecretGcd = true
			end
		end
	elseif GetSpellCooldown then
		local ok, s, d = pcall(GetSpellCooldown, GCD_SPELL_ID)
		if ok and (not isSecret(s)) and (not isSecret(d)) then
			startSec, durSec = s, d
		end
	end
	local nowSec = GetTime and GetTime() or 0
	if type(startSec) == "number" and type(durSec) == "number" and startSec > 0 and durSec > 0 and durSec <= 2.0 and (startSec + durSec) > nowSec then
		if cdFrame.SetCooldown then
			cdActive = true
			cdEndTime = startSec + durSec
			pcall(cdFrame.SetCooldown, cdFrame, startSec, durSec)
			showCooldownIfAllowed()
			return
		end
	elseif hasSecretGcd and C_Spell and C_Spell.GetSpellCooldownDuration and cdFrame.SetCooldownFromDurationObject then
		-- Midnight / WoW Forever 1.60 secret-safe duration object fallback for GCD sweep!
		local okD, durObj = pcall(C_Spell.GetSpellCooldownDuration, GCD_SPELL_ID)
		if okD and durObj then
			cdActive = true
			cdEndTime = nowSec + 1.55
			pcall(cdFrame.SetCooldownFromDurationObject, cdFrame, durObj)
			showCooldownIfAllowed()
			return
		end
	end

	hideCooldown()
end

local function onCursorUpdate(_, elapsed, snapFade)
	if not currentState.visible then
		holder:SetScript("OnUpdate", nil)
		clearTrail()
		holder:Hide()
		if trailRoot then trailRoot:Hide() end
		return
	end
	local dt = elapsed or 0.016
	if dt > 0.1 then dt = 0.1 end
	animTime = animTime + dt

	-- Auto-expire completed GCD / cast timestamps even when WoW fires no expiry event!
	local nowSec = GetTime and GetTime() or 0
	if castEndTime and nowSec >= castEndTime then
		isCastingNow = false
		castEndTime = nil
	end
	if cdActive and cdEndTime and nowSec >= cdEndTime then
		hideCooldown()
	end

	local st = currentState
	local suppressed = shouldSuppressBlizzardConflict(st, dt)

	-- Follow hardware cursor cleanly in UIParent coordinate space (skip moving while suppressed!)
	local ux, uy
	if GetCursorPosition then
		local ok, cx, cy = pcall(GetCursorPosition)
		if ok and (not isSecret(cx)) and (not isSecret(cy)) and type(cx) == "number" and type(cy) == "number" then
			local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
			if scale <= 0 then scale = 1 end
			ux, uy = cx / scale, cy / scale
			if not suppressed then
				holder:ClearAllPoints()
				holder:SetPoint("CENTER", UIParent, "BOTTOMLEFT", ux, uy)
			end
		end
	end

	-- Suppress cleanly during mouselook / LMB camera orbit / drag / AoE targeting / World Map / Edit Mode
	if suppressed then
		if not wasSuppressed then clearTrail() end
		wasSuppressed = true
		curFade = 0
		ringTex:Hide()
		glowTex:Hide()
		if sparkleHead then sparkleHead:Hide() end
		if cdFrame then cdFrame:Hide() end
		if trailRoot then trailRoot:Hide() end
		return
	elseif wasSuppressed then
		wasSuppressed = false
		idleTime = 0
		lastMoveX, lastMoveY = ux, uy
		prevX, prevY = ux, uy
		emitCarry = 0
		if trailRoot then trailRoot:SetShown(st.trailTex ~= nil) end
	end

	local activeFull = st.inCombat or st.isPreview or st.procActive or isCastingNow
	if activeFull then
		idleTime = 0
		if ux and uy then lastMoveX, lastMoveY = ux, uy end
	elseif ux and uy then
		if lastMoveX and lastMoveY then
			local mdx, mdy = ux - lastMoveX, uy - lastMoveY
			if (mdx * mdx + mdy * mdy) >= 2.25 then
				idleTime = 0
				lastMoveX, lastMoveY = ux, uy
			else
				idleTime = idleTime + dt
			end
		else
			lastMoveX, lastMoveY = ux, uy
			idleTime = 0
		end
	end

	local targetFade = 1.0
	if not activeFull and st.idleFade then
		if idleTime > 1.2 then
			targetFade = math.max(0.0, 0.32 * (1.0 - (idleTime - 1.2) / 0.6))
		else
			targetFade = 0.32
		end
	end
	if snapFade then
		curFade = targetFade
	elseif dt > 0 then
		curFade = curFade + (targetFade - curFade) * math.min(1.0, dt * 8.0)
	end

	local effAlpha = (st.alpha or 0.85) * curFade
	local c = st.color or { 0.45, 0.80, 1.0 }
	local speed = st.spinSpeed or 0
	if speed > 0 and not st.hideRing and ringTex.SetRotation then
		rotAngle = (rotAngle + dt * speed) % (math.pi * 2)
		ringTex:SetRotation(rotAngle)
		glowTex:SetRotation(-rotAngle * 0.5)
	elseif rotAngle ~= 0 and ringTex.SetRotation then
		rotAngle = 0
		ringTex:SetRotation(0)
		glowTex:SetRotation(0)
	end

	local pulse = 1.0
	if st.procReact then
		local freq = st.urgent and 3.6 or 1.8
		pulse = 0.88 + 0.12 * math.sin(animTime * freq)
		if not st.hideRing and effAlpha > 0.02 then
			glowTex:SetVertexColor(c[1], c[2], c[3], math.min(1, effAlpha * 0.46 * pulse))
			glowTex:Show()
		else
			glowTex:Hide()
		end
	else
		glowTex:Hide()
	end
	if not st.hideRing and effAlpha > 0.02 then
		ringTex:SetVertexColor(c[1], c[2], c[3], math.min(1, effAlpha * pulse))
		ringTex:Show()
	else
		ringTex:Hide()
	end

	if cdFrame then
		if cdActive and st.showGcd and curFade > 0.05 then
			cdFrame:SetAlpha(curFade)
			cdFrame:Show()
		else
			cdFrame:Hide()
		end
	end

	-- Soft center sparkle accent (only on hollow rings / trail-only — NEVER double-stacks over Comet Starburst / Supernova!)
	if sparkleHead and st.drawExtraSparkle and effAlpha > 0.02 then
		local tw = 0.90 + 0.10 * math.sin(animTime * 2.4)
		local scSz = math.max(16, math.floor((st.sizePx or 48) * 0.44 * (0.97 + 0.03 * math.sin(animTime * 1.8))))
		sparkleHead:SetSize(scSz, scSz)
		if st.trailColor == "rainbow" and not st.procReact then
			local rr, rg, rb = hsvToRgb(animTime * 0.14)
			sparkleHead:SetVertexColor(0.35 + 0.65 * rr, 0.35 + 0.65 * rg, 0.35 + 0.65 * rb, math.min(1, effAlpha * 0.85 * tw))
		else
			sparkleHead:SetVertexColor(0.45 + 0.55 * c[1], 0.45 + 0.55 * c[2], 0.45 + 0.55 * c[3], math.min(1, effAlpha * 0.85 * tw))
		end
		if sparkleHead.SetRotation then
			sparkleHead:SetRotation(math.sin(animTime * 0.8) * 0.20)
		end
		sparkleHead:Show()
	elseif sparkleHead then
		sparkleHead:Hide()
	end

	-- Comet / Sparkle particle trail
	if ux and uy and dt > 0 then
		local trailMult = activeFull and 1.0 or math.min(1.0, math.max(0.45, curFade * 2.2))
		updateTrail(dt, ux, uy, st, curFade > 0.04, trailMult)
	end
end

function CursorHUD.init()
	if holder then return end

	-- Dedicated click-through full-screen layer for shooting-star comet particles (0 GC):
	-- FULLSCREEN strata sits cleanly ABOVE all MEDIUM/HIGH/DIALOG addon & picker windows while remaining strictly BELOW DropDowns & GameTooltip!
	trailRoot = CreateFrame("Frame", "SpellForeverCursorTrail", UIParent)
	trailRoot:SetAllPoints(UIParent)
	trailRoot:SetFrameStrata("FULLSCREEN")
	trailRoot:SetFrameLevel(10)
	trailRoot:EnableMouse(false)
	trailRoot:Hide()
	for i = 1, MAX_PARTICLES do
		local t = trailRoot:CreateTexture(nil, "OVERLAY")
		t:SetBlendMode("ADD")
		t:SetTexture(ns.TEX.particle_star)
		t:Hide()
		trailPool[i] = {
			tex = t,
			texKey = "particle_star",
			active = false,
			x = 0, y = 0, vx = 0, vy = 0,
			age = 0, life = 0.4, size0 = 18,
			rot = 0, spin = 0,
			r = 1, g = 1, b = 1,
		}
	end

	holder = CreateFrame("Frame", "SpellForeverCursorHUD", UIParent)
	holder:SetFrameStrata("FULLSCREEN")
	holder:SetFrameLevel(20)
	holder:SetSize(48, 48)
	holder:EnableMouse(false)

	-- Soft bloom glow behind ring when a proc is active
	glowTex = holder:CreateTexture(nil, "BACKGROUND")
	glowTex:SetPoint("TOPLEFT", holder, "TOPLEFT", -8, 8)
	glowTex:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", 8, -8)
	glowTex:SetTexture(ns.TEX.cursor_halo)
	glowTex:SetBlendMode("ADD")
	glowTex:Hide()

	-- Main selectable cursor ring / core texture
	ringTex = holder:CreateTexture(nil, "ARTWORK")
	ringTex:SetAllPoints(holder)
	ringTex:SetBlendMode("ADD")
	ringTex:SetTexture(ns.TEX.cursor_rune_ring)

	-- Optional twinkling Sparkle Comet Head directly on cursor tip
	sparkleHead = holder:CreateTexture(nil, "OVERLAY")
	sparkleHead:SetPoint("CENTER", holder, "CENTER", 0, 0)
	sparkleHead:SetSize(28, 28)
	sparkleHead:SetBlendMode("ADD")
	sparkleHead:SetTexture(ns.TEX.cursor_comet_star)
	sparkleHead:Hide()

	-- Optional inner circular GCD / Cast sweep
	local okCd, cd = pcall(CreateFrame, "Cooldown", nil, holder, "CooldownFrameTemplate")
	if not (okCd and cd) then
		cd = CreateFrame("Cooldown", nil, holder)
	end
	cd:EnableMouse(false)
	cd:SetAllPoints(holder)
	cd.noCooldownCount = true -- prevents OmniCC / ElvUI / tullaCC from printing numbers on cursor!
	if cd.SetSwipeTexture then pcall(cd.SetSwipeTexture, cd, ns.TEX.cursor_sweep) end
	if cd.SetSwipeColor then pcall(cd.SetSwipeColor, cd, 1, 1, 1, 0.62) end
	if cd.SetDrawEdge then pcall(cd.SetDrawEdge, cd, false) end
	if cd.SetDrawBling then pcall(cd.SetDrawBling, cd, false) end
	if cd.SetHideCountdownNumbers then pcall(cd.SetHideCountdownNumbers, cd, true) end
	cd:Hide()
	cdFrame = cd
	holder:Hide()
end

function CursorHUD.render(activations, settings, playerClass, inCombat, isPreview)
	if not holder then CursorHUD.init() end
	local topAct = (type(activations) == "table" and activations[1]) or nil

	local st = P.resolveCursorHUD(settings, playerClass, topAct, inCombat, isPreview)
	currentState = st

	if not st.visible then
		holder:SetScript("OnUpdate", nil)
		clearTrail()
		hideCooldown()
		isCastingNow = false
		castEndTime = nil
		idleTime = 0
		wasSuppressed = false
		lmbHoldTime = 0
		lmbOrbiting = false
		holder:Hide()
		if trailRoot then trailRoot:Hide() end
		return
	end

	local wasVisible = holder:IsShown()

	-- Explicit pixel size (never blurred SetScale!)
	holder:SetSize(st.sizePx, st.sizePx)

	if st.hideRing then
		ringTex:Hide()
		glowTex:Hide()
	else
		ringTex:Show()
		if ringTex.SetBlendMode then
			ringTex:SetBlendMode(st.style == "minimal" and "BLEND" or "ADD")
		end
		if lastStyleKey ~= st.textureKey then
			lastStyleKey = st.textureKey
			ringTex:SetTexture(ns.TEX[st.textureKey] or ns.TEX.cursor_rune_ring)
			if ringTex.SetRotation then ringTex:SetRotation(0) end
			rotAngle = 0
		end
	end

	if lastTrailTexKey ~= st.trailTex then
		lastTrailTexKey = st.trailTex
		clearTrail()
	end

	local c = st.color or { 0.45, 0.80, 1.0 }
	ringTex:SetVertexColor(c[1], c[2], c[3], st.alpha)
	if cdFrame.SetSwipeColor then pcall(cdFrame.SetSwipeColor, cdFrame, c[1], c[2], c[3], 0.58) end

	if (not wasVisible) or (holder._lastShowGcd ~= st.showGcd) then
		holder._lastShowGcd = st.showGcd
		updateCastOrGcd()
	end
	if trailRoot then trailRoot:SetShown((not wasSuppressed) and st.trailTex ~= nil) end
	holder:Show()
	holder:SetScript("OnUpdate", onCursorUpdate)
	onCursorUpdate(holder, 0, not wasVisible)
end

function CursorHUD.refreshCooldown()
	if holder and currentState.visible then
		updateCastOrGcd()
	end
end

function CursorHUD.isVisible()
	return holder and holder:IsShown() or false
end

function CursorHUD.isSuppressed()
	return wasSuppressed == true
end

function CursorHUD.currentFade()
	return curFade
end

function CursorHUD.currentStyle()
	return currentState.style
end

function CursorHUD.currentTrail()
	return currentState.trailId
end
