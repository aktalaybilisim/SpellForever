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
local keptWrap, keptContainer -- the buffs you keep up (rule.kept) have a container of their own: it can wait for a fight, and stands still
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
AuraEngine.buttonsHeld = buttonsHeld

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

AuraEngine.createContainer = createContainer -- (Bars.lua has one of its own)

-- The rule after the player's choices, on the side where its picture goes (Parser.sideOf)
local function ruleNow(raw, settings)
	local eff = P.effectiveRule(raw, settings and settings.rules and settings.rules[raw.againOf or raw.id])
	if raw.againOf then return setmetatable({ position = "NONE", showOverlay = false }, { __index = eff }) end -- (Data.lua, againRules)
	local position = settings and P.sideOf(settings, eff.position) or eff.position
	if position == eff.position then return eff end
	return setmetatable({ position = position }, { __index = eff })
end

-- The charges of a buff and how many it can have: "1/2", "3/5" (the last one may come as 0)
local chargeFormatters = {} -- [the most it can have] = formatter, or false
local function ensureChargeFormatter(most)
	if chargeFormatters[most] == nil then
		chargeFormatters[most] = false
		if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
			local ok, f = pcall(C_StringUtil.CreateNumericRuleFormatter)
			if ok and f and f.AddBreakpoint and pcall(f.AddBreakpoint, f, { threshold = 0, min = 1, format = "%.0f/" .. most }) then chargeFormatters[most] = f end
		end
	end
	return chargeFormatters[most]
end

-- Seconds rounded up, as the game does beside its buffs
local function newFormatter(format)
	if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
		local ok, fmt = pcall(C_StringUtil.CreateNumericRuleFormatter)
		if ok and fmt and fmt.AddBreakpoint then
			pcall(fmt.AddBreakpoint, fmt, {
				threshold = 0,
				step = 1,
				rounding = (Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Up) or 0,
				format = format,
			})
			return fmt
		end
	end
end

local function ensureFormatter()
	durationFormatter = durationFormatter or newFormatter("%.0fs")
	return durationFormatter
end

-- In an icon the number stands alone; there is no room for more than two or three digits
local iconFormatter
local function ensureIconFormatter()
	if not iconFormatter then
		iconFormatter = newFormatter("%.0f")
		if iconFormatter then
			pcall(iconFormatter.AddBreakpoint, iconFormatter, {
				threshold = 100, format = "%.0fm", components = { { div = 60, step = 1, rounding = 0 } },
			})
		end
	end
	return iconFormatter
end

-- The same, in red for the last seconds of a buff you keep up (rule.pressAgain)
local againFormatters = {}
local function ensureAgainFormatter(seconds)
	if againFormatters[seconds] == nil then
		local f = newFormatter("|cffff5a30%.0f|r")
		local ok = f and pcall(f.AddBreakpoint, f, {
			threshold = seconds, step = 1, format = "%.0f",
			rounding = (Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Up) or 0,
		}) and pcall(f.AddBreakpoint, f, { threshold = 100, format = "%.0fm", components = { { div = 60, step = 1, rounding = 0 } } })
		againFormatters[seconds] = ok and f or false
	end
	return againFormatters[seconds] or ensureIconFormatter()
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

-- The light of a frame with a buff's icon in it. Such a frame stands still: one that swells around an icon that does not
-- looks as if it trembled. Its own picture is laid over it as light instead, which comes and goes slowly, and flares up
-- once as the buff comes.
local Shine = {}
Shine.__index = Shine

local function newShine(parent, region)
	local s = setmetatable({}, Shine)
	for _, part in ipairs({ "light", "flare" }) do
		local tex = parent:CreateTexture(nil, "OVERLAY", nil, 5)
		tex:SetAllPoints(region)
		tex:SetBlendMode("ADD")
		tex:SetAlpha(0)
		s[part] = tex
	end
	s.breath = addAlphaPulse(s.light, 0, 0.50, 1.5)
	local once, a = addAlphaPulse(s.flare, 1, 0, 0.7)
	if once then
		pcall(once.Stop, once)
		pcall(once.SetLooping, once, "NONE")
		if a and a.SetSmoothing then pcall(a.SetSmoothing, a, "OUT") end
	end
	s.once = once
	return s
end

function Shine:dress(path, on, calm)
	for _, tex in ipairs({ self.light, self.flare }) do
		tex:SetTexture(path)
		tex:SetShown(on)
	end
	if calm then self.light:Hide() end
end

function Shine:flash()
	if self.once then pcall(self.once.Stop, self.once) pcall(self.once.Play, self.once) end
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
		gf.procLoop:SetVertexColor(r, g, b, gf._procLoopIsAdd and addCap or (idx >= 2 and 0.60 or 1.00))
		gf.procLoop:Show()
	else
		gf.procLoop:Hide()
	end

	if st == "pulse" then
		local sc = gf._bagAuraScale or 1.04
		gf.bagAura:SetSize(w * sc, h * sc)
		gf.bagAura:SetVertexColor(r, g, b, gf._bagAuraIsAdd and addCap or (idx >= 2 and 0.60 or 1.00))
		gf.bagAura:Show()
	else
		gf.bagAura:Hide()
	end

	if st == "sparkle" then
		local sc = gf._autoRimScale or 1.04
		gf.autoRim:SetSize(w * sc, h * sc)
		gf.autoRim:SetVertexColor(r, g, b, gf._autoRimIsAdd and (idx >= 2 and 0.22 or 0.52) or (idx >= 2 and 0.58 or 0.95))
		gf.autoRim:Show()
	else
		gf.autoRim:Hide()
	end

	if st == "brackets" then
		local sc = gf._procAltScale or 1.24
		gf.procAlt:SetSize(w * sc, h * sc)
		gf.procAlt:SetVertexColor(r, g, b, gf._procAltIsAdd and addCap or (idx >= 2 and 0.60 or 1.00))
		gf.procAlt:Show()
	else
		gf.procAlt:Hide()
	end

	if st == "pixel" then
		local sc = gf._classicAntsScale or 1.14
		gf.classicAnts:SetSize(w * sc, h * sc)
		gf.classicAnts:SetVertexColor(r, g, b, idx >= 2 and 0.60 or 1.00)
		gf.classicAnts:Show()
	else
		gf.classicAnts:Hide()
	end

	if st == "bar" then
		local sc = gf._flashScale or 1.02
		gf.flashTex:SetSize(w * sc, h * sc)
		gf.flashTex:SetVertexColor(r, g, b, gf._flashIsAdd and (idx >= 2 and 0.22 or 0.52) or (idx >= 2 and 0.58 or 0.95))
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

-- Whether a button is on the screen. A closed drawer of another addon's bar looks to us like a bar that comes with the
-- fight (the game marks both "statehidden"), so its button has a frame, which must stay dark until the drawer opens.
local function isOnScreen(btn)
	local ok, vis = pcall(btn.IsVisible, btn)
	if ok and not (ns.isSecret and ns.isSecret(vis)) and not vis then return false end
	local okA, a = pcall(btn.GetEffectiveAlpha, btn)
	return not (okA and not (ns.isSecret and ns.isSecret(a)) and type(a) == "number" and a < 0.05)
end

local function lightGlowFrame(gf, btn)
	gf._onBtn, gf._lit = btn, isOnScreen(btn)
	pcall(gf.SetAlpha, gf, gf._lit and 1 or 0)
end

-- Bars and drawers open and close without a word to us, in a fight too. Only the alpha changes here.
local buttonWatch = CreateFrame("Frame")
buttonWatch._watchesButtons = true
local sinceLook = 0
buttonWatch:SetScript("OnUpdate", function(_, elapsed)
	sinceLook = sinceLook + (elapsed or 0)
	if sinceLook < 0.1 then return end
	sinceLook = 0
	local came = false
	for _, entry in pairs(entries) do
		for _, gf in ipairs(entry.glowFrames or {}) do
			local btn = gf._onBtn
			if btn and isOnScreen(btn) ~= gf._lit then
				lightGlowFrame(gf, btn)
				came = came or gf._lit
			end
		end
	end
	if came and not buttonsHeld() then AuraEngine.syncButtonGlows() end -- (it may have opened in another place)
end)

local function hideGlowFrame(gf)
	gf._onBtn = nil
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

-- The light on the button of a buff you keep up, for its last seconds (Data.lua, againRules). Addons cannot read the time in a
-- fight: the game fills `bar` with it, and a mask on the end of the fill uncovers the light. The bar is so long that the end
-- crosses a button within AGAIN_SWEEP seconds, from the top down. One bar does for the spell's buttons on every bar.
local AGAIN_SWEEP, AGAIN_TALL = 0.5, 64 -- (AGAIN_TALL: the light of a big button, 45 high; one bar does for all sizes)
local AGAIN_PARTS = { "procLoop", "bagAura", "autoRim", "procAlt", "classicAnts", "flashTex" }

local function toScreenScale(f)
	if f.SetIgnoreParentScale then
		f:SetIgnoreParentScale(true)
		f:SetScale(UIParent:GetEffectiveScale())
	end
end

-- The bar of a button, once the game fills it. nil: it does not, and then the light must stay off.
local function againBarOf(btn, appBar, eff)
	local bar = btn._sfAgainBar
	if not bar then
		if buttonsHeld() or not btn.SetDurationBar then return nil end
		bar = CreateFrame("StatusBar", nil, appBar)
		bar:EnableMouse(false)
		bar:SetOrientation("VERTICAL")
		bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
		bar:SetStatusBarColor(1, 1, 1, 0)
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		btn._sfAgainBar = bar
	end
	if btn._sfBarFor ~= bar then
		if inLockdown() then return nil end
		local dir = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime) or 1
		if not pcall(btn.SetDurationBar, btn, bar, { direction = dir }) then return nil end
		btn._sfBarFor, btn._sfDurationBound = bar, true
	end
	if not buttonsHeld() then
		bar._second = AGAIN_TALL / AGAIN_SWEEP
		bar._again = eff.pressAgain
		toScreenScale(bar)
		bar:ClearAllPoints()
		bar:SetSize(2, eff.estDuration * bar._second)
		bar:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", 0, -eff.pressAgain * bar._second)
	end
	return bar._second and bar or nil
end

local function coverGlowFrame(gf, bar)
	if gf._againMask then
		gf._againBar = bar
		return
	end
	local mask = gf:CreateMaskTexture()
	mask:SetTexture("Interface\\Buttons\\WHITE8X8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	for _, part in ipairs(AGAIN_PARTS) do gf[part]:AddMaskTexture(mask) end
	for _, spark in ipairs(gf.sparks) do spark:AddMaskTexture(mask) end
	gf._againMask, gf._againBar = mask, bar
end

local function moveGlowFrame(gf, rect, strata, level)
	toScreenScale(gf) -- (it is on an action button: it does not grow with the pictures, see Camera.lua)
	local mask, bar = gf._againMask, gf._againBar
	if mask then
		mask:ClearAllPoints()
		mask:SetSize(rect.bw * 2, (bar._again + 1) * bar._second)
		mask:SetPoint("BOTTOM", bar:GetStatusBarTexture(), "TOP", rect.px, rect.py)
	end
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
		lightGlowFrame(gf, rect.btn)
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
	lightGlowFrame(gf, rect.btn)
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
			local eff = ruleNow(entry.raw, cfg)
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

	-- (with no button for it on the bars too: a page change in a fight can bring one, and then the game takes no new bar)
	local againBar = nil
	if entry.raw.againOf then
		againBar = againBarOf(entry.btnA, appBar, eff)
		if not againBar then
			pendingApply = true
			hideEntryGlows(entry)
			return false
		end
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
			if made and againBar then made = pcall(coverGlowFrame, gf, againBar) end
			local slotIdx = rect.slotIdx or 1
			local total = rect.total or 1
			local col = rect.distinctColor or eff.color
			local baseLevel = rect.level or 4
			-- Highest-priority proc sits cleanly on top of lower-priority borders (zero additive blowout!)
			local borderLevel = math.min(8980, baseLevel + 18 - math.min(6, slotIdx) * 2)
			local pipLevel = math.min(9000, baseLevel + 24)
			local showPip = allowPips and total >= 2 and slotIdx <= 4 and not againBar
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

-- What the two buttons of a rule show: { on, side, outer, apps = from so many charges on, ghost }. Of a buff with two charges
-- each has one: left and right, or one behind the other where both are on one side.
local function buttonsOf(entry, eff, wantOverlay)
	local pos, outer, apps = eff.position, entry.autoOuter, eff.minStacks or 0
	local behind = P.bothOnOneSide(eff, pos)
	local split = behind or (pos == "BOTH" and eff.splitByStacks == true)
	local a = { on = wantOverlay and pos ~= "NONE", side = (pos == "BOTH" or pos == "NONE") and "LEFT" or pos, outer = outer, apps = split and 0 or apps }
	local b = { on = wantOverlay and (pos == "BOTH" or behind), side = "RIGHT", outer = outer, apps = split and 2 or apps, ghost = wantOverlay and split and not behind }
	if behind then b.side, b.outer = pos, outer + (outer == 0 and 0.56 or 0.52) end
	return a, b
end

-- ---------------------------------------------------------------------------------------------
-- A picture whose proc is over fades out. The game hides its button at once and tells no addon, but a frame of ours in
-- the button's bar hears OnHide: then a copy of the picture outside the button fades out. While the proc is on, the copy
-- learns how far the picture has drained (a frame on the drained bar's fill is as long as that), and a bar of ours keeps
-- it when the button goes. Where the client refuses any of it, the picture goes at once as before.
-- A frame with an icon goes with the effect the player chose (ns.END_EFFECTS).
local copies = {} -- [button] = { frame, tex, back, icon, level, mask, probe, on, drain, horiz, masked, leaving, blind, upright, w, h }
local copyDriver

local function feed(c)
	if c.horiz then c.level:SetValue(c.probe:GetWidth()) else c.level:SetValue(c.probe:GetHeight()) end
end

local function feedIcon(c) c.icon:SetTexture(c.live:GetTexture()) end -- (what the game wrote; it may be a secret)

-- (as far as the game filled them: a frame on the fill is as long as that)
local function feedRunes(c) c.runes.bar:SetValue(c.runeProbe:GetWidth()) end

local function tickCopies()
	local now = GetTime()
	for _, c in pairs(copies) do
		if c.leaving then
			if not ns.drawEnd(c, now - c.leaving, latestSettings and latestSettings.endEffect) then
				c.leaving = nil
				ns.clearEnd(c)
				c.frame:Hide()
			end
		else
			if c.drain and not c.blind and not pcall(feed, c) then c.blind = true end
			if c.live then pcall(feedIcon, c) end
			if c.runesOn then pcall(feedRunes, c) end
		end
	end
end

local function fadeCopy(c)
	if not c.on or c.leaving or (c.drain and c.blind) then return end
	c.leaving = GetTime()
	c.frame:SetAlpha(1)
	c.frame:Show()
end

local function dropCopy(c) -- (its proc is back)
	if c.leaving then ns.clearEnd(c) end
	c.leaving = nil
	c.frame:Hide()
end

local function copyOf(btn, appBar, parent)
	local c = copies[btn]
	if c or buttonsHeld() or btn._sfNoCopy then return c end
	btn._sfNoCopy = true -- (asked for once)
	local ok, sensor = pcall(CreateFrame, "Frame", nil, appBar)
	if not (ok and sensor) then return nil end
	local frame = CreateFrame("Frame", nil, parent)
	frame:EnableMouse(false)
	frame:Hide()
	if not pcall(frame.SetAllPoints, frame, btn) then return nil end
	c = { frame = frame }
	c.back = frame:CreateTexture(nil, "BACKGROUND")
	c.back:SetAllPoints(frame)
	c.tex = frame:CreateTexture(nil, "ARTWORK")
	c.tex:SetAllPoints(frame)
	c.icon = frame:CreateTexture(nil, "BORDER") -- (behind the hole of its frame)
	c.level = CreateFrame("StatusBar", nil, frame)
	c.level:SetAllPoints(frame)
	c.level:SetStatusBarTexture(WHITE8)
	c.level:SetStatusBarColor(1, 1, 1, 0)
	c.level:EnableMouse(false)
	c.mask = frame:CreateMaskTexture()
	c.mask:SetAllPoints(c.level:GetStatusBarTexture())
	c.probe = CreateFrame("Frame", nil, frame)
	local durBar = appBar.durationBar
	local okFill, fill = pcall(function() return durBar:GetStatusBarTexture() end)
	c.blind = not (okFill and fill and pcall(c.probe.SetAllPoints, c.probe, fill))
	sensor:SetScript("OnHide", function() fadeCopy(c) end)
	sensor:SetScript("OnShow", function()
		dropCopy(c)
		if btn._sfShine and c.on then btn._sfShine:flash() end
	end)
	copies[btn] = c
	if not copyDriver then
		copyDriver = CreateFrame("Frame")
		copyDriver:SetScript("OnUpdate", tickCopies)
	end
	return c
end

local function mirrorPicture(c, o)
	c.on, c.horiz, c.drain, c.live = o.shown, o.horiz, o.drain, o.live
	c.upright, c.w, c.h = o.icon ~= nil, o.w, o.h
	c.frame:SetFrameStrata(c.upright and ns.ICON_FRAME_STRATA or "MEDIUM")
	c.tex:SetTexture(o.path)
	c.tex:SetTexCoord(o.u0, o.u1, o.v0, o.v1)
	c.tex:SetVertexColor(1, 1, 1, o.alpha)
	c.back:SetTexture(o.path)
	c.back:SetTexCoord(o.u0, o.u1, o.v0, o.v1)
	c.back:SetVertexColor(1, 1, 1, o.alpha * 0.22)
	c.back:SetShown(o.drain and not o.ghost)
	if o.icon then
		c.icon:SetTexture(o.icon)
		ns.placeBuffIcon(c.icon, c.frame, o.w)
		c.icon:SetAlpha(o.alpha)
	end
	c.icon:SetShown(o.icon ~= nil)
	c.runesOn = o.runes ~= nil
	if o.runes then
		if not c.runes then
			c.runes = ns.newRuneRow(c.frame)
			c.runeProbe = CreateFrame("Frame", nil, c.frame)
			pcall(c.runeProbe.SetAllPoints, c.runeProbe, o.runes.bar:GetStatusBarTexture())
		end
		ns.placeRuneRow(c.runes, o.w, o.most)
		c.runes.bar:SetMinMaxValues(0, c.runes.bar:GetWidth())
		c.runes:SetAlpha(o.alpha)
	end
	if c.runes then c.runes:SetShown(c.runesOn) end
	c.mask:SetTexture(o.horiz and ns.TEX.mask_h or ns.TEX.mask_v, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	c.level:SetOrientation(o.horiz and "HORIZONTAL" or "VERTICAL")
	if c.level.SetFillStyle and Enum and Enum.StatusBarFillStyle then
		pcall(c.level.SetFillStyle, c.level, o.horiz and (Enum.StatusBarFillStyle.Center or Enum.StatusBarFillStyle.Standard)
			or Enum.StatusBarFillStyle.Standard)
	end
	c.level:SetMinMaxValues(0, o.horiz and o.w or o.h)
	if c.masked ~= o.drain then
		if o.drain then c.tex:AddMaskTexture(c.mask) else c.tex:RemoveMaskTexture(c.mask) end
		c.masked = o.drain
	end
end

AuraEngine.copies, AuraEngine.tickCopies = copies, tickCopies -- (for the tests)

-- What lies over a buff's icon: the game's cooldown shadow, and above it the countdown. The countdown gets its new parent
-- before the game takes it over; after that the game lets nobody change it.
local function addIconParts(btn, appBar)
	btn._sfIconParts = true
	local dText = appBar.durationText
	pcall(function()
		local top = CreateFrame("Frame", nil, appBar)
		top:EnableMouse(false)
		top:SetAllPoints(appBar)
		top:SetFrameLevel(appBar:GetFrameLevel() + 6)
		dText:SetParent(top)
	end)
	if btn.SetDurationCooldown then
		local ok, cd = pcall(ns.newIconSwipe, appBar)
		if ok and cd then
			if pcall(btn.SetDurationCooldown, btn, cd) then btn._sfSwipe = cd else cd:Hide() end
		end
	end
end

local function configureButtonVisuals(btn, entry, isSecondary, eff, side, outerOffset, settings, showTimerText, minApps, showSpentGhost, showOverlayVisual)
	if not btn then return end
	local pi = btn.pulsableItem
	local appBar = pi and pi.applicationBar
	if not appBar then return end

	local isHoriz = (side == "TOP" or side == "BOTTOM")
	-- A frame with the buff's icon in it has a place and a size of its own, and does not drain: it is a thing, not a glow
	local upright, row = ns.isIconFrame(eff.art, side) -- (row: runes for the charges, no icon and no time)
	local ownX, ownY, ownSize
	local put = false -- (the player put the pictures of this side there)
	if upright then
		ownX, ownY, ownSize = P.ownPlace(settings, entry.id, side, ns.Core.ownRank(entry.id))
	else
		ownX, ownY, ownSize, put = P.picturePlace(settings, side)
	end
	local scale, grow = P.overlaySize(settings, ownSize)
	local quiet = eff.quiet and not upright -- (Parser.quietPlace)
	local alpha = settings.overlayAlpha or 0.92
	-- Never drain untimed buffs (noTimer=true) or icon-frame overlays, otherwise an empty 0-height durationBar masks customTexture invisible!
	local useDrain = settings.overlayDrain ~= false and (not upright) and (eff.noTimer ~= true)
	local visOverlay = (showOverlayVisual ~= false)
	local showTimer = visOverlay and showTimerText and (settings.showTimer ~= false) and (eff.noTimer ~= true) and not quiet and not row

	local shortSide = math.floor(118 * scale + 0.5)
	local longSide = math.floor(236 * scale + 0.5)
	local w = isHoriz and longSide or shortSide
	local h = isHoriz and shortSide or longSide
	local outerPx = math.floor((outerOffset or 0) * shortSide + 0.5)
	local quietX, quietY
	if quiet then quietX, quietY, w, h = P.quietPlace(side, ownX, ownY, scale, outerOffset) end

	if not inLockdown() then
		local parent = btn:GetParent() or anchor
		if not btn._sfInGroup then btn:ClearAllPoints() end
		btn:SetSize(w, h)
		if btn.SetFrameStrata then pcall(btn.SetFrameStrata, btn, upright and not row and ns.ICON_FRAME_STRATA or "MEDIUM") end
		if btn._sfInGroup then
			entry.pairW, entry.pairH = w, h -- (the game puts it into its place: placePair)
		elseif upright then
			btn:SetPoint("CENTER", parent, "CENTER", ownX - (settings.overlayOffsetX or 0), ownY - (settings.overlayOffsetY or 0))
		elseif quiet and put then
			btn:SetPoint("CENTER", parent, "CENTER", quietX, quietY)
		elseif quiet then
			-- (from the edge where the first picture of this side begins, like that one)
			local edge = (side == "LEFT" or side == "BOTTOM") and shortSide / 2 or -shortSide / 2
			if isHoriz then
				btn:SetPoint("CENTER", parent, side, quietX - ownX, quietY - (ownY + edge))
			else
				btn:SetPoint("CENTER", parent, side, quietX - (ownX + edge), quietY - ownY)
			end
		elseif put then
			local out = (side == "LEFT" or side == "BOTTOM") and -outerPx or outerPx
			btn:SetPoint("CENTER", parent, "CENTER", ownX + (isHoriz and 0 or out), ownY + (isHoriz and out or 0))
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
		if ctex.pulse then pcall(upright and ctex.pulse.Stop or ctex.pulse.Play, ctex.pulse) end
	end
	local framed = upright and not row
	if framed and not btn._sfShine and not buttonsHeld() then
		local made, shine = pcall(newShine, appBar, btn)
		btn._sfShine = made and shine or nil
	end
	if btn._sfShine then btn._sfShine:dress(texPath, framed and visOverlay, eff.pressAgain ~= nil) end
	-- A buff you keep up: its frame lights up when it is time to press it again
	local call, again = btn._sfCall, framed and eff.pressAgain or nil
	if again and not call and btn.SetDurationBar and not buttonsHeld() then
		local made, new = pcall(ns.newCall, appBar, true)
		call = made and new or nil
		btn._sfCall = call
	end
	if call then
		if again then ns.placeCall(call, texPath, w, h, again, eff.estDuration) end
		call:SetAlpha(alpha)
		-- (not before the game fills its bar: an empty one would light it all the time)
		call:SetShown(again ~= nil and visOverlay and (btn._sfBarFor == call.bar or not inLockdown()))
	end
	if framed and not btn._sfIconParts and not buttonsHeld() then addIconParts(btn, appBar) end
	if btn._sfSwipe then
		-- (the game shows and hides it; it does not touch its alpha)
		local on = framed and visOverlay and settings.overlayDrain ~= false and eff.noTimer ~= true
		pcall(function()
			if upright then ns.placeIconSwipe(btn._sfSwipe, appBar, w) end
			btn._sfSwipe:SetAlpha(on and 1 or 0)
			btn._sfSwipe:SetDrawSwipe(on)
			btn._sfSwipe:SetDrawEdge(on)
		end)
	end
	local buffIcon = appBar.buffIcon
	if buffIcon then
		-- One rule for several buffs: the game writes the icon of the one that is on, in a fight too
		if (eff.kept or eff.each) and not btn._sfIconBound and btn.SetIcon and not inLockdown() then
			btn._sfIconBound = pcall(btn.SetIcon, btn, buffIcon)
		end
		if upright then
			if not btn._sfIconBound then buffIcon:SetTexture(ns.Core.getRuleIcon(eff)) end
			ns.placeBuffIcon(buffIcon, appBar, w)
		end
		buffIcon:SetAlpha(framed and visOverlay and alpha or 0) -- (the game may show it again)
		buffIcon:SetShown(framed and visOverlay)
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
		local timeBar = again and call and call.bar or btn._sfAgainBar or durBar -- (a frame with an icon does not drain: its bar is free)
		if not btn._sfDurationBound or btn._sfBarFor ~= timeBar then
			if timeBar and btn.SetDurationBar then
				local dir = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime) or 1
				btn._sfBarFor = pcall(btn.SetDurationBar, btn, timeBar, { direction = dir }) and timeBar or nil
				if call and btn._sfBarFor ~= call.bar then call:Hide() end
			end
			btn._sfDurationBound = true
		end
		local dTextBind = appBar.durationText
		local timeKind = again and "again" .. again or upright and "icon" or "beside"
		if showTimer and dTextBind and btn._sfTimerBound ~= timeKind and btn.SetDurationText then
			local fmt = again and ensureAgainFormatter(again) or upright and ensureIconFormatter() or ensureFormatter()
			if fmt then
				pcall(btn.SetDurationText, btn, dTextBind, { textFormatter = fmt })
			else
				pcall(btn.SetDurationText, btn, dTextBind)
			end
			btn._sfTimerBound = timeKind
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

	-- The runes: the game fills their bar with the charges, in a fight too. They are in the button, so it shows and hides them.
	local runes = btn._sfRunes
	if row and not runes and not buttonsHeld() then
		local made, new = pcall(ns.newRuneRow, appBar)
		runes = made and new or nil
		btn._sfRunes = runes
	end
	if runes then
		if row then
			local n = ns.placeRuneRow(runes, w, eff.maxStacks)
			if btn._sfRunesFor ~= n and btn.SetApplicationBar and not inLockdown() then
				runes.bar:SetMinMaxValues(0, n)
				runes.bar:SetValue(1)
				if pcall(btn.SetApplicationBar, btn, runes.bar, { minApplications = 0, maxApplications = n }) then btn._sfRunesFor = n end
			end
			runes:SetAlpha(alpha)
		end
		runes:SetShown(row and visOverlay)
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
		tSize = upright and ns.iconTimeSize(settings, w) or math.max(5, math.floor(tSize * grow + 0.5))
		if dText.SetFont then pcall(dText.SetFont, dText, "Fonts\\FRIZQT__.TTF", tSize, "THICKOUTLINE") end
		if dText.SetTextColor then pcall(dText.SetTextColor, dText, 1, 0.96, 0.78, 1) end
		if dText.SetShadowColor then pcall(dText.SetShadowColor, dText, 0, 0, 0, 1) end
		if dText.SetShadowOffset then pcall(dText.SetShadowOffset, dText, 2, -2) end
		dText:ClearAllPoints()
		if upright then
			dText:SetPoint("CENTER", btn, "CENTER", 2.5 * w / 256, -1.5 * w / 256)
		elseif side == "TOP" then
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
		local showBg = showTimer and (eff.noTimer ~= true) and not upright
		dBg:SetAlpha(showBg and 0.80 or 0)
		dBg:SetShown(showBg)
	end

	-- How many charges it has, under the countdown. The game writes them, in a fight too. (Not where the picture waits for all.)
	local most = eff.maxStacks or 0
	local counted = most > 1 and (tonumber(eff.minStacks) or 0) < most
	local count, showCount = btn._sfCount, visOverlay and not isSecondary and counted and settings.showStacks ~= false
		and not (row and btn._sfRunesFor)
	if showCount and not count and btn.SetApplicationCount and not inLockdown() and ensureChargeFormatter(most) then
		count = appBar:CreateFontString(nil, "OVERLAY")
		count:SetFont("Fonts\\FRIZQT__.TTF", 14, "THICKOUTLINE")
		if pcall(btn.SetApplicationCount, btn, count, { formatter = ensureChargeFormatter(most) }) then
			btn._sfCount = count
		else
			count:Hide()
			count = nil
		end
	end
	if count then
		local size = math.max(14, math.min(40, math.floor((settings.timerSize or 22) + 0.5)))
		count:SetFont("Fonts\\FRIZQT__.TTF", math.max(5, math.floor(size * (quiet and 0.65 or 0.85) * grow + 0.5)), "THICKOUTLINE")
		count:SetTextColor(1, 0.96, 0.78, 1)
		count:SetShadowColor(0, 0, 0, 1)
		count:SetShadowOffset(2, -2)
		count:ClearAllPoints()
		if showTimer and dText and not upright then
			count:SetPoint("TOP", dText, "BOTTOM", 0, -2 * grow)
		else
			count:SetPoint("TOP", btn, "BOTTOM", 0, 14 * grow)
		end
		count:SetAlpha(showCount and 1 or 0) -- (the game shows and hides it; it does not touch this)
	end

	if btn._sfInGroup == "new" then return end -- (its copy: once the game has it in the group)
	local copy = copyOf(btn, appBar, entry.container == targetContainer and targetWrap or entry.container == keptContainer and keptWrap or anchor)
	if copy then
		mirrorPicture(copy, {
			shown = visOverlay, horiz = isHoriz, drain = useDrain and btn._sfDurationBound == true, ghost = showSpentGhost,
			path = texPath, u0 = u0, u1 = u1, v0 = v0, v1 = v1, alpha = alpha, w = w, h = h,
			icon = framed and ns.Core.getRuleIcon(eff) or nil, live = framed and btn._sfIconBound and buffIcon or nil,
			runes = row and runes or nil, most = eff.maxStacks,
		})
	end
end

-- The two frames of a buff that can be there twice (rule.each). The game's slots show one aura each, all the same one, so
-- these are a group: the game gives every aura a frame and puts them in a row, and the gap is the way to the other side.
local function dressPair(entry, eff, settings, wantOverlay)
	for _, btn in ipairs(entry.pair) do
		-- (in a pcall: the game may not let addons anchor to frames it lays out itself; they are complete by then)
		local ok, err = pcall(configureButtonVisuals, btn, entry, false, eff, eff.position, 0, settings, true, 0, false, wantOverlay)
		if not ok then entry.pairError = err end
	end
end

local function placePair(entry, eff, settings)
	local c, w, h = entry.pairContainer, entry.pairW, entry.pairH
	if not w then return end
	local x, y, size = P.ownPlace(settings, entry.id, eff.position, ns.Core.ownRank(entry.id))
	c:ClearAllPoints()
	c:SetPoint("TOPLEFT", anchor, "CENTER", x - (settings.overlayOffsetX or 0) - w / 2, y - (settings.overlayOffsetY or 0) + h / 2)
	pcall(c.SetAuraGroupLayout, c, entry.keyA, { elementSpacing = P.twinPlace(settings, x, size) - x - w })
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
	if entry.raw.againOf then btn._sfNoCopy = true end -- (no picture: none to fade out)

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
			btn._sfDurationBound, btn._sfBarFor = true, durBar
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

	if entry.pair and btn._sfInGroup then
		entry.pair[#entry.pair + 1] = btn
		return
	elseif isSecondary then
		entry.btnB = btn
	else
		entry.btnA = btn
	end

	-- Configure immediately in case Blizzard lazily initialized or recycled this pooled frame!
	if entry.raw and latestSettings then
		local eff = ruleNow(entry.raw, latestSettings)
		local wantOverlay = computeWantOverlay(eff, latestSettings)
		local wantGlow = computeWantGlow(eff, latestSettings)
		local a, b = buttonsOf(entry, eff, wantOverlay)
		local timerOnB = wantTimerOnSecondary(eff, a.outer) -- (the second button is made after the first one)
		if isSecondary then
			configureButtonVisuals(btn, entry, true, eff, b.side, b.outer, latestSettings, timerOnB, b.apps, b.ghost, wantOverlay)
		else
			-- Primary slot A has apps = 0 for splitByStacks (1-charge or 0-application cast-flight aura stays lit!)
			configureButtonVisuals(btn, entry, false, eff, a.side, a.outer, latestSettings, not timerOnB, a.apps, false, wantOverlay)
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

AuraEngine.clientKnowsSpellId = clientKnowsSpellId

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

local function addPair(entry, includeIds)
	if not playerContainer.AddAuraGroup then return end
	local c = createContainer("SpellForeverPairAuraContainer_" .. entry.id, "player", anchor)
	if not (c and c.AddAuraGroup and c.SetAuraGroupEnabled and c.SetAuraGroupLayout) then return end
	entry.pair = {}
	local eff = ruleNow(entry.raw, latestSettings)
	local ok = pcall(c.AddAuraGroup, c, entry.keyA, "HELPFUL", {
		templateNames = { "SpellForeverAuraSlotTopTemplate" },
		initializeFrame = function(btn)
			btn._sfInGroup = "new"
			initSlotFrame(btn, entry)
			pcall(configureButtonVisuals, btn, entry, false, eff, eff.position, 0, latestSettings, true, 0, false, true)
			btn._sfInGroup = true
		end,
		maxFrameCount = 2,
		-- (as they came: a frame does not change sides while its buff is on)
		sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.AuraInstanceIDOnly,
		sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Normal,
		candidateFilters = { includeSpellIDs = includeIds },
	})
	if ok then entry.pairContainer = c else entry.pair = nil end
end

-- At once in a fight, and softly away after it. The game hands us no aura here, only the alpha of a frame of ours.
local function fadeKept(self, elapsed)
	local a = (self:GetAlpha() or 0) - elapsed / 0.4
	if a <= 0 then
		a = 0
		self:SetScript("OnUpdate", nil)
	end
	self:SetAlpha(a)
end

local function updateKept(allowed)
	if not keptWrap then return end
	if not allowed then
		keptWrap:SetScript("OnUpdate", nil)
		keptWrap:SetAlpha(0)
		return
	end
	local on = inCombatNow or not latestSettings.keptInFight
	if on then keptWrap:SetAlpha(1) end
	keptWrap:SetScript("OnUpdate", not on and keptWrap:GetAlpha() > 0 and fadeKept or nil)
end

-- It does not go with the camera (Camera.lua) as the procs around the character do: further out it would be on the
-- game's own icons and bars. So it is no child of `anchor`, and has the same place only.
local function placeKept()
	keptWrap:ClearAllPoints()
	keptWrap:SetPoint("CENTER", UIParent, "CENTER", latestSettings.overlayOffsetX or 0, latestSettings.overlayOffsetY or 0)
end

local function containerForKept()
	if not keptContainer then
		keptWrap = CreateFrame("Frame", "SpellForeverKeptAuraWrap", UIParent)
		keptWrap:SetSize(184, 192)
		placeKept()
		keptWrap:EnableMouse(false)
		keptWrap:SetAlpha(0)
		keptContainer = createContainer("SpellForeverKeptAuraContainer", "player", keptWrap)
	end
	return keptContainer
end

local function updateContainerAlpha()
	if not anchor then return end
	local on = not (paused or latestSettings.enabled == false
		or (latestSettings.overlayEnabled == false and latestSettings.glowEnabled == false)
		or (latestSettings.combatOnly and not inCombatNow))
	anchor:SetAlpha(on and 1 or 0)
	if targetWrap then
		targetWrap:SetAlpha(targetValidHostile and 1 or 0)
	end
	updateKept(on)
end

local function applyEntry(entry, settings, skipRectRefresh)
	local eff = ruleNow(entry.raw, settings)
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
	local a, b = buttonsOf(entry, eff, wantOverlay)
	-- Glow Only mode (or Show Overlays unchecked): keep slot A enabled for native action bar glows (also prevents lazy btnA deadlock)!
	-- With no button for it on the bars too: a form change in a fight can bring one, and then a slot cannot be switched on.
	if not wantOverlay and wantGlow then a.on = true end

	local timerOnB = (entry.btnB ~= nil) and wantTimerOnSecondary(eff, a.outer)
	if entry.btnA and not held then
		configureButtonVisuals(entry.btnA, entry, false, eff, a.side, a.outer, settings, not timerOnB, a.apps, false, wantOverlay)
	end
	if entry.btnB and not held then
		configureButtonVisuals(entry.btnB, entry, true, eff, b.side, b.outer, settings, timerOnB, b.apps, b.ghost, wantOverlay)
	end

	if entry.pairContainer then
		local framed = wantOverlay and ns.isIconFrame(eff.art, eff.position) -- (else it is a picture like the others)
		if framed then
			a.on, b.on = false, false
			if not held then dressPair(entry, eff, settings, wantOverlay) end
		end
		if not inLockdown() then
			if framed then placePair(entry, eff, settings) end
			pcall(entry.pairContainer.SetAuraGroupEnabled, entry.pairContainer, entry.keyA, framed)
		end
	end

	if not inLockdown() and c and c.SetAuraSlotEnabled then
		pcall(c.SetAuraSlotEnabled, c, entry.keyA, a.on)
		pcall(c.SetAuraSlotEnabled, c, entry.keyB, b.on)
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
	anchor:SetPoint("CENTER", ns.Camera.view(), "CENTER", 0, 0)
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

	ns.Camera.add(anchor)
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
	for _, one in ipairs(entry and entry.raw.againRules or {}) do
		if entries[one.id] and entries[one.id].nativeGlowActive then return true end
	end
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
			local eff = ruleNow(entry.raw, latestSettings)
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

	local container = (rule.trigger == "target_debuff") and targetContainer or rule.kept and containerForKept() or playerContainer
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
		autoOuter = autoOuter or rule.outerOffset or 0,
		watchedSpellIds = includeIds,
	}

	local cfg = settings or latestSettings
	local eff = ruleNow(rule, cfg)
	local a, b = buttonsOf(entry, eff, true)
	local tplA = templateForSlot(a.side, a.apps >= 2)
	local tplB = templateForSlot("RIGHT", eff.splitByStacks == true or b.apps >= 2)

	local okA = addSlot(container, keyA, filter, includeIds, entry, false, tplA)
	if not okA then return false end
	local okB = addSlot(container, keyB, filter, includeIds, entry, true, tplB)

	if rule.each then addPair(entry, includeIds) end

	entries[rule.id] = entry
	entryOrder[#entryOrder + 1] = rule.id
	if not okB then entry.btnB = nil end
	applyEntry(entry, cfg)
	for _, one in ipairs(rule.againRules or {}) do AuraEngine.registerRule(one, settings, 0) end
	return true
end

-- The places one behind the other. The game draws these pictures where they were put, whatever else is up, so of the rules
-- with an `outerOffset` no two of a class may have the same one: the later one goes to the next free place further out.
-- (`sharesPlace`: the rule it may stand on, one of another build.)
local SIDE_PLACES = { 0, 0.56, 1.08, 1.60, 2.12, 2.64 }
local HORIZ_PLACES = { 0, 0.48, 0.96, 1.44, 1.92 }

local function freePlace(r, eff, counts, behind)
	local pos = eff.position
	if not eff.enabled or not eff.showOverlay or pos == "NONE" or ns.isIconFrame(eff.art, pos) then return r.outerOffset end
	local horiz = pos == "TOP" or pos == "BOTTOM"
	local places = horiz and HORIZ_PLACES or SIDE_PLACES
	local sides = pos == "BOTH" and { "LEFT", "RIGHT" } or { pos }
	counts.taken = counts.taken or {}
	local function free(i)
		for _, side in ipairs(sides) do
			local by = counts.taken[side .. i]
			if by and by ~= r.sharesPlace then return false end
		end
		return true
	end
	local at = #places
	for i = 1, #places do
		-- (moved from a side to the top or back, 0.56 and 0.48 are the same place)
		if places[i] > r.outerOffset - 0.1 and free(i) and (not behind or i == #places or free(i + 1)) then
			at = i
			break
		end
	end
	for _, side in ipairs(sides) do
		counts.taken[side .. at] = r.id
		if behind then counts.taken[side .. (at + 1)] = r.id end -- (its second charge)
	end
	return places[at]
end

-- How far out a rule's picture stands: the first one on the sides (and at the top or bottom) is next to the character,
-- later ones further out. `counts`: how many are there already.
local function nextOuter(r, eff, counts)
	local behind = eff.enabled and P.bothOnOneSide(eff, eff.position) and eff.position
	if r.outerOffset ~= nil and r.class ~= "ALL" then
		counts.behind = behind or counts.behind
		return freePlace(r, eff, counts, behind)
	elseif r.outerOffset ~= nil then
		local taken = eff.enabled and counts.behind == eff.position and r.outerOffset > 0.5 -- (by the second charge of another one)
		counts.behind = behind or counts.behind
		return r.outerOffset + (taken and 0.52 or 0)
	end
	if not eff.enabled or eff.position == "NONE" or ns.isIconFrame(eff.art, eff.position) then return 0 end
	if eff.quiet then -- (it takes no place from the others: how many quiet ones are there already)
		counts.quiet = counts.quiet or {}
		local n = 0
		for _, side in ipairs(eff.position == "BOTH" and { "LEFT", "RIGHT" } or { eff.position }) do
			n = math.max(n, counts.quiet[side] or 0)
			counts.quiet[side] = (counts.quiet[side] or 0) + 1
		end
		return n
	end
	if eff.position == "TOP" or eff.position == "BOTTOM" then
		counts.horiz = (counts.horiz or 0) + 1
		return (counts.horiz == 1) and 0 or 0.48
	end
	local nth = (counts.side or 0) + 1
	counts.side = behind and nth + 1 or nth -- (its second picture is behind the first)
	return (nth == 1) and 0 or (nth == 2 and 0.56 or 1.08)
end

function AuraEngine.registerClassRules(playerClass, customRules, settings)
	if not active then return end
	latestSettings = settings or latestSettings
	local counts = {}

	local function registerOne(r)
		if r.trigger ~= "buff" and r.trigger ~= "debuff" and r.trigger ~= "target_debuff" then return end
		local eff = ruleNow(r, latestSettings)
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
	anchor:SetPoint("CENTER", ns.Camera.view(), "CENTER", ox, oy)
	if keptWrap then placeKept() end
	-- (the pictures stand at its edges, as far out as Overlay.lua has them)
	anchor:SetSize(math.floor(2 * P.sideDistance(latestSettings, latestSettings.barRows) + 0.5), math.floor(spread * 1.50 + 0.5))

	-- Precompute priority-ordered multi-proc button slots & distinct colors across all rules
	rebuildGlowSlotAssignments(latestSettings)

	-- A rule that was moved to another side stands where it would after a reload
	local counts = {}
	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then
			local eff = ruleNow(entry.raw, latestSettings)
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
			if keptContainer and keptContainer.UpdateAllAuras then pcall(keptContainer.UpdateAllAuras, keptContainer) end
			for _, entry in pairs(entries) do
				local c = entry.pairContainer
				if c and c.UpdateAllAuras then pcall(c.UpdateAllAuras, c) end
			end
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
