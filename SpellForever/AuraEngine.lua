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
local pendingRegs = {}      -- deferred registerRule calls queued during combat lockdown
local pendingRemovals = {}  -- deferred removeRule calls queued during combat lockdown
local pendingTargetRefresh = false

local function inLockdown()
	return InCombatLockdown and InCombatLockdown() or false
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
	if not (region and region.CreateAnimationGroup) then return nil end
	local ok, ag = pcall(region.CreateAnimationGroup, region)
	if not (ok and ag and ag.CreateAnimation) then return nil end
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
	return ag
end

local function ensureNativeGlowFrame(entry, appBar, idx)
	if not entry.glowFrames then entry.glowFrames = {} end
	local gf = entry.glowFrames[idx]
	if gf then
		if gf.GetParent and gf:GetParent() ~= appBar then
			-- Pooled slot frame was recycled by Blizzard -> reparent & reuse existing frame/animations (zero leaks!)
			pcall(gf.SetParent, gf, appBar)
		end
		return gf
	end

	-- Child of our own non-secure applicationBar (NEVER parented to Blizzard's protected ActionButton!)
	-- Anchored strictly to UIParent screen coordinates; Blizzard C++ AuraContainer shows/hides appBar
	-- automatically whenever the secret combat aura (e.g. Frost Nova / Frostbite / Fingers of Frost) is active!
	gf = CreateFrame("Frame", nil, appBar)
	gf:EnableMouse(false)
	gf:SetSize(48, 48)

	-- Radiant ADD glow border: crisp single glow on 1 proc, visibly thicker/brighter when 2 procs (e.g. FoF + Frost Nova) stack!
	local ants = gf:CreateTexture(nil, "OVERLAY")
	ants:SetAllPoints(gf)
	ants:SetTexture(ns.TEX and ns.TEX.glow_ants or WHITE8)
	ants:SetBlendMode("ADD")
	addAlphaPulse(ants, 0.72, 1.0, 0.95, 0)
	gf.ants = ants

	-- Soft inner halo bloom (gives the lush glowing aura around the button rim!)
	local bloom = gf:CreateTexture(nil, "ARTWORK")
	bloom:SetPoint("TOPLEFT", gf, "TOPLEFT", 4, -4)
	bloom:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -4, 4)
	bloom:SetTexture(ns.TEX and ns.TEX.glow_ants or WHITE8)
	bloom:SetBlendMode("ADD")
	addAlphaPulse(bloom, 0.24, 0.44, 0.95, 0)
	gf.bloom = bloom

	gf.edges = {}
	local tTop = gf:CreateTexture(nil, "OVERLAY")
	tTop:SetTexture(WHITE8)
	tTop:SetPoint("TOPLEFT", gf, "TOPLEFT", 5, -5)
	tTop:SetPoint("TOPRIGHT", gf, "TOPRIGHT", -5, -5)
	tTop:SetHeight(2)
	addAlphaPulse(tTop, 0.45, 1.0, 0.85, 0)
	gf.edges[1] = tTop

	local tBot = gf:CreateTexture(nil, "OVERLAY")
	tBot:SetTexture(WHITE8)
	tBot:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 5, 5)
	tBot:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -5, 5)
	tBot:SetHeight(2)
	addAlphaPulse(tBot, 0.45, 1.0, 0.85, 0.42)
	gf.edges[2] = tBot

	local tLeft = gf:CreateTexture(nil, "OVERLAY")
	tLeft:SetTexture(WHITE8)
	tLeft:SetPoint("TOPLEFT", gf, "TOPLEFT", 5, -5)
	tLeft:SetPoint("BOTTOMLEFT", gf, "BOTTOMLEFT", 5, 5)
	tLeft:SetWidth(2)
	addAlphaPulse(tLeft, 0.45, 1.0, 0.85, 0.21)
	gf.edges[3] = tLeft

	local tRight = gf:CreateTexture(nil, "OVERLAY")
	tRight:SetTexture(WHITE8)
	tRight:SetPoint("TOPRIGHT", gf, "TOPRIGHT", -5, -5)
	tRight:SetPoint("BOTTOMRIGHT", gf, "BOTTOMRIGHT", -5, 5)
	tRight:SetWidth(2)
	addAlphaPulse(tRight, 0.45, 1.0, 0.85, 0.63)
	gf.edges[4] = tRight

	local corners = {
		{ "TOPLEFT", 5, -5, 0.00 },
		{ "TOPRIGHT", -5, -5, 0.25 },
		{ "BOTTOMRIGHT", -5, 5, 0.50 },
		{ "BOTTOMLEFT", 5, 5, 0.75 },
	}
	gf.sparks = {}
	for i = 1, 4 do
		local c = corners[i]
		local sp = gf:CreateTexture(nil, "OVERLAY")
		sp:SetTexture(ns.TEX and ns.TEX.glow_spark or WHITE8)
		sp:SetBlendMode("ADD")
		sp:SetSize(13, 13)
		sp:SetPoint("CENTER", gf, c[1], c[2], c[3])
		addAlphaPulse(sp, 0.35, 0.98, 0.90, c[4])
		gf.sparks[i] = sp
	end

	gf:Hide()
	entry.glowFrames[idx] = gf
	return gf
end

local function styleNativeGlowFrame(gf, style, color)
	local c = color or { 0.45, 0.88, 1.00 }
	local r, g, b = c[1] or 1, c[2] or 0.8, c[3] or 0.2
	local showAnts = (style == "ants" or style == "pulse")
	local showEdges = (style == "pixel" or style == "sparkle")
	local showSparks = (style == "sparkle" or style == "ants")

	if showAnts then
		gf.ants:SetVertexColor(r, g, b, 0.92)
		gf.bloom:SetVertexColor(r, g, b, 0.36)
		gf.ants:Show()
		gf.bloom:Show()
	else
		gf.ants:Hide()
		gf.bloom:Hide()
	end
	for i = 1, 4 do
		if showEdges then
			gf.edges[i]:SetVertexColor(r, g, b, style == "sparkle" and 0.50 or 0.95)
			gf.edges[i]:Show()
		else
			gf.edges[i]:Hide()
		end
	end
	for i = 1, 4 do
		if showSparks then
			if style == "sparkle" then
				gf.sparks[i]:SetSize(13, 13)
				gf.sparks[i]:SetVertexColor(r * 0.5 + 0.5, g * 0.5 + 0.5, b * 0.5 + 0.5, 0.92)
			else
				gf.sparks[i]:SetSize(12, 12)
				gf.sparks[i]:SetVertexColor(1, 0.96, 0.85, 0.86)
			end
			gf.sparks[i]:Show()
		else
			gf.sparks[i]:Hide()
		end
	end
end

local function hideEntryGlows(entry)
	entry.nativeGlowActive = false
	entry.nativeGlowCount = 0
	if type(entry.glowFrames) == "table" then
		for i = 1, #entry.glowFrames do
			entry.glowFrames[i]:Hide()
		end
	end
end

local function syncEntryGlows(entry, eff, settings, wantGlow, allowCombatAttach)
	local appBar = entry.btnA and entry.btnA.pulsableItem and entry.btnA.pulsableItem.applicationBar
	local inCombat = inLockdown()

	-- Always refresh cached button screen rects when out of combat (even if Blizzard hasn't lazily instantiated btnA yet!)
	if (not inCombat) and wantGlow and ns.Glow and ns.Glow.getMatchingButtonRects then
		entry.cachedRects = ns.Glow.getMatchingButtonRects(eff, latestResolvedGlows and latestResolvedGlows[entry.id])
	elseif not wantGlow then
		entry.cachedRects = nil
	end

	if inCombat and not allowCombatAttach then
		pendingApply = true
		return entry.nativeGlowActive == true
	end
	if (not appBar) or (not wantGlow) then
		if not inCombat then hideEntryGlows(entry) end
		return false
	end

	local rects = entry.cachedRects
	if (not rects or #rects == 0) and ns.Glow and ns.Glow.getMatchingButtonRects then
		rects = ns.Glow.getMatchingButtonRects(eff, latestResolvedGlows and latestResolvedGlows[entry.id])
		entry.cachedRects = rects
	end
	if not rects or #rects == 0 then
		if not inCombat then hideEntryGlows(entry) end
		return false
	end

	-- Note: gf is our own non-secure Frame parented to our own non-secure appBar and anchored strictly to UIParent
	-- using read-only screen coordinates (NEVER touches protected Blizzard buttons!), so attaching on lazy combat init is 100% safe!
	local style = (settings and settings.glowStyle) or "ants"
	local shownCount = 0
	for i = 1, #rects do
		local rect = rects[i]
		if not (rect.alpha and rect.alpha < 0.05) then
			shownCount = shownCount + 1
			local gf = ensureNativeGlowFrame(entry, appBar, shownCount)
			styleNativeGlowFrame(gf, style, eff.color)
			gf:ClearAllPoints()
			gf:SetPoint("CENTER", UIParent, "BOTTOMLEFT", rect.px, rect.py)
			gf:SetSize(rect.bw + 12, rect.bh + 12)
			if gf.SetFrameStrata then pcall(gf.SetFrameStrata, gf, rect.strata or "MEDIUM") end
			if gf.SetFrameLevel then pcall(gf.SetFrameLevel, gf, math.min(9000, (rect.level or 4) + 12)) end
			gf:Show()
		end
	end
	if type(entry.glowFrames) == "table" then
		for i = shownCount + 1, #entry.glowFrames do
			entry.glowFrames[i]:Hide()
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
		local timerOnB = (entry.btnB ~= nil) and wantTimerOnSecondary(eff, outer)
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
			syncEntryGlows(entry, eff, latestSettings, wantGlow, true)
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

local function applyEntry(entry, settings)
	local eff = P.effectiveRule(entry.raw, settings.rules and settings.rules[entry.id])
	local wantOverlay = computeWantOverlay(eff, settings)
	local wantGlow = computeWantGlow(eff, settings)
	local hasGlows = syncEntryGlows(entry, eff, settings, wantGlow)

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
	elseif hasGlows or (wantGlow and (not entry.btnA) and ns.Glow and ns.Glow.getMatchingButtonRects and #(ns.Glow.getMatchingButtonRects(eff, latestResolvedGlows and latestResolvedGlows[entry.id])) > 0) then
		-- Glow Only mode (or Show Overlays unchecked): keep slot A enabled for native action bar glows (also prevents lazy btnA deadlock)!
		onA = true
		sideA = (pos == "LEFT" or pos == "RIGHT" or pos == "TOP" or pos == "BOTTOM") and pos or "LEFT"
		if pos == "BOTH" and eff.splitByStacks then appsA = 0 end
	end

	local spentGhostB = (wantOverlay and pos == "BOTH" and eff.splitByStacks == true)
	local timerOnB = (entry.btnB ~= nil) and wantTimerOnSecondary(eff, outer)
	if entry.btnA then
		configureButtonVisuals(entry.btnA, entry, false, eff, sideA, outer, settings, not timerOnB, appsA, false, wantOverlay)
	end
	if entry.btnB then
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
	if inLockdown() then
		pendingApply = true
		return
	end
	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then
			local eff = P.effectiveRule(entry.raw, latestSettings.rules and latestSettings.rules[entry.id])
			local wantOverlay = computeWantOverlay(eff, latestSettings)
			local wantGlow = computeWantGlow(eff, latestSettings)
			local prevHas = entry.nativeGlowActive == true
			local hasGlows = syncEntryGlows(entry, eff, latestSettings, wantGlow)
			-- Lightweight path: only toggle slot A when in Glow Only mode and glow availability actually changed
			if (not wantOverlay) and (prevHas ~= hasGlows) then
				local c = entry.container
				if c and c.SetAuraSlotEnabled then
					pcall(c.SetAuraSlotEnabled, c, entry.keyA, hasGlows)
				end
			end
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

	-- A rule that was moved to another side stands where it would after a reload
	local counts = {}
	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then
			local eff = P.effectiveRule(entry.raw, latestSettings.rules and latestSettings.rules[id])
			entry.autoOuter = nextOuter(entry.raw, eff, counts)
			applyEntry(entry, latestSettings)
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
	if pendingApply then
		pendingApply = false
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
		return (okB and bS and "1" or "0") .. "/" .. (okA and aS and "1" or "0") .. "/" .. (okG and gS and "1" or "0")
	end
	local okAl, al = false, 0
	if anchor then okAl, al = pcall(anchor.GetAlpha, anchor) end
	local okTAl, tal = false, 0
	if targetWrap then okTAl, tal = pcall(targetWrap.GetAlpha, targetWrap) end
	return "a=" .. tostring(okAl and al or "?")
		.. " ta=" .. tostring(okTAl and tal or "?")
		.. " ids=[" .. table.concat(ids, ",") .. "]"
		.. " A(b/a/g)=" .. slotState(entry.btnA)
		.. " B(b/a/g)=" .. slotState(entry.btnB)
end
