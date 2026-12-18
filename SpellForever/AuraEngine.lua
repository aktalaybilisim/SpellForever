local ADDON, ns = ...
local P = ns.Parser

-- Native Blizzard AuraContainer engine for WoW Forever 1.60 / Retail Midnight 12.x.
-- Tracks BOTH player buffs/debuffs (e.g. Fingers of Frost 1/2 stacks, Clearcasting, Missile Barrage)
-- AND hostile target debuffs (e.g. Frostbite / Frost Nova / Freeze / Blackout -> Top Crown!) natively
-- inside Blizzard's secret-safe AuraContainer system with real-time StatusBar+MaskTexture draining.
-- All structural AuraContainer mutations are guarded against InCombatLockdown() and deferred cleanly
-- until PLAYER_REGEN_ENABLED. On Classic Era 1.15.9, safely reports isActive() == false.
local AuraEngine = {}
ns.AuraEngine = AuraEngine

local anchor
local targetWrap
local playerContainer
local targetContainer
local initialized = false
local active = false
local paused = false
local inCombatNow = false
local targetValidHostile = false
local durationFormatter = nil

local entries = {}          -- [ruleId] = { id, raw, container, unit, filter, keyA, keyB, btnA, btnB, maskA, maskB, autoOuter, glowFrames, nativeGlowActive, nativeGlowCount }
local entryOrder = {}       -- ordered list of ruleIds
local latestSettings = {}
local latestResolvedGlows = {}
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local pendingApply = false
local pendingVisuals = false -- the aura buttons could not be touched: their looks wait until they can
local pendingRegs = {}      -- deferred registerRule calls queued during combat lockdown
local pendingRemovals = {}  -- deferred removeRule calls queued during combat lockdown
local pendingTargetRefresh = false

local function inLockdown()
	return InCombatLockdown and InCombatLockdown() or false
end

-- The game's aura buttons refuse every call of an addon, even GetParent, while auras are secret. That can outlast the
-- player's own fight: dead while the group still fights a boss, or in a PvP match. InCombatLockdown() does not tell.
local function buttonsHeld()
	if inLockdown() then return true end
	local first = entries[entryOrder[1]]
	local btn = first and first.btnA
	if btn and btn.CanBeAccessedInContext then
		local ok, can = pcall(btn.CanBeAccessedInContext, btn)
		if ok and not (ns.isSecret and ns.isSecret(can)) and type(can) == "boolean" then return not can end
	end
	if C_Secrets and C_Secrets.ShouldAurasBeSecret then
		local ok, secret = pcall(C_Secrets.ShouldAurasBeSecret)
		return ok and ((ns.isSecret and ns.isSecret(secret)) or secret == true) and true or false
	end
	return false
end

local function loadAuraContainerAddon()
	local loader = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
	if not loader then return false end
	local ok, loaded, reason = pcall(loader, "Blizzard_AuraContainer")
	return ok and (loaded == true or reason == "ALREADY_LOADED")
end

local function createContainer(name, unit, parentFrame)
	local ok, c = pcall(CreateFrame, "AuraContainer", name, parentFrame or anchor, "CustomAuraContainerTemplate")
	if not (ok and c and c.AddAuraSlot and c.SetUnit) then return nil end
	c:SetAllPoints(parentFrame or anchor)
	c:SetUnit(unit)
	if c.SetEnabled then pcall(c.SetEnabled, c, true) end
	-- Or it reads the game's made-up auras while Edit Mode is open, in a fight too, and no real proc shows
	if c.SetEditModePreviewEnabled then pcall(c.SetEditModePreviewEnabled, c, false) end
	return c
end

local function ensureFormatter()
	if durationFormatter then return durationFormatter end
	if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
		local ok, fmt = pcall(C_StringUtil.CreateNumericRuleFormatter)
		if ok and fmt and fmt.AddBreakpoint then
			pcall(fmt.AddBreakpoint, fmt, {
				threshold = 0,
				step = 1,
				rounding = (Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Up) or 0,
				format = "%.0fs",
			})
			durationFormatter = fmt
		end
	end
	return durationFormatter
end

local function texForArt(art, side)
	if ns.resolveArtTexture then
		return ns.resolveArtTexture(art, side)
	end
	if side == "TOP" or side == "BOTTOM" then
		local ck = (ns.CROWN_FOR_ART and ns.CROWN_FOR_ART[art]) or "crown_frostfire"
		return ns.TEX[ck] or ns.TEX.crown_frostfire
	end
	local sk = (ns.SIDE_FOR_CROWN and ns.SIDE_FOR_CROWN[art]) or art
	return ns.TEX[sk] or ns.TEX.arcane
end

local function computeWantOverlay(eff, settings)
	local allowBurst = (eff.category ~= "burst") or (settings.showBurst ~= false)
	return (settings.enabled ~= false)
		and (settings.overlayEnabled ~= false)
		and eff.enabled
		and eff.showOverlay
		and allowBurst
		and (eff.position ~= "NONE")
end

local function computeWantGlow(eff, settings)
	local allowBurst = (eff.category ~= "burst") or (settings.showBurst ~= false)
	return (settings.enabled ~= false)
		and (settings.glowEnabled ~= false)
		and eff.enabled
		and eff.showGlow
		and allowBurst
end

local function addAlphaPulse(region, fromA, toA, dur, startDelay)
	if not (region and region.CreateAnimationGroup) then return nil, nil end
	local ok, ag = pcall(region.CreateAnimationGroup, region)
	if not (ok and ag and ag.CreateAnimation) then return nil, nil end
	if ag.SetLooping then pcall(ag.SetLooping, ag, "BOUNCE") end
	local ok2, a = pcall(ag.CreateAnimation, ag, "Alpha")
	if ok2 and a then
		if a.SetFromAlpha then pcall(a.SetFromAlpha, a, fromA) end
		if a.SetToAlpha then pcall(a.SetToAlpha, a, toA) end
		if a.SetDuration then pcall(a.SetDuration, a, dur) end
		if a.SetSmoothing then pcall(a.SetSmoothing, a, "IN_OUT") end
		if startDelay and startDelay > 0 and a.SetStartDelay then pcall(a.SetStartDelay, a, startDelay) end
	end
	pcall(ag.Play, ag)
	return ag, a
end

-- Reusable out-of-combat scratch tables for priority-ordered multi-proc button slot assignment (zero combat GC).
local glowSortList = {}
local glowUsedByBtn = {}
local glowTotalByBtn = {}

local function sortGlowEntriesDesc(a, b)
	if a.prio ~= b.prio then return a.prio > b.prio end
	return a.id < b.id
end

local function hasBlizzAtlas(name)
	local ct = _G and _G.C_Texture
	if not (ct and ct.GetAtlasInfo and name) then return false end
	local ok, info = pcall(ct.GetAtlasInfo, name)
	return ok and (not (ns.isSecret and ns.isSecret(info))) and type(info) == "table"
end

-- IconAlertAnts is 256 x 256 with 22 pictures of 48 x 48, five to a row: the last 16 pixels of each side are empty
local ANTS_FRAMES, ANTS_CELL = 22, 48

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

local function ensureNativeGlowFrame(entry, appBar, idx)
	if not entry.glowFrames then entry.glowFrames = {} end
	local gf = entry.glowFrames[idx]
	if gf then
		-- Pooled slot frame was recycled by Blizzard -> reparent & reuse existing frame/animations (zero leaks!)
		local ok, parent = pcall(gf.GetParent, gf)
		if ok and not (ns.isSecret and ns.isSecret(parent)) and parent ~= appBar then pcall(gf.SetParent, gf, appBar) end
		return gf
	end

	-- 100% Native Blizzard in-game action bar glow assets on our own non-secure Frame (NEVER parented to Blizzard's protected ActionButton!).
	-- Strictly aligned to button bounds (bw x bh, tight inner-padding scale, ZERO neighbor crash) with priority-ordered FrameLevel
	-- and native Blizzard Indicator-Gray multi-proc orbs floating cleanly above all borders on pipFrame!
	local A = ns.GLOW_ASSETS or {}
	gf = CreateFrame("Frame", nil, appBar)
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
		gf._procLoopIsAdd = false
		if not addFlipBook(procLoop, 6, 5, 30, 1.40) then
			procLoop:SetTexCoord(0, 0.2, 0, 1 / 6)
		end
	else
		procLoop:SetTexture(A.classicAnts or "Interface\\SpellActivationOverlay\\IconAlertAnts")
		procLoop:SetBlendMode("BLEND")
		setDesatSafe(procLoop, true)
		gf._procLoopScale = 1.14
		gf._procLoopIsAdd = false
		if not addFlipBook(procLoop, 5, 5, ANTS_FRAMES, 1.18, ANTS_CELL) then
			procLoop:SetTexCoord(0, ANTS_CELL / 256, 0, ANTS_CELL / 256)
		end
	end
	addAlphaPulse(procLoop, 0.78, 1.0, 1.45, 0)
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
	addAlphaPulse(bagAura, 0.48, 0.90, 1.45, 0)
	gf.bagAura = bagAura

	-- 3) WoW Autocast: HD Blizzard PetAutoCast-Ants (or UI-ActionButton-Border) + 4 Blizzard star4 corner sparkles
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
	addAlphaPulse(autoRim, 0.56, 0.92, 1.35, 0)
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
		if not addFlipBook(procAlt, 6, 5, 30, 1.40) then
			procAlt:SetTexCoord(0, 0.2, 0, 1 / 6)
		end
		addAlphaPulse(procAlt, 0.78, 1.0, 1.45, 0)
	elseif hasBlizzAtlas(A.autoCornAtlas) and procAlt.SetAtlas then
		pcall(procAlt.SetAtlas, procAlt, A.autoCornAtlas, false)
		procAlt:SetBlendMode("BLEND")
		setDesatSafe(procAlt, true)
		gf._procAltScale = 1.04
		gf._procAltIsAdd = false
		addAlphaPulse(procAlt, 0.54, 0.92, 1.35, 0)
	else
		procAlt:SetTexture(A.classicAlert or "Interface\\SpellActivationOverlay\\IconAlert")
		procAlt:SetTexCoord(0.0078125, 0.5078125, 0.27734375, 0.52734375)
		procAlt:SetBlendMode("ADD")
		setDesatSafe(procAlt, true)
		gf._procAltScale = 1.08
		gf._procAltIsAdd = true
		addAlphaPulse(procAlt, 0.48, 0.88, 1.35, 0)
	end
	gf.procAlt = procAlt

	-- 5) WoW Classic Ants: Authentic 5x5 IconAlertAnts marching ants (available on BOTH WoW Forever & Classic Era!)
	local classicAnts = gf:CreateTexture(nil, "OVERLAY")
	classicAnts:SetPoint("CENTER", gf, "CENTER", 0, 0)
	classicAnts:SetTexture(A.classicAnts or "Interface\\SpellActivationOverlay\\IconAlertAnts")
	classicAnts:SetBlendMode("BLEND")
	setDesatSafe(classicAnts, true)
	gf._classicAntsScale = 1.14
	if not addFlipBook(classicAnts, 5, 5, ANTS_FRAMES, 1.12, ANTS_CELL) then
		classicAnts:SetTexCoord(0, ANTS_CELL / 256, 0, ANTS_CELL / 256)
	end
	addAlphaPulse(classicAnts, 0.80, 1.0, 1.40, 0)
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
	addAlphaPulse(flashTex, 0.48, 0.88, 1.38, 0)
	gf.flashTex = flashTex

	-- 7) 4 Genuine Blizzard Star Sparkles (Interface\Cooldown\star4) tucked strictly on button corners!
	local sparkCorners = {
		{ "TOPLEFT", 2, -2, 0.00 },
		{ "TOPRIGHT", -2, -2, 0.25 },
		{ "BOTTOMRIGHT", -2, 2, 0.50 },
		{ "BOTTOMLEFT", 2, 2, 0.75 },
	}
	gf.sparks = {}
	for i = 1, 4 do
		local c = sparkCorners[i]
		local sp = gf:CreateTexture(nil, "OVERLAY", nil, 3)
		sp:SetTexture(A.classicStar or "Interface\\Cooldown\\star4")
		sp:SetBlendMode("ADD")
		sp:SetSize(10, 10)
		sp:SetPoint("CENTER", gf, c[1], c[2], c[3])
		addAlphaPulse(sp, 0.22, 0.68, 1.25, c[4])
		gf.sparks[i] = sp
	end

	-- 8) Native Blizzard Multi-Proc Orb Gem (Interface\COMMON\Indicator-Gray) on higher FrameLevel child!
	local orbTex = A.pipOrb or "Interface\\COMMON\\Indicator-Gray"
	local pipFrame = CreateFrame("Frame", nil, gf)
	pipFrame:EnableMouse(false)
	pipFrame:SetSize(8, 8)
	local pipBg = pipFrame:CreateTexture(nil, "ARTWORK")
	pipBg:SetTexture(orbTex)
	pipBg:SetAllPoints(pipFrame)
	pipBg:SetVertexColor(0, 0, 0, 0.74)
	local pipFill = pipFrame:CreateTexture(nil, "OVERLAY")
	pipFill:SetTexture(orbTex)
	pipFill:SetPoint("TOPLEFT", pipFrame, "TOPLEFT", 1, -1)
	pipFill:SetPoint("BOTTOMRIGHT", pipFrame, "BOTTOMRIGHT", -1, 1)
	setDesatSafe(pipFill, true)
	pipFrame:Hide()
	gf.pipFrame = pipFrame
	gf.pipFill = pipFill

	gf:Hide()
	entry.glowFrames[idx] = gf
	return gf
end

local function styleNativeGlowFrame(gf, style, color, bw, bh, slotIdx, showPip, strata, pipLevel)
	local c = color or { 0.24, 0.88, 1.00 }
	local r, g, b = c[1] or 1, c[2] or 0.8, c[3] or 0.2
	local st = (style == "ants" or style == "pulse" or style == "sparkle" or style == "brackets" or style == "pixel" or style == "bar")
		and style or "ants"
	local w, h = bw or 36, bh or 36
	local idx = math.max(1, math.min(4, slotIdx or 1))
	local addCap = (idx >= 2) and 0.24 or 0.56

	if st == "ants" then
		local sc = gf._procLoopScale or 1.24
		gf.procLoop:SetSize(w * sc, h * sc)
		gf.procLoop:SetVertexColor(r, g, b, gf._procLoopIsAdd and addCap or (idx >= 2 and 0.44 or 0.68))
		gf.procLoop:Show()
	else
		gf.procLoop:Hide()
	end

	if st == "pulse" then
		local sc = gf._bagAuraScale or 1.04
		gf.bagAura:SetSize(w * sc, h * sc)
		gf.bagAura:SetVertexColor(r, g, b, gf._bagAuraIsAdd and addCap or (idx >= 2 and 0.44 or 0.68))
		gf.bagAura:Show()
	else
		gf.bagAura:Hide()
	end

	if st == "sparkle" then
		local sc = gf._autoRimScale or 1.04
		gf.autoRim:SetSize(w * sc, h * sc)
		gf.autoRim:SetVertexColor(r, g, b, gf._autoRimIsAdd and (idx >= 2 and 0.22 or 0.52) or (idx >= 2 and 0.42 or 0.64))
		gf.autoRim:Show()
	else
		gf.autoRim:Hide()
	end

	if st == "brackets" then
		local sc = gf._procAltScale or 1.24
		gf.procAlt:SetSize(w * sc, h * sc)
		gf.procAlt:SetVertexColor(r, g, b, gf._procAltIsAdd and addCap or (idx >= 2 and 0.44 or 0.68))
		gf.procAlt:Show()
	else
		gf.procAlt:Hide()
	end

	if st == "pixel" then
		local sc = gf._classicAntsScale or 1.14
		gf.classicAnts:SetSize(w * sc, h * sc)
		gf.classicAnts:SetVertexColor(r, g, b, idx >= 2 and 0.46 or 0.70)
		gf.classicAnts:Show()
	else
		gf.classicAnts:Hide()
	end

	if st == "bar" then
		local sc = gf._flashScale or 1.02
		gf.flashTex:SetSize(w * sc, h * sc)
		gf.flashTex:SetVertexColor(r, g, b, gf._flashIsAdd and (idx >= 2 and 0.22 or 0.52) or (idx >= 2 and 0.40 or 0.64))
		gf.flashTex:Show()
	else
		gf.flashTex:Hide()
	end

	local showSparks = (st == "sparkle")
	for i = 1, 4 do
		if showSparks then
			gf.sparks[i]:SetSize(10, 10)
			gf.sparks[i]:SetVertexColor(r * 0.55 + 0.45, g * 0.55 + 0.45, b * 0.55 + 0.45, idx >= 2 and 0.28 or 0.66)
			gf.sparks[i]:Show()
		else
			gf.sparks[i]:Hide()
		end
	end

	if gf.pipFrame then
		if showPip then
			gf.pipFrame:ClearAllPoints()
			gf.pipFrame:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 2 + (idx - 1) * 7, 2)
			if gf.pipFrame.SetFrameStrata then pcall(gf.pipFrame.SetFrameStrata, gf.pipFrame, strata or "MEDIUM") end
			if gf.pipFrame.SetFrameLevel then pcall(gf.pipFrame.SetFrameLevel, gf.pipFrame, pipLevel or 30) end
			gf.pipFill:SetVertexColor(r, g, b, 0.84)
			gf.pipFrame:Show()
		else
			gf.pipFrame:Hide()
		end
	end
end

-- Our glow frames hang on the game's own aura buttons. If the game takes that for a protected place, a fight does not let
-- them be moved: then they go dark (alpha is never refused) and the Lua glow, which follows the buttons, takes over.
-- The same goes while the buttons are held after a fight: what hangs on them may be refused too.
local combatMoveRefused = false

local function isLocked(gf)
	if not inLockdown() then return false end
	if not gf.IsProtected then return false end
	local ok, prot = pcall(gf.IsProtected, gf)
	return (not ok) or (ns.isSecret and ns.isSecret(prot)) or (prot and true or false)
end

local function hideGlowFrame(gf)
	pcall(gf.SetAlpha, gf, 0)
	if not isLocked(gf) then pcall(gf.Hide, gf) end
end

local function hideEntryGlows(entry)
	entry.nativeGlowActive = false
	entry.nativeGlowCount = 0
	if type(entry.glowFrames) == "table" then
		for i = 1, #entry.glowFrames do
			hideGlowFrame(entry.glowFrames[i])
		end
	end
end

local function moveGlowFrame(gf, rect, strata, level)
	gf:ClearAllPoints()
	gf:SetPoint("CENTER", UIParent, "BOTTOMLEFT", rect.px, rect.py)
	gf:SetSize(rect.bw, rect.bh)
	if gf.SetFrameStrata then pcall(gf.SetFrameStrata, gf, strata) end
	if gf.SetFrameLevel then pcall(gf.SetFrameLevel, gf, level) end
	gf:Show()
end

-- Puts a glow frame on its button. False: the game did not let it go there, and it must not stay lit where it is.
local function seatGlowFrame(gf, rect, strata, level)
	if not buttonsHeld() then
		moveGlowFrame(gf, rect, strata, level)
		gf:SetAlpha(1)
		return true
	end
	local moved = (not combatMoveRefused) and (not isLocked(gf)) and pcall(moveGlowFrame, gf, rect, strata, level)
	local ok, _, _, _, x, y = pcall(gf.GetPoint, gf)
	local okS, shown = pcall(gf.IsShown, gf)
	local known = ok and okS and not (ns.isSecret and (ns.isSecret(x) or ns.isSecret(y) or ns.isSecret(shown)))
	local there = moved
	if known then
		there = shown and type(x) == "number" and type(y) == "number" and math.abs(x - rect.px) < 1 and math.abs(y - rect.py) < 1
	end
	if not there then
		combatMoveRefused = true
		return false
	end
	pcall(gf.SetAlpha, gf, 1)
	return true
end

-- Cross-rule planner: assigns priority slot indices, total overlap count, and contrast-separated distinct colors
-- for every shared action bar button across ALL glow-eligible rules (even lazily uninstantiated ones!). It only reads.
local function rebuildGlowSlotAssignments(settings)
	if not (ns.Glow and ns.Glow.getMatchingButtonRects) then return end
	local cfg = settings or latestSettings or {}

	for i = #glowSortList, 1, -1 do glowSortList[i] = nil end
	for k in pairs(glowUsedByBtn) do glowUsedByBtn[k] = nil end
	for k in pairs(glowTotalByBtn) do glowTotalByBtn[k] = nil end

	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then
			local eff = P.effectiveRule(entry.raw, cfg.rules and cfg.rules[entry.id])
			if computeWantGlow(eff, cfg) then
				glowSortList[#glowSortList + 1] = {
					id = entry.id,
					entry = entry,
					eff = eff,
					prio = tonumber(eff.priority) or 0,
				}
			else
				entry.cachedRects = nil
			end
		end
	end
	table.sort(glowSortList, sortGlowEntriesDesc)

	for i = 1, #glowSortList do
		local item = glowSortList[i]
		local rects = ns.Glow.getMatchingButtonRects(item.eff, latestResolvedGlows and latestResolvedGlows[item.id])
		item.entry.cachedRects = rects
		if type(rects) == "table" then
			for j = 1, #rects do
				local rect = rects[j]
				if rect and rect.btn and not (rect.alpha and rect.alpha < 0.05) then
					local used = glowUsedByBtn[rect.btn]
					if not used then
						used = {}
						glowUsedByBtn[rect.btn] = used
					end
					local slotIdx = #used + 1
					local col = P.distinctGlowColor and P.distinctGlowColor(item.eff.color, used) or item.eff.color
					used[slotIdx] = col
					rect.slotIdx = slotIdx
					rect.distinctColor = col
					glowTotalByBtn[rect.btn] = slotIdx
				end
			end
		end
	end

	for i = 1, #glowSortList do
		local rects = glowSortList[i].entry.cachedRects
		if type(rects) == "table" then
			for j = 1, #rects do
				local rect = rects[j]
				if rect then
					rect.total = (rect.btn and glowTotalByBtn[rect.btn]) or 1
				end
			end
		end
	end
end

local function syncEntryGlows(entry, eff, settings, wantGlow, allowCombatAttach, skipRectRefresh)
	local appBar = entry.btnA and entry.btnA.pulsableItem and entry.btnA.pulsableItem.applicationBar
	local inCombat = inLockdown()

	-- Refresh cached button screen rects when out of combat unless already computed by rebuildGlowSlotAssignments
	if (not inCombat) and (not skipRectRefresh) and wantGlow and ns.Glow and ns.Glow.getMatchingButtonRects then
		entry.cachedRects = ns.Glow.getMatchingButtonRects(eff, latestResolvedGlows and latestResolvedGlows[entry.id])
	elseif not wantGlow then
		entry.cachedRects = nil
	end

	if inCombat and not allowCombatAttach then
		pendingApply = true
		return entry.nativeGlowActive == true
	end
	if (not appBar) or (not wantGlow) then
		hideEntryGlows(entry)
		return false
	end

	local rects = entry.cachedRects
	if (not rects or #rects == 0) and ns.Glow and ns.Glow.getMatchingButtonRects then
		rects = ns.Glow.getMatchingButtonRects(eff, latestResolvedGlows and latestResolvedGlows[entry.id])
		entry.cachedRects = rects
	end
	if not rects or #rects == 0 then
		hideEntryGlows(entry)
		return false
	end

	-- Note: gf is our own Frame, parented to our own appBar and anchored strictly to UIParent using read-only screen
	-- coordinates (NEVER touches protected Blizzard buttons!). Whether a fight lets it be moved, seatGlowFrame finds out.
	local style = (settings and settings.glowStyle) or "ants"
	local allowPips = (not settings) or (settings.glowPips ~= false)
	local shownCount = 0
	for i = 1, #rects do
		local rect = rects[i]
		if not (rect.alpha and rect.alpha < 0.05) then
			shownCount = shownCount + 1
			local made, gf = pcall(ensureNativeGlowFrame, entry, appBar, shownCount) -- (a held button may take no new frame)
			local slotIdx = rect.slotIdx or 1
			local total = rect.total or 1
			local col = rect.distinctColor or eff.color
			local baseLevel = rect.level or 4
			-- Highest-priority proc sits cleanly on top of lower-priority borders (zero additive blowout!)
			local borderLevel = math.min(8980, baseLevel + 18 - math.min(6, slotIdx) * 2)
			local pipLevel = math.min(9000, baseLevel + 24)
			local showPip = allowPips and total >= 2 and slotIdx <= 4
			local strata = rect.strata or "MEDIUM"

			if not (made and seatGlowFrame(gf, rect, strata, borderLevel)) then
				hideEntryGlows(entry)
				return false
			end
			if not isLocked(gf) then
				styleNativeGlowFrame(gf, style, col, rect.bw, rect.bh, slotIdx, showPip, strata, pipLevel)
			end
		end
	end
	if type(entry.glowFrames) == "table" then
		for i = shownCount + 1, #entry.glowFrames do
			hideGlowFrame(entry.glowFrames[i])
		end
	end

	-- Only claim nativeGlowActive if at least one visible rect bound AND appBar is actually active/visible!
	local appReady = (entry.btnA and entry.btnA._sfAppBound == true) or ((tonumber(eff.minStacks) or 0) < 2)
	entry.nativeGlowActive = (shownCount > 0) and appReady
	entry.nativeGlowCount = shownCount
	return entry.nativeGlowActive
end

local function wantTimerOnSecondary(eff, outer)
	-- Alternate BOTH-pair countdown sides across concentric rings (Layer 1 = LEFT, Layer 2 = RIGHT)
	-- while keeping splitByStacks rules (e.g. Fingers of Frost) on btnA (LEFT) so the timer stays visible at 1 stack.
	return eff.position == "BOTH" and (not eff.splitByStacks) and (outer > 0.25 and outer < 0.85)
end

local function configureButtonVisuals(btn, entry, isSecondary, eff, side, outerOffset, settings, showTimerText, minApps, showSpentGhost, showOverlayVisual)
	if not btn then return end
	local pi = btn.pulsableItem
	local appBar = pi and pi.applicationBar
	if not appBar then return end

	local isHoriz = (side == "TOP" or side == "BOTTOM")
	-- A frame with the buff's icon in it has a place and a size of its own, and does not drain: it is a thing, not a glow
	local upright = ns.isIconFrame(eff.art, side)
	local ownX, ownY, ownSize
	if upright then ownX, ownY, ownSize = P.ownPlace(settings, entry.id, side, ns.Core.ownRank(entry.id)) end
	local scale, grow = P.overlaySize(settings, ownSize)
	local alpha = settings.overlayAlpha or 0.92
	-- Never drain untimed buffs (noTimer=true) or icon-frame overlays, otherwise an empty 0-height durationBar masks customTexture invisible!
	local useDrain = settings.overlayDrain ~= false and (not upright) and (eff.noTimer ~= true)
	local visOverlay = (showOverlayVisual ~= false)
	local showTimer = visOverlay and showTimerText and (settings.showTimer ~= false) and (eff.noTimer ~= true)

	local shortSide = math.floor(118 * scale + 0.5)
	local longSide = math.floor(236 * scale + 0.5)
	local w = isHoriz and longSide or shortSide
	local h = isHoriz and shortSide or longSide
	local outerPx = math.floor((outerOffset or 0) * shortSide + 0.5)

	if not inLockdown() then
		local parent = btn:GetParent() or anchor
		btn:ClearAllPoints()
		btn:SetSize(w, h)
		if upright then
			btn:SetPoint("CENTER", parent, "CENTER", ownX - (settings.overlayOffsetX or 0), ownY - (settings.overlayOffsetY or 0))
		elseif side == "LEFT" then
			btn:SetPoint("RIGHT", parent, "LEFT", -outerPx, 0)
		elseif side == "RIGHT" then
			btn:SetPoint("LEFT", parent, "RIGHT", outerPx, 0)
		elseif side == "TOP" then
			btn:SetPoint("BOTTOM", parent, "TOP", 0, outerPx)
		else
			btn:SetPoint("TOP", parent, "BOTTOM", 0, -outerPx)
		end
	else
		pendingApply = true
	end

	local texPath = texForArt(eff.art, side)
	local u0, u1 = (side == "RIGHT") and 1 or 0, (side == "RIGHT") and 0 or 1
	local flipped = side == "BOTTOM" and not upright
	local v0, v1 = flipped and 1 or 0, flipped and 0 or 1

	local ctex = appBar.customTexture
	local gtex = appBar.ghostTexture
	local sghost = pi.spentGhost
	if ctex then
		ctex:SetTexture(texPath)
		ctex:SetTexCoord(u0, u1, v0, v1)
		ctex:SetVertexColor(1, 1, 1, visOverlay and alpha or 0)
		ctex:SetShown(visOverlay)
	end
	local buffIcon = appBar.buffIcon
	if buffIcon then
		if upright then
			buffIcon:SetTexture(ns.Core.getRuleIcon(eff))
			ns.placeBuffIcon(buffIcon, appBar, w)
			buffIcon:SetAlpha(alpha)
		end
		buffIcon:SetShown(upright and visOverlay)
	end
	if sghost then
		if visOverlay and showSpentGhost then
			-- Sits outside applicationBar: when stacks drop 2 -> 1, Blizzard hides applicationBar
			-- and reveals this faded/desaturated silhouette until the last stack is spent!
			sghost:SetTexture(texPath)
			sghost:SetTexCoord(u0, u1, v0, v1)
			if sghost.SetDesaturated then sghost:SetDesaturated(true) end
			sghost:SetVertexColor(0.78, 0.88, 1.0, alpha * 0.34)
			sghost:Show()
		else
			sghost:Hide()
		end
	end
	if gtex then
		gtex:SetTexture(texPath)
		gtex:SetTexCoord(u0, u1, v0, v1)
		local showInnerGhost = visOverlay and useDrain and (not showSpentGhost)
		gtex:SetVertexColor(1, 1, 1, showInnerGhost and (alpha * 0.22) or 0)
		gtex:SetShown(showInnerGhost)
	end

	-- Duration StatusBar + MaskTexture real-time drain (attach ONLY once durationBar is bound; track per-btn to survive slot pooling!)
	local durBar = appBar.durationBar
	local mask = appBar.durationMask
	if durBar then
		if durBar.SetOrientation then durBar:SetOrientation(isHoriz and "HORIZONTAL" or "VERTICAL") end
		if durBar.SetFillStyle and Enum and Enum.StatusBarFillStyle then
			local style = isHoriz and (Enum.StatusBarFillStyle.Center or Enum.StatusBarFillStyle.Standard)
				or Enum.StatusBarFillStyle.Standard
			pcall(durBar.SetFillStyle, durBar, style)
		end
	end

	-- Stack threshold via native ApplicationBar:
	-- CRITICAL: Non-stack-gated slots (apps < 2, incl. Fingers of Frost Left wing & Frost Nova) use a visible-by-default
	-- XML template and NEVER call SetApplicationBar, so 0-application / 1-charge auras and lazy mid-combat target debuffs
	-- can NEVER be hidden by Blizzard's ApplicationBar logic! Only thresholds >= 2 (FoF 2nd stack Right wing, Maelstrom 5,
	-- Unsealed Wrath 3) use SpellForeverStackSlot*Template + StandardNoRangeFill + SetApplicationBar(min=apps, max=apps).
	local apps = tonumber(minApps) or 0
	if apps < 2 then apps = 0 end
	if not inLockdown() then
		if not btn._sfDurationBound then
			if durBar and btn.SetDurationBar then
				local dir = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime) or 1
				pcall(btn.SetDurationBar, btn, durBar, { direction = dir })
			end
			btn._sfDurationBound = true
		end
		local dTextBind = appBar.durationText
		if showTimer and dTextBind and (not btn._sfTimerBound) and btn.SetDurationText then
			local fmt = ensureFormatter()
			if fmt then
				pcall(btn.SetDurationText, btn, dTextBind, { textFormatter = fmt })
			else
				pcall(btn.SetDurationText, btn, dTextBind)
			end
			btn._sfTimerBound = true
		end
		if apps >= 2 then
			if appBar.SetFillStyle and Enum and Enum.StatusBarFillStyle and Enum.StatusBarFillStyle.StandardNoRangeFill then
				pcall(appBar.SetFillStyle, appBar, Enum.StatusBarFillStyle.StandardNoRangeFill)
			end
			if btn.SetApplicationBar then
				pcall(btn.SetApplicationBar, btn, appBar, { minApplications = apps, maxApplications = apps })
			end
			btn._sfStackGated = true
			btn._sfAppBound = true
		elseif btn._sfStackGated then
			-- Slot previously had a >=2 stack threshold; reset cleanly to always-shown.
			if appBar.SetFillStyle and Enum and Enum.StatusBarFillStyle and Enum.StatusBarFillStyle.Standard then
				pcall(appBar.SetFillStyle, appBar, Enum.StatusBarFillStyle.Standard)
			end
			if btn.SetApplicationBar then
				pcall(btn.SetApplicationBar, btn, appBar, { minApplications = 0, maxApplications = 1 })
			end
			if appBar.Show then pcall(appBar.Show, appBar) end
			btn._sfStackGated = false
			btn._sfAppBound = true
		else
			if appBar.Show then pcall(appBar.Show, appBar) end
			btn._sfAppBound = true
		end
	else
		pendingApply = true
		if apps == 0 and appBar.Show then
			pcall(appBar.Show, appBar)
		end
	end

	-- Attach/detach durationMask AFTER binding check so an unbound mid-combat 0-height durationBar NEVER clips customTexture to 0px!
	if mask and ctex then
		mask:SetTexture(isHoriz and ns.TEX.mask_h or ns.TEX.mask_v, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		if durBar and durBar.GetStatusBarTexture then
			local ok, sbTex = pcall(durBar.GetStatusBarTexture, durBar)
			if ok and sbTex then mask:SetAllPoints(sbTex) end
		end
		local canDrain = useDrain and (btn._sfDurationBound == true)
		if canDrain then
			if (not btn._sfMaskAttached) and ctex.AddMaskTexture then
				pcall(ctex.AddMaskTexture, ctex, mask)
				btn._sfMaskAttached = true
			end
			mask:Show()
		else
			if btn._sfMaskAttached and ctex.RemoveMaskTexture then
				pcall(ctex.RemoveMaskTexture, ctex, mask)
				btn._sfMaskAttached = false
			end
			mask:Hide()
		end
	end

	-- Clean single countdown text on the designated slot ONLY (crisp FRIZQT__ THICKOUTLINE + tight Timer_Pill halo; alpha=0 guarantees Blizzard internal :Show() never leaks it!)
	local dText = appBar.durationText
	local dBg = appBar.durationBg
	if dText then
		local tSize = math.max(14, math.min(40, math.floor((settings.timerSize or 22) + 0.5)))
		tSize = math.max(5, math.floor(tSize * grow + 0.5))
		if dText.SetFont then pcall(dText.SetFont, dText, "Fonts\\FRIZQT__.TTF", tSize, "THICKOUTLINE") end
		if dText.SetTextColor then pcall(dText.SetTextColor, dText, 1, 0.96, 0.78, 1) end
		if dText.SetShadowColor then pcall(dText.SetShadowColor, dText, 0, 0, 0, 1) end
		if dText.SetShadowOffset then pcall(dText.SetShadowOffset, dText, 2, -2) end
		dText:ClearAllPoints()
		if side == "TOP" then
			dText:SetPoint("BOTTOM", btn, "TOP", 0, -15 * grow)
		elseif side == "BOTTOM" then
			dText:SetPoint("TOP", btn, "BOTTOM", 0, 15 * grow)
		elseif side == "LEFT" then
			dText:SetPoint("TOP", btn, "BOTTOM", (outerOffset or 0) > 0.25 and -12 * grow or 0, 14 * grow)
		else
			dText:SetPoint("TOP", btn, "BOTTOM", (outerOffset or 0) > 0.25 and 12 * grow or 0, 14 * grow)
		end
		dText:SetAlpha(showTimer and 1 or 0)
		dText:SetShown(showTimer)
	end
	if dBg and dText then
		dBg:ClearAllPoints()
		dBg:SetPoint("TOPLEFT", dText, "TOPLEFT", -10 * grow, 4 * grow)
		dBg:SetPoint("BOTTOMRIGHT", dText, "BOTTOMRIGHT", 10 * grow, -4 * grow)
		local showBg = showTimer and (eff.noTimer ~= true)
		dBg:SetAlpha(showBg and 0.80 or 0)
		dBg:SetShown(showBg)
	end
end

local function initSlotFrame(btn, entry, isSecondary)
	if not btn then return end
	if not inLockdown() and btn.EnableMouse then pcall(btn.EnableMouse, btn, false) end
	if btn.GetIcon then
		local ok, ic = pcall(btn.GetIcon, btn)
		if ok and ic and ic.Hide then ic:Hide() end
	end

	local pi = btn.pulsableItem
	local appBar = pi and pi.applicationBar
	if not appBar then return end

	local durBar = appBar.durationBar
	local mask = appBar.durationMask
	local ctex = appBar.customTexture
	if durBar and mask and ctex then
		if durBar.GetStatusBarTexture then
			local ok, sbTex = pcall(durBar.GetStatusBarTexture, durBar)
			if ok and sbTex then mask:SetAllPoints(sbTex) end
		end
		if not inLockdown() and btn.SetDurationBar then
			local dir = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime) or 1
			pcall(btn.SetDurationBar, btn, durBar, { direction = dir })
			btn._sfDurationBound = true
		else
			-- Leave mask detached until out-of-combat SetDurationBar binds it so a 0-height bar never hides customTexture!
			mask:Hide()
			pendingApply = true
		end
	end

	-- Hide duration text until configureButtonVisuals binds and enables it on the designated slot!
	local dText = appBar.durationText
	if dText then
		dText:SetAlpha(0)
		dText:Hide()
		if appBar.durationBg then
			appBar.durationBg:SetAlpha(0)
			appBar.durationBg:Hide()
		end
	end

	if ctex and ctex.pulse and ctex.pulse.Play then
		pcall(ctex.pulse.Play, ctex.pulse)
	end

	if isSecondary then
		entry.btnB = btn
	else
		entry.btnA = btn
	end

	-- Configure immediately in case Blizzard lazily initialized or recycled this pooled frame!
	if entry.raw and latestSettings then
		local eff = P.effectiveRule(entry.raw, latestSettings.rules and latestSettings.rules[entry.id])
		local wantOverlay = computeWantOverlay(eff, latestSettings)
		local wantGlow = computeWantGlow(eff, latestSettings)
		local outer = eff.outerOffset or entry.autoOuter or 0
		local timerOnB = wantTimerOnSecondary(eff, outer) -- (the second button is made after the first one)
		if isSecondary then
			local appsB = (eff.position == "BOTH" and eff.splitByStacks) and 2 or (eff.minStacks or 0)
			local showGhost = wantOverlay and eff.position == "BOTH" and eff.splitByStacks == true
			configureButtonVisuals(btn, entry, true, eff, "RIGHT", outer, latestSettings, timerOnB, appsB, showGhost, wantOverlay)
		else
			local sideA = (eff.position == "BOTH" or eff.position == "NONE") and "LEFT" or eff.position
			-- Primary slot A uses appsA = 0 for splitByStacks (1-charge or 0-application cast-flight aura stays lit!)
			local appsA = (eff.position == "BOTH" and eff.splitByStacks) and 0 or (eff.minStacks or 0)
			configureButtonVisuals(btn, entry, false, eff, sideA, outer, latestSettings, not timerOnB, appsA, false, wantOverlay)
			-- Allow attaching our non-secure glow frame onto our own non-secure appBar even if Blizzard lazily instantiated
			-- this slot mid-combat (e.g. first Frost Nova / Frostbite cast on a target after login/reload!).
			syncEntryGlows(entry, eff, latestSettings, wantGlow, true, entry.cachedRects ~= nil)
		end
	end
end

local function clientKnowsSpellId(id)
	if C_Spell and C_Spell.GetSpellName then
		local ok, name = pcall(C_Spell.GetSpellName, id)
		return ok and (not (ns.isSecret and ns.isSecret(name))) and type(name) == "string" and name ~= ""
	end
	if GetSpellInfo then
		local ok, name = pcall(GetSpellInfo, id)
		return ok and (not (ns.isSecret and ns.isSecret(name))) and type(name) == "string" and name ~= ""
	end
	return true
end

local function buildIncludeSpellIDs(rule)
	if type(rule.spellIds) ~= "table" or #rule.spellIds == 0 then return nil end
	local valid, all = {}, {}
	local validCount, allCount = 0, 0
	for _, id in ipairs(rule.spellIds) do
		if type(id) == "number" and id > 0 then
			all[id] = true
			allCount = allCount + 1
			if clientKnowsSpellId(id) then
				valid[id] = true
				validCount = validCount + 1
			end
		end
	end
	if validCount > 0 then return valid end
	return allCount > 0 and all or nil
end

local function templateForSlot(side, isStackGated)
	if isStackGated then
		if side == "RIGHT" then return "SpellForeverStackSlotRightTemplate" end
		if side == "TOP" then return "SpellForeverStackSlotTopTemplate" end
		if side == "BOTTOM" then return "SpellForeverStackSlotBottomTemplate" end
		return "SpellForeverStackSlotTemplate"
	end
	if side == "RIGHT" then return "SpellForeverAuraSlotRightTemplate" end
	if side == "TOP" then return "SpellForeverAuraSlotTopTemplate" end
	if side == "BOTTOM" then return "SpellForeverAuraSlotBottomTemplate" end
	return "SpellForeverAuraSlotTemplate"
end

local function addSlot(container, slotKey, filter, includeIds, entry, isSecondary, templateName)
	local opts = {
		templateNames = { templateName or "SpellForeverAuraSlotTemplate" },
		initializeFrame = function(auraButton)
			initSlotFrame(auraButton, entry, isSecondary)
		end,
		sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.ExpirationOnly,
		sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Reverse,
		candidateFilters = {
			includeSpellIDs = includeIds,
		},
	}
	local ok, btn = pcall(container.AddAuraSlot, container, slotKey, filter, opts)
	if not ok then return false end
	if type(btn) == "table" then
		if isSecondary then entry.btnB = btn else entry.btnA = btn end
	end
	return true
end

local function updateContainerAlpha()
	if not anchor then return end
	if paused or latestSettings.enabled == false or (latestSettings.overlayEnabled == false and latestSettings.glowEnabled == false) then
		anchor:SetAlpha(0)
	elseif latestSettings.combatOnly and not inCombatNow then
		anchor:SetAlpha(0)
	else
		anchor:SetAlpha(1)
	end
	if targetWrap then
		targetWrap:SetAlpha(targetValidHostile and 1 or 0)
	end
end

local function applyEntry(entry, settings, skipRectRefresh)
	local eff = P.effectiveRule(entry.raw, settings.rules and settings.rules[entry.id])
	local wantOverlay = computeWantOverlay(eff, settings)
	local wantGlow = computeWantGlow(eff, settings)
	-- Held buttons keep the looks they have. Their slots are switched all the same: that is asked of the container.
	local held = buttonsHeld()
	if held then
		pendingVisuals = true
		if not wantGlow then hideEntryGlows(entry) end
	else
		syncEntryGlows(entry, eff, settings, wantGlow, false, skipRectRefresh)
	end

	local c = entry.container
	local pos = eff.position
	local outer = eff.outerOffset or entry.autoOuter or 0
	local baseApps = eff.minStacks or 0

	local onA, sideA, appsA = false, "LEFT", baseApps
	local onB, sideB, appsB = false, "RIGHT", baseApps

	if wantOverlay then
		if pos == "BOTH" then
			onA, sideA = true, "LEFT"
			onB, sideB = true, "RIGHT"
			if eff.splitByStacks then
				appsA = 0
				appsB = 2
			end
		elseif pos == "LEFT" or pos == "RIGHT" or pos == "TOP" or pos == "BOTTOM" then
			onA, sideA = true, pos
		end
	elseif wantGlow then
		-- Glow Only mode (or Show Overlays unchecked): keep slot A enabled for native action bar glows (also prevents lazy btnA deadlock)!
		-- With no button for it on the bars too: a form change in a fight can bring one, and then a slot cannot be switched on.
		onA = true
		sideA = (pos == "LEFT" or pos == "RIGHT" or pos == "TOP" or pos == "BOTTOM") and pos or "LEFT"
		if pos == "BOTH" and eff.splitByStacks then appsA = 0 end
	end

	local spentGhostB = (wantOverlay and pos == "BOTH" and eff.splitByStacks == true)
	local timerOnB = (entry.btnB ~= nil) and wantTimerOnSecondary(eff, outer)
	if entry.btnA and not held then
		configureButtonVisuals(entry.btnA, entry, false, eff, sideA, outer, settings, not timerOnB, appsA, false, wantOverlay)
	end
	if entry.btnB and not held then
		configureButtonVisuals(entry.btnB, entry, true, eff, sideB, outer, settings, timerOnB, appsB, spentGhostB, wantOverlay)
	end

	if not inLockdown() and c and c.SetAuraSlotEnabled then
		pcall(c.SetAuraSlotEnabled, c, entry.keyA, onA)
		pcall(c.SetAuraSlotEnabled, c, entry.keyB, onB)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Public API

function AuraEngine.init()
	if initialized then return active end
	if inLockdown() then return false end
	initialized = true

	-- Only activate on WoW Forever 1.60 / Retail Midnight 12.x where Blizzard_AuraContainer exists.
	if not (C_Secrets and C_Secrets.GetSpellAuraSecrecy) then
		active = false
		return false
	end
	if not loadAuraContainerAddon() then
		active = false
		return false
	end

	anchor = CreateFrame("Frame", "SpellForeverAuraRoot", UIParent)
	anchor:SetSize(184, 192)
	anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	anchor:SetFrameStrata("MEDIUM")
	anchor:EnableMouse(false)

	targetWrap = CreateFrame("Frame", "SpellForeverTargetAuraWrap", anchor)
	targetWrap:SetAllPoints(anchor)
	targetWrap:EnableMouse(false)
	targetValidHostile = (UnitExists and UnitExists("target")
		and UnitCanAttack and UnitCanAttack("player", "target")
		and (not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("target")))) and true or false
	targetWrap:SetAlpha(targetValidHostile and 1 or 0)

	playerContainer = createContainer("SpellForeverPlayerAuraContainer", "player", anchor)
	targetContainer = createContainer("SpellForeverTargetAuraContainer", "target", targetWrap)
	if not (playerContainer and targetContainer) then
		anchor:Hide()
		active = false
		initialized = not buttonsHeld() -- (refused only for now, maybe: Core asks again)
		return false
	end

	active = true
	return true
end

function AuraEngine.isActive()
	return active == true
end

function AuraEngine.handlesRule(ruleId, spellId)
	if not active then return false end
	local entry = entries[ruleId]
	if not entry then return false end
	if spellId and entry.watchedSpellIds and not entry.watchedSpellIds[spellId] then
		return false
	end
	return true
end

function AuraEngine.getWatchedSpellIds(ruleId)
	local entry = entries[ruleId]
	return entry and entry.watchedSpellIds or nil
end

function AuraEngine.handlesGlow(ruleId)
	if not active or paused then return false end
	local entry = entries[ruleId]
	return entry ~= nil and entry.nativeGlowActive == true
end

function AuraEngine.setResolvedGlowNames(resolvedGlowMap)
	if type(resolvedGlowMap) == "table" then
		latestResolvedGlows = resolvedGlowMap
	end
end

function AuraEngine.syncButtonGlows(settings, resolvedGlowMap)
	if settings then latestSettings = settings end
	if type(resolvedGlowMap) == "table" then latestResolvedGlows = resolvedGlowMap end
	if not active then return end
	-- In a fight too: a form, stance or page change puts other spells on the buttons. No aura slot is touched here.
	if inLockdown() then pendingApply = true elseif buttonsHeld() then pendingVisuals = true end
	rebuildGlowSlotAssignments(latestSettings)
	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then
			local eff = P.effectiveRule(entry.raw, latestSettings.rules and latestSettings.rules[entry.id])
			syncEntryGlows(entry, eff, latestSettings, computeWantGlow(eff, latestSettings), true, true)
		end
	end
	updateContainerAlpha()
end

function AuraEngine.getNativeGlowCount()
	local n = 0
	for _, entry in pairs(entries) do
		if entry.nativeGlowActive and entry.nativeGlowCount then
			n = n + entry.nativeGlowCount
		end
	end
	return n
end

function AuraEngine.registerRule(rule, settings, autoOuter)
	if not active or type(rule) ~= "table" or not rule.id then return false end
	if entries[rule.id] then return true end
	if rule.trigger ~= "buff" and rule.trigger ~= "debuff" and rule.trigger ~= "target_debuff" then
		return false
	end

	local includeIds = buildIncludeSpellIDs(rule)
	if not includeIds then return false end

	if inLockdown() then
		pendingRegs[rule.id] = { rule = rule, settings = settings, autoOuter = autoOuter }
		return false
	end

	local container = (rule.trigger == "target_debuff") and targetContainer or playerContainer
	local filter = (rule.trigger == "buff") and "HELPFUL" or "HARMFUL"
	if rule.trigger == "target_debuff" and rule.mineOnly then
		filter = "HARMFUL|PLAYER"
	end
	local keyA = "sf_" .. rule.id .. "_A"
	local keyB = "sf_" .. rule.id .. "_B"

	local entry = {
		id = rule.id,
		raw = rule,
		container = container,
		filter = filter,
		keyA = keyA,
		keyB = keyB,
		autoOuter = autoOuter or 0,
		watchedSpellIds = includeIds,
	}

	local cfg = settings or latestSettings
	local eff = P.effectiveRule(rule, cfg and cfg.rules and cfg.rules[rule.id])
	local pos = eff.position
	local sideA = (pos == "BOTH" or pos == "NONE") and "LEFT" or pos
	local appsA = (pos == "BOTH" and eff.splitByStacks) and 0 or (eff.minStacks or 0)
	local appsB = eff.splitByStacks and 2 or (eff.minStacks or 0)
	local tplA = templateForSlot(sideA, appsA >= 2)
	local tplB = templateForSlot("RIGHT", appsB >= 2)

	local okA = addSlot(container, keyA, filter, includeIds, entry, false, tplA)
	if not okA then return false end
	local okB = addSlot(container, keyB, filter, includeIds, entry, true, tplB)

	entries[rule.id] = entry
	entryOrder[#entryOrder + 1] = rule.id
	if not okB then entry.btnB = nil end
	applyEntry(entry, cfg)
	return true
end

-- How far out a rule's picture stands: the first one on the sides (and at the top or bottom) is next to the character,
-- later ones further out. `counts`: how many are there already.
local function nextOuter(r, eff, counts)
	if r.outerOffset ~= nil then return r.outerOffset end
	if not eff.enabled or eff.position == "NONE" or ns.isIconFrame(eff.art, eff.position) then return 0 end
	if eff.position == "TOP" or eff.position == "BOTTOM" then
		counts.horiz = (counts.horiz or 0) + 1
		return (counts.horiz == 1) and 0 or 0.48
	end
	counts.side = (counts.side or 0) + 1
	return (counts.side == 1) and 0 or (counts.side == 2 and 0.56 or 1.08)
end

function AuraEngine.registerClassRules(playerClass, customRules, settings)
	if not active then return end
	latestSettings = settings or latestSettings
	local counts = {}

	local function registerOne(r)
		if r.trigger ~= "buff" and r.trigger ~= "debuff" and r.trigger ~= "target_debuff" then return end
		local eff = P.effectiveRule(r, latestSettings.rules and latestSettings.rules[r.id])
		AuraEngine.registerRule(r, latestSettings, nextOuter(r, eff, counts))
	end

	for _, r in ipairs(ns.RULES) do
		if r.class == playerClass or r.class == "ALL" then
			registerOne(r)
		end
	end
	if type(customRules) == "table" then
		for _, r in ipairs(customRules) do
			if r.class == playerClass or r.class == "ALL" or not r.class then
				registerOne(r)
			end
		end
	end
end

function AuraEngine.removeRule(ruleId)
	pendingRegs[ruleId] = nil
	local entry = entries[ruleId]
	if not entry then return end
	if inLockdown() then
		pendingRemovals[ruleId] = true
		return
	end
	if entry.container and entry.container.SetAuraSlotEnabled then
		pcall(entry.container.SetAuraSlotEnabled, entry.container, entry.keyA, false)
		pcall(entry.container.SetAuraSlotEnabled, entry.container, entry.keyB, false)
	end
	if entry.container and entry.container.RemoveAuraSlot then
		pcall(entry.container.RemoveAuraSlot, entry.container, entry.keyA)
		pcall(entry.container.RemoveAuraSlot, entry.container, entry.keyB)
	end
	hideEntryGlows(entry)
	entries[ruleId] = nil
	for i = #entryOrder, 1, -1 do
		if entryOrder[i] == ruleId then table.remove(entryOrder, i) end
	end
end

function AuraEngine.applySettings(settings)
	if not active then return end
	latestSettings = settings or latestSettings
	updateContainerAlpha()

	if inLockdown() then
		pendingApply = true
		return
	end

	local ox = latestSettings.overlayOffsetX or 0
	local oy = latestSettings.overlayOffsetY or 0
	local _, _, spread = P.overlaySize(latestSettings)

	anchor:ClearAllPoints()
	anchor:SetPoint("CENTER", UIParent, "CENTER", ox, oy)
	anchor:SetSize(math.floor(spread * 1.44 + 0.5), math.floor(spread * 1.50 + 0.5))

	-- Precompute priority-ordered multi-proc button slots & distinct colors across all rules
	rebuildGlowSlotAssignments(latestSettings)

	-- A rule that was moved to another side stands where it would after a reload
	local counts = {}
	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then
			local eff = P.effectiveRule(entry.raw, latestSettings.rules and latestSettings.rules[id])
			entry.autoOuter = nextOuter(entry.raw, eff, counts)
			applyEntry(entry, latestSettings, true)
		end
	end

	updateContainerAlpha()
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			if inLockdown() then
				pendingApply = true
				return
			end
			if playerContainer and playerContainer.UpdateAllAuras then pcall(playerContainer.UpdateAllAuras, playerContainer) end
			if targetContainer and targetContainer.UpdateAllAuras then pcall(targetContainer.UpdateAllAuras, targetContainer) end
		end)
	end
end

function AuraEngine.onTargetChanged(isValidHostileAlive, force)
	local nextValid = isValidHostileAlive and true or false
	local changed = (nextValid ~= targetValidHostile)
	targetValidHostile = nextValid
	if not active then return end
	updateContainerAlpha()
	if not (changed or force) then return end
	if not inLockdown() then
		if targetContainer and targetContainer.UpdateAllAuras then
			pcall(targetContainer.UpdateAllAuras, targetContainer)
		end
	else
		pendingTargetRefresh = true
	end
end

function AuraEngine.flushPending()
	if not active or inLockdown() then return end
	for rid in pairs(pendingRemovals) do
		pendingRemovals[rid] = nil
		AuraEngine.removeRule(rid)
	end
	for rid, spec in pairs(pendingRegs) do
		pendingRegs[rid] = nil
		AuraEngine.registerRule(spec.rule, spec.settings, spec.autoOuter)
	end
	if pendingApply or (pendingVisuals and not buttonsHeld()) then
		pendingApply, pendingVisuals = false, false
		AuraEngine.applySettings(latestSettings)
	elseif pendingTargetRefresh then
		pendingTargetRefresh = false
		if targetContainer and targetContainer.UpdateAllAuras then
			pcall(targetContainer.UpdateAllAuras, targetContainer)
		end
	end
end

function AuraEngine.setPaused(isPaused)
	if not active then return end
	local p = isPaused and true or false
	if paused == p then return end
	paused = p
	-- Safe alpha toggle works identically inside and outside combat without mutating Blizzard slots!
	updateContainerAlpha()
end

function AuraEngine.setCombatState(inCombat)
	inCombatNow = inCombat and true or false
	if active then
		updateContainerAlpha()
		if not inCombatNow then
			AuraEngine.flushPending()
		end
	end
end

function AuraEngine.getRegisteredCount()
	local n = 0
	for _ in pairs(entries) do n = n + 1 end
	return n
end

function AuraEngine.getDebugInfo(ruleId)
	if not active then return "inactive" end
	local entry = entries[ruleId]
	if not entry then return "unregistered" end
	local ids = {}
	if type(entry.watchedSpellIds) == "table" then
		for sid in pairs(entry.watchedSpellIds) do ids[#ids + 1] = tostring(sid) end
		table.sort(ids)
	end
	local function safeBool(ok, v)
		if not ok then return "E" end
		if ns.isSecret and ns.isSecret(v) then return "S" end
		return v and "1" or "0"
	end
	local function safeAlpha(ok, v)
		if not ok then return "E" end
		if ns.isSecret and ns.isSecret(v) then return "S" end
		return (type(v) == "number") and string.format("%.1f", v) or "?"
	end
	local function slotState(btn)
		if not btn then return "nil" end
		local okB, bS = pcall(btn.IsShown, btn)
		local pi = btn.pulsableItem
		local ab = pi and pi.applicationBar
		local sg = pi and pi.spentGhost
		local okA, aS = false, false
		if ab then okA, aS = pcall(ab.IsShown, ab) end
		local okG, gS = false, false
		if sg then okG, gS = pcall(sg.IsShown, sg) end
		return safeBool(okB, bS) .. "/" .. safeBool(okA, aS) .. "/" .. safeBool(okG, gS)
	end
	local okAl, al = false, 0
	if anchor then okAl, al = pcall(anchor.GetAlpha, anchor) end
	local okTAl, tal = false, 0
	if targetWrap then okTAl, tal = pcall(targetWrap.GetAlpha, targetWrap) end
	return "a=" .. safeAlpha(okAl, al)
		.. " ta=" .. safeAlpha(okTAl, tal)
		.. " ids=[" .. table.concat(ids, ",") .. "]"
		.. " A(b/a/g)=" .. slotState(entry.btnA)
		.. " B(b/a/g)=" .. slotState(entry.btnB)
end
