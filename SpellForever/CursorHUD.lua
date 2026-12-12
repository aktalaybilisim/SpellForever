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

local function isSecret(v)
	return (issecretvalue and issecretvalue(v))
		or (canaccessvalue and not canaccessvalue(v))
		or false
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
	elseif st.procActive and st.color then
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

local function updateTrail(dt, cx, cy, st)
	-- 1. Emit comet particles smoothly along cursor movement vector
	if st.trailTex then
		if prevX and prevY then
			local dx, dy = cx - prevX, cy - prevY
			local dist = math.sqrt(dx * dx + dy * dy)
			if dist > 0.5 and dist < 600 then
				local step = st.trailStep or 6.5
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
	elseif prevX then
		clearTrail()
	end

	-- 2. Advance, twinkle, shrink, and fade active comet particles
	local baseAlpha = st.alpha or 0.85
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
	if not cdFrame then return end
	if cdFrame.Clear then pcall(cdFrame.Clear, cdFrame) end
	cdFrame:Hide()
end

local function updateCastOrGcd()
	if not (cdFrame and currentState.visible and currentState.showGcd) then
		hideCooldown()
		return
	end

	-- 1. Check active spell cast or channel first
	local startMs, endMs, isCast
	if UnitCastingInfo then
		local ok, _, _, _, sMs, eMs = pcall(UnitCastingInfo, "player")
		if ok and type(sMs) == "number" and type(eMs) == "number" and not isSecret(sMs) and not isSecret(eMs) and eMs > sMs then
			startMs, endMs, isCast = sMs, eMs, true
		end
	end
	if not startMs and UnitChannelInfo then
		local ok, _, _, _, sMs, eMs = pcall(UnitChannelInfo, "player")
		if ok and type(sMs) == "number" and type(eMs) == "number" and not isSecret(sMs) and not isSecret(eMs) and eMs > sMs then
			startMs, endMs, isCast = sMs, eMs, false
		end
	end
	if startMs and endMs then
		local startSec = startMs / 1000
		local durSec = (endMs - startMs) / 1000
		if durSec > 0.05 and cdFrame.SetCooldown then
			if cdFrame.SetReverse then pcall(cdFrame.SetReverse, cdFrame, isCast == true) end
			cdFrame:Show()
			pcall(cdFrame.SetCooldown, cdFrame, startSec, durSec)
			return
		end
	end

	-- 2. Otherwise check Global Cooldown (GCD dummy spell 61304)
	if cdFrame.SetReverse then pcall(cdFrame.SetReverse, cdFrame, false) end
	local startSec, durSec, hasSecretGcd = nil, nil, false
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, info = pcall(C_Spell.GetSpellCooldown, GCD_SPELL_ID)
		if ok and type(info) == "table" and not isSecret(info) then
			if not isSecret(info.startTime) and not isSecret(info.duration) then
				startSec, durSec = info.startTime, info.duration
			else
				hasSecretGcd = true
			end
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
	elseif hasSecretGcd and C_Spell and C_Spell.GetSpellCooldownDuration and cdFrame.SetCooldownFromDurationObject then
		-- Midnight / WoW Forever 1.60 secret-safe duration object fallback for GCD sweep!
		local okD, durObj = pcall(C_Spell.GetSpellCooldownDuration, GCD_SPELL_ID)
		if okD and durObj then
			cdFrame:Show()
			pcall(cdFrame.SetCooldownFromDurationObject, cdFrame, durObj)
			return
		end
	end

	hideCooldown()
end

local function onCursorUpdate(_, elapsed)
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

	-- Follow hardware cursor cleanly in UIParent coordinate space
	local ux, uy
	if GetCursorPosition then
		local ok, cx, cy = pcall(GetCursorPosition)
		if ok and type(cx) == "number" and type(cy) == "number" then
			local scale = (UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()) or 1
			if scale <= 0 then scale = 1 end
			ux, uy = cx / scale, cy / scale
			holder:ClearAllPoints()
			holder:SetPoint("CENTER", UIParent, "BOTTOMLEFT", ux, uy)
		end
	end

	local st = currentState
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
		if not st.hideRing then
			glowTex:SetVertexColor(c[1], c[2], c[3], math.min(1, st.alpha * 0.46 * pulse))
			glowTex:Show()
		else
			glowTex:Hide()
		end
	else
		glowTex:Hide()
	end
	if not st.hideRing then
		ringTex:SetVertexColor(c[1], c[2], c[3], math.min(1, st.alpha * pulse))
	end

	-- Soft slow-breathing shooting-star Sparkle Core directly over cursor tip!
	if sparkleHead and st.sparkleCore then
		local tw = 0.90 + 0.10 * math.sin(animTime * 2.4)
		local scSz = math.max(20, math.floor((st.sizePx or 48) * 0.62 * (0.97 + 0.03 * math.sin(animTime * 1.8))))
		sparkleHead:SetSize(scSz, scSz)
		if st.trailColor == "rainbow" and not st.procActive then
			local rr, rg, rb = hsvToRgb(animTime * 0.14)
			sparkleHead:SetVertexColor(0.35 + 0.65 * rr, 0.35 + 0.65 * rg, 0.35 + 0.65 * rb, math.min(1, st.alpha * 1.05 * tw))
		else
			-- Soft luminous center tinted toward cursor/proc color so it glows smoothly over the glove
			sparkleHead:SetVertexColor(0.45 + 0.55 * c[1], 0.45 + 0.55 * c[2], 0.45 + 0.55 * c[3], math.min(1, st.alpha * 1.05 * tw))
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
		updateTrail(dt, ux, uy, st)
	end
end

function CursorHUD.init()
	if holder then return end

	-- Dedicated click-through full-screen layer for shooting-star comet particles (0 GC!)
	trailRoot = CreateFrame("Frame", "SpellForeverCursorTrail", UIParent)
	trailRoot:SetAllPoints(UIParent)
	trailRoot:SetFrameStrata("TOOLTIP")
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
		holder:Hide()
		if trailRoot then trailRoot:Hide() end
		return
	end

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

	updateCastOrGcd()
	if trailRoot then trailRoot:SetShown(st.trailTex ~= nil) end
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

function CursorHUD.currentTrail()
	return currentState.trailId
end
