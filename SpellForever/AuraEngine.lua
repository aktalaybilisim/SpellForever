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

local entries = {}          -- [ruleId] = { id, raw, container, unit, filter, keyA, keyB, btnA, btnB, maskA, maskB, autoOuter }
local entryOrder = {}       -- ordered list of ruleIds
local latestSettings = {}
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

local function computeWantOn(eff, settings)
	local allowBurst = (eff.category ~= "burst") or (settings.showBurst ~= false)
	return (not paused)
		and (settings.enabled ~= false)
		and (settings.overlayEnabled ~= false)
		and eff.enabled
		and eff.showOverlay
		and allowBurst
		and (eff.position ~= "NONE")
end

local function wantTimerOnSecondary(eff, outer)
	-- Alternate BOTH-pair countdown sides across concentric rings (Layer 1 = LEFT, Layer 2 = RIGHT)
	-- while keeping splitByStacks rules (e.g. Fingers of Frost) on btnA (LEFT) so the timer stays visible at 1 stack.
	return eff.position == "BOTH" and (not eff.splitByStacks) and (outer > 0.25 and outer < 0.85)
end

local function configureButtonVisuals(btn, entry, isSecondary, eff, side, outerOffset, settings, showTimerText, minApps, showSpentGhost)
	if not btn then return end
	local pi = btn.pulsableItem
	local appBar = pi and pi.applicationBar
	if not appBar then return end

	local isHoriz = (side == "TOP" or side == "BOTTOM")
	local scale = settings.overlayScale or 1.0
	if scale < 0.5 then scale = 0.5 elseif scale > 1.8 then scale = 1.8 end
	local alpha = settings.overlayAlpha or 0.92
	local useDrain = settings.overlayDrain ~= false
	local showTimer = showTimerText and (settings.showTimer ~= false)

	local shortSide = math.floor(118 * scale + 0.5)
	local longSide = math.floor(236 * scale + 0.5)
	local w = isHoriz and longSide or shortSide
	local h = isHoriz and shortSide or longSide
	local outerPx = math.floor((outerOffset or 0) * shortSide + 0.5)

	if not inLockdown() then
		local parent = btn:GetParent() or anchor
		btn:ClearAllPoints()
		btn:SetSize(w, h)
		if side == "LEFT" then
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
	local v0, v1 = (side == "BOTTOM") and 1 or 0, (side == "BOTTOM") and 0 or 1

	local ctex = appBar.customTexture
	local gtex = appBar.ghostTexture
	local sghost = pi.spentGhost
	if ctex then
		ctex:SetTexture(texPath)
		ctex:SetTexCoord(u0, u1, v0, v1)
		ctex:SetVertexColor(1, 1, 1, alpha)
	end
	if sghost then
		if showSpentGhost then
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
		local showInnerGhost = useDrain and (not showSpentGhost)
		gtex:SetVertexColor(1, 1, 1, showInnerGhost and (alpha * 0.22) or 0)
		gtex:SetShown(showInnerGhost)
	end

	-- Duration StatusBar + MaskTexture real-time drain (attach/detach cleanly when toggled!)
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
	if mask and ctex then
		mask:SetTexture(isHoriz and ns.TEX.mask_h or ns.TEX.mask_v, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		local mKey = isSecondary and "maskB" or "maskA"
		if useDrain then
			if not entry[mKey] and ctex.AddMaskTexture then
				pcall(ctex.AddMaskTexture, ctex, mask)
				entry[mKey] = true
			end
			mask:Show()
		else
			if entry[mKey] and ctex.RemoveMaskTexture then
				pcall(ctex.RemoveMaskTexture, ctex, mask)
				entry[mKey] = false
			end
			mask:Hide()
		end
	end

	-- Stack threshold via native ApplicationBar (e.g. Fingers of Frost: 1 stack = Left, 2 stacks = Right!)
	local apps = tonumber(minApps) or 0
	if appBar.SetFillStyle and Enum and Enum.StatusBarFillStyle then
		if apps > 0 and Enum.StatusBarFillStyle.StandardNoRangeFill then
			pcall(appBar.SetFillStyle, appBar, Enum.StatusBarFillStyle.StandardNoRangeFill)
		elseif Enum.StatusBarFillStyle.Standard then
			pcall(appBar.SetFillStyle, appBar, Enum.StatusBarFillStyle.Standard)
		end
	end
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
		if btn.SetApplicationBar then
			if apps > 0 then
				pcall(btn.SetApplicationBar, btn, appBar, { minApplications = apps, maxApplications = apps })
			else
				pcall(btn.SetApplicationBar, btn, appBar, { minApplications = 0, maxApplications = 1 })
			end
		end
	else
		pendingApply = true
	end

	-- Clean single countdown text on the designated slot ONLY (crisp FRIZQT__ THICKOUTLINE + tight Timer_Pill halo; alpha=0 guarantees Blizzard internal :Show() never leaks it!)
	local dText = appBar.durationText
	local dBg = appBar.durationBg
	if dText then
		local tSize = math.max(14, math.min(40, math.floor((settings.timerSize or 22) + 0.5)))
		if dText.SetFont then pcall(dText.SetFont, dText, "Fonts\\FRIZQT__.TTF", tSize, "THICKOUTLINE") end
		if dText.SetTextColor then pcall(dText.SetTextColor, dText, 1, 0.96, 0.78, 1) end
		if dText.SetShadowColor then pcall(dText.SetShadowColor, dText, 0, 0, 0, 1) end
		if dText.SetShadowOffset then pcall(dText.SetShadowOffset, dText, 2, -2) end
		dText:ClearAllPoints()
		if side == "TOP" then
			dText:SetPoint("BOTTOM", btn, "TOP", 0, -15)
		elseif side == "BOTTOM" then
			dText:SetPoint("TOP", btn, "BOTTOM", 0, 15)
		elseif side == "LEFT" then
			dText:SetPoint("TOP", btn, "BOTTOM", (outerOffset or 0) > 0.25 and -12 or 0, 14)
		else
			dText:SetPoint("TOP", btn, "BOTTOM", (outerOffset or 0) > 0.25 and 12 or 0, 14)
		end
		dText:SetAlpha(showTimer and 1 or 0)
		dText:SetShown(showTimer)
	end
	if dBg and dText then
		dBg:ClearAllPoints()
		dBg:SetPoint("TOPLEFT", dText, "TOPLEFT", -10, 4)
		dBg:SetPoint("BOTTOMRIGHT", dText, "BOTTOMRIGHT", 10, -4)
		local showBg = showTimer and (eff.noTimer ~= true)
		dBg:SetAlpha(showBg and 0.80 or 0)
		dBg:SetShown(showBg)
	end
end

local function initSlotFrame(btn, entry, isSecondary)
	if not btn then return end
	btn:EnableMouse(false)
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
		if ctex.AddMaskTexture then
			pcall(ctex.AddMaskTexture, ctex, mask)
			entry[isSecondary and "maskB" or "maskA"] = true
		end
		if not inLockdown() and btn.SetDurationBar then
			local dir = (Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime) or 1
			pcall(btn.SetDurationBar, btn, durBar, { direction = dir })
			btn._sfDurationBound = true
		else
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
		local wantOn = computeWantOn(eff, latestSettings)
		local outer = eff.outerOffset or entry.autoOuter or 0
		local timerOnB = wantTimerOnSecondary(eff, outer)
		if isSecondary then
			local appsB = (eff.position == "BOTH" and eff.splitByStacks) and 2 or (eff.minStacks or 0)
			local showGhost = wantOn and eff.position == "BOTH" and eff.splitByStacks == true
			configureButtonVisuals(btn, entry, true, eff, "RIGHT", outer, latestSettings, timerOnB, appsB, showGhost)
		else
			local sideA = (eff.position == "BOTH" or eff.position == "NONE") and "LEFT" or eff.position
			local appsA = (eff.position == "BOTH" and eff.splitByStacks) and 1 or (eff.minStacks or 0)
			configureButtonVisuals(btn, entry, false, eff, sideA, outer, latestSettings, not timerOnB, appsA, false)
		end
	end
end

local function buildIncludeSpellIDs(rule)
	if type(rule.spellIds) ~= "table" or #rule.spellIds == 0 then return nil end
	local map = {}
	local count = 0
	for _, id in ipairs(rule.spellIds) do
		if type(id) == "number" and id > 0 then
			map[id] = true
			count = count + 1
		end
	end
	return count > 0 and map or nil
end

local function addSlot(container, slotKey, filter, includeIds, entry, isSecondary)
	local opts = {
		templateNames = { "SpellForeverAuraSlotTemplate" },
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
	if paused or latestSettings.enabled == false or latestSettings.overlayEnabled == false then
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
	local wantOn = computeWantOn(eff, settings)

	local c = entry.container
	local pos = eff.position
	local outer = eff.outerOffset or entry.autoOuter or 0
	local baseApps = eff.minStacks or 0

	local onA, sideA, appsA = false, "LEFT", baseApps
	local onB, sideB, appsB = false, "RIGHT", baseApps

	if wantOn then
		if pos == "BOTH" then
			onA, sideA = true, "LEFT"
			onB, sideB = true, "RIGHT"
			if eff.splitByStacks then
				appsA = 1
				appsB = 2
			end
		elseif pos == "LEFT" or pos == "RIGHT" or pos == "TOP" or pos == "BOTTOM" then
			onA, sideA = true, pos
		end
	end

	local spentGhostB = (wantOn and pos == "BOTH" and eff.splitByStacks == true)
	local timerOnB = (entry.btnB ~= nil) and wantTimerOnSecondary(eff, outer)
	if entry.btnA then
		configureButtonVisuals(entry.btnA, entry, false, eff, sideA, outer, settings, not timerOnB, appsA, false)
	end
	if entry.btnB then
		configureButtonVisuals(entry.btnB, entry, true, eff, sideB, outer, settings, timerOnB, appsB, spentGhostB)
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
	targetWrap:SetAlpha(0)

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

function AuraEngine.handlesRule(ruleId)
	return active == true and entries[ruleId] ~= nil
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
		maskA = false,
		maskB = false,
	}

	local okA = addSlot(container, keyA, filter, includeIds, entry, false)
	if not okA then return false end
	local okB = addSlot(container, keyB, filter, includeIds, entry, true)

	entries[rule.id] = entry
	entryOrder[#entryOrder + 1] = rule.id
	if not okB then entry.btnB = nil end
	applyEntry(entry, settings or latestSettings)
	return true
end

function AuraEngine.registerClassRules(playerClass, customRules, settings)
	if not active then return end
	latestSettings = settings or latestSettings
	local sideCount, horizCount = 0, 0

	local function registerOne(r)
		if r.trigger ~= "buff" and r.trigger ~= "debuff" and r.trigger ~= "target_debuff" then return end
		local eff = P.effectiveRule(r, latestSettings.rules and latestSettings.rules[r.id])
		local autoOuter = r.outerOffset
		if autoOuter == nil then
			if eff.enabled and eff.position ~= "NONE" then
				local isHoriz = (eff.position == "TOP" or eff.position == "BOTTOM")
				if isHoriz then
					autoOuter = (horizCount == 0) and 0 or 0.48
					horizCount = horizCount + 1
				else
					autoOuter = (sideCount == 0) and 0 or (sideCount == 1 and 0.56 or 1.08)
					sideCount = sideCount + 1
				end
			else
				autoOuter = 0
			end
		end
		AuraEngine.registerRule(r, latestSettings, autoOuter)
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
	local spread = latestSettings.overlaySpread or 128

	anchor:ClearAllPoints()
	anchor:SetPoint("CENTER", UIParent, "CENTER", ox, oy)
	anchor:SetSize(math.floor(spread * 1.44 + 0.5), math.floor(spread * 1.50 + 0.5))

	for _, id in ipairs(entryOrder) do
		local entry = entries[id]
		if entry then applyEntry(entry, latestSettings) end
	end

	updateContainerAlpha()
	if C_Timer and C_Timer.After then
		C_Timer.After(0, function()
			if inLockdown() then return end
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
