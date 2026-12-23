local ADDON, ns = ...
local P = ns.Parser

-- The shield bar: how much of the absorb shields on the player is left. One of the game's side pictures that empties from
-- the top, with the amount under it.
--
-- WoW Forever does not let an addon read the amount (UnitGetTotalAbsorbs returns a secret value), only hand it on. So
-- nothing is calculated here: the amount at the moment a shield lands is kept as it is and is the top of an invisible
-- status bar, the amount of now is that bar's value, and the picture is cut where the bar ends. The amount is also the
-- opacity of the whole thing: at 0 it cannot be seen, from 1 on it can. Never compare, add or test `full` or what read()
-- returns before asking ns.isSecret.
--
-- The total does not say whose it is. A ward has a bar of its own (Bars.lua): while nothing else is up as far as one can
-- tell, this one is hidden, or a Frost Ward would look like an Ice Barrier. With both up Bars.lua keeps the accounts, and
-- this one shows what is not the ward's.
--
-- Classic Era has the function too, but it always says 0 there: no bar.
local Shield = {}
ns.Shield = Shield

local BAR = ns.SHIELD_BAR
local NUM_FONT = "Fonts\\FRIZQT__.TTF"
local LANDS_AFTER, LANDED_BEFORE = 0.5, 0.2 -- the amount changes at most this long after or before the spell's own event
local LANDS_STILL = 0.15 -- ... and after it, when it has just changed already
local GRACE = 1.5       -- a shield may end this much later than it should
local OTHERS_LAST = 30  -- how long a shield is taken to be there when nobody knows whose it is

local root, body, bar, ghost, tex, amount, pill
-- How it comes and goes: the game moves a status bar's value there smoothly, and the opacity is as wide as its filled part.
-- Where the game cannot (EASE nil), it is there or not at once.
local EASE = Enum and Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.ExponentialEaseOut
local fader, faded -- that status bar, and as far as it is filled
local icon, iconTime -- of the example, with the seconds; of the shields that are up, they are buttons of the game (Bars.lua)
local font
local settings = {}
local mode, shownClass = nil, nil -- "live", "example" or nil: hidden
local failed = false

local full, hasFull = nil, false -- the amount when the last shield landed, and whether there is one
local last = 0                   -- the last amount, where it can be read
local changedAt = -10            -- when the amount last changed
local landsUntil, lasts = -10, 0 -- a shield is landing until then, and how long it lasts
local knownUntil = -10           -- until then a change is a hit, not a new shield
local endsAt = -10               -- when the player's own shield runs out
local mainFull, hasMain = nil, false -- the amount of an Ice Barrier by itself, and whether there was one
local landsMain = false          -- what is landing is one, with nothing on top
local mainUntil, extraUntil = -10, -10 -- until then an Ice Barrier, or a ward, is up as far as one can tell
local restUntil = -10            -- ... or any shield that is not a ward
local strangeAt, restBefore = -10, -10 -- when the last one landed that nobody knows, and restUntil without it
local sure = false               -- the buffs were read since the login or /reload: what is not known of is not there
local alone = false              -- only a ward is up, so the bar is hidden
local seen = nil                 -- the shield buffs when the buffs could last be read
local sentSpell, sentTo          -- the player's last cast and its target

function Shield.supported()
	return UnitGetTotalAbsorbs ~= nil and ns.hasNativeBlizzOverlays()
end

function Shield.enabled(s, class)
	if failed or not Shield.supported() then return false end
	local on = s.shieldClasses and s.shieldClasses[class]
	if on == nil then return BAR.on[class] == true end
	return on
end

function Shield.art(s, class)
	return s.shieldArt and s.shieldArt[class] or ns.SHIELD_ART[class] or ns.SHIELD_ART.ALL
end

-- The amount now, and whether it is secret
local function read()
	local ok, v = pcall(UnitGetTotalAbsorbs, "player")
	if not ok then return 0, false end
	if ns.isSecret(v) then return v, true end
	return tonumber(v) or 0, false
end

local refresh -- (below)

-- A status bar that only marks a place: its filled part cannot be seen
function Shield.hideFill(b)
	b:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	b:SetStatusBarColor(1, 1, 1, 0)
	b:EnableMouse(false)
end

local function draw(v, top, alpha)
	if fader and not ns.isSecret(alpha) and alpha <= 0 then -- (it fades out as it was, with its last amount)
		fader:SetValue(0, EASE)
		return
	end
	bar:SetMinMaxValues(0, top)
	amount:SetFormattedText("%.0f", v)
	if fader then
		bar:SetValue(v, EASE)
		fader:SetValue(alpha, EASE)
	else
		bar:SetValue(v)
		root:SetAlpha(alpha)
	end
end

local function fade()
	local ok = pcall(root.SetAlpha, root, faded:GetWidth())
	if not ok then -- (a client that does not take it: at once, then)
		fader, faded = nil, nil
		root:SetScript("OnUpdate", nil)
		Shield.refresh()
	end
end

-- A client that refuses one of these would do so at every hit: once is enough
local function show(v, top, alpha)
	local ok, err = pcall(draw, v, top, alpha)
	if ok then return end
	failed = true
	root:SetScript("OnUpdate", nil)
	root:Hide()
	ns.Core.log("ERROR (shield bar): " .. (ns.isSecret(err) and "?" or tostring(err)))
end

local function onlyWard()
	local t = GetTime()
	return sure and t < extraUntil and t >= restUntil
end

function refresh()
	ns.Bars.shieldUp(restUntil) -- (in the row it holds a place)
	if mode ~= "live" or failed then return end
	alone = onlyWard()
	if alone then
		show(0, 1, 0)
		return
	end
	local v, secret = read()
	local ward, rest, whole, all = ns.Bars.underWard()
	if ward then v, secret = rest, ns.isSecret(rest) end
	local top = v
	if hasFull then top = full end
	if whole and not hasMain then top = all end -- (what was all there when it landed may have had a ward in it)
	if secret then
		show(v, top, v)
	elseif v > 0 then
		show(v, top, 1)
	else
		show(0, 1, 0)
	end
end

Shield.refresh = refresh

-- What is there now is 100%
local function capture(seconds)
	local v, secret = read()
	full, hasFull = v, true
	if landsMain and GetTime() >= extraUntil then mainFull, hasMain = v, true end -- (with a ward up it is not the Ice Barrier's)
	landsMain = false
	if not secret then last = v end
	knownUntil = math.max(knownUntil, GetTime() + seconds + GRACE)
end

-- One of the shields we know lands about now. Returns whether the amount has changed for it already, as far as one can tell.
local function land(seconds)
	local t = GetTime()
	local came = t - changedAt <= LANDED_BEFORE
	landsUntil, lasts = t + (came and LANDS_STILL or LANDS_AFTER), seconds
	endsAt = math.max(endsAt, t + seconds)
	knownUntil = math.max(knownUntil, endsAt + GRACE) -- (also if the amount stays the same: cast again, and not hit since)
	return came
end

-- A mage's bar goes by the Ice Barrier. The game only tells what all shields have together, so with a ward and an Ice Barrier
-- up 100% is the last Ice Barrier that landed by itself. Returns whether that settles what 100% is; else it is what lands now.
local function onto(spell, seconds)
	local t = GetTime()
	landsMain = false
	if spell.extra then
		extraUntil = t + seconds
		return t < mainUntil
	end
	restUntil = math.max(restUntil, t + seconds)
	if spell.main then
		mainUntil = t + seconds
		if t < extraUntil and hasMain then
			land(seconds)
			landsUntil = -10
			full, hasFull = mainFull, true
			return true
		end
		landsMain = true
	end
	return false
end

-- One that nobody knows has landed: not a ward, or the player would have cast it
local function stranger(t)
	restBefore, strangeAt = restUntil, t
	restUntil = math.max(restUntil, t + OTHERS_LAST)
end

-- Bars.lua can tell by the blows that go through or that nothing explains: another shield than the wards must be up until
-- `t`, or (nil) there is none any more
function Shield.onOthers(t)
	if t then
		restUntil = math.max(restUntil, t)
	else
		mainUntil, restUntil = -10, -10
	end
	refresh()
end

-- The amount changed: a shield landed, was hit or ended
function Shield.onAbsorb()
	local t = GetTime()
	changedAt = t
	if math.abs(t - restUntil) <= LANDS_AFTER then restUntil = -10 end -- (it ran out)
	local v, secret = read()
	if not secret then
		if v > last then
			full, hasFull = v, true
			if t > landsUntil then stranger(t) end
		end
		last = v
	elseif t <= landsUntil then
		landsUntil = -10 -- (what comes next is a hit)
		capture(lasts)
	elseif t > knownUntil then
		landsMain = false
		capture(OTHERS_LAST)
		stranger(t)
	elseif math.abs(t - endsAt) <= LANDS_AFTER then
		knownUntil = t -- it ran out: what comes next is another shield
	else
		knownUntil = math.max(knownUntil, t + OTHERS_LAST) -- (as long as it is hit it is there, or another one is)
	end
	refresh()
end

-- When the total last changed
function Shield.changedAt() return changedAt end

-- The player starts a cast. `to`: the name of its target, or a secret
function Shield.onSent(to, spellId)
	sentSpell, sentTo = nil, nil
	if ns.isSecret(spellId) or ns.isSecret(to) or type(to) ~= "string" or to == "" then return end
	sentSpell, sentTo = spellId, to:match("^[^%-]+")
end

-- The player or the pet has cast a spell
function Shield.onCast(spellId)
	local spell = ns.SHIELD_SPELLS[spellId]
	if not spell then return end
	if spell.ally and sentSpell == spellId and sentTo ~= UnitName("player") then return end
	if strangeAt == changedAt and GetTime() - changedAt <= LANDED_BEFORE then restUntil = restBefore end -- (it was this one)
	if not onto(spell, spell.lasts) and land(spell.lasts) then capture(spell.lasts) end
	refresh()
end

-- The player's buffs were read again. `readable`: the game does not hide them now. A shield that was not there the last
-- time has just landed, whoever cast it; one that came while the buffs were hidden (a fight) may be half gone already. After
-- a login or /reload what is left is all there is to go by.
function Shield.onAuras(buffs, readable)
	if not readable then
		seen = nil
		return
	end
	local here, new, t = {}, nil, GetTime()
	local newSpell, main
	local ward, rest = -10, -10 -- when the last of each ends
	for i = 1, #buffs do
		local b = buffs[i]
		local spell = b.spellId and ns.SHIELD_SPELLS[b.spellId]
		if spell or (b.spellId and ns.ITEM_ABSORBS[b.spellId]) then
			local ends = b.expirationTime > 0 and b.expirationTime or math.huge
			if spell and spell.extra then ward = math.max(ward, ends) else rest = math.max(rest, ends) end
		end
		if spell then
			local key = b.spellId .. ":" .. math.floor(b.expirationTime)
			here[key] = true
			main = main or spell.main
			-- (two at once, after a login: the Ice Barrier)
			if (not hasFull or (seen and not seen[key])) and not (newSpell and newSpell.main) then
				new, newSpell = b.expirationTime > t and b.expirationTime - t or spell.lasts, spell
			end
		end
	end
	seen, sure = here, true
	if not main then mainUntil = -10 end
	extraUntil, restUntil = ward, rest
	if new and not onto(newSpell, new) then
		local came, isMain = land(new), landsMain
		capture(new)
		landsMain = isMain and not came -- (the buff came before its amount: that is the one to remember)
	end
	if new or alone ~= onlyWard() then refresh() else ns.Bars.shieldUp(restUntil) end -- (gone: those behind it close up)
end

-- A loading screen is over. `fresh`: it was a login or /reload
function Shield.onWorld(fresh)
	if fresh then hasFull, hasMain, seen, sure = false, false, nil, false end
	refresh()
end

-- ---------------------------------------------------------------------------------------------
-- The picture

local function build()
	root = CreateFrame("Frame", "SpellForeverShield", UIParent) -- its opacity is the amount
	root:SetFrameStrata("MEDIUM")
	root:EnableMouse(false)
	root:Hide()
	ns.Camera.add(root)
	body = CreateFrame("Frame", nil, root) -- its opacity is the one in the settings
	body:SetAllPoints(root)
	body:EnableMouse(false)

	bar = CreateFrame("StatusBar", nil, body)
	bar:SetOrientation("VERTICAL")
	Shield.hideFill(bar)
	if EASE then -- (one pixel wide for full opacity; it starts one to the left, so that there is a filled part at 0 too)
		fader = CreateFrame("StatusBar", nil, root)
		Shield.hideFill(fader)
		fader:SetSize(2, 1)
		fader:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", -1, 0)
		fader:SetMinMaxValues(-1, 1)
		fader:SetValue(0)
		faded = CreateFrame("Frame", nil, root)
		faded:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 0, 0)
		faded:SetPoint("TOPRIGHT", fader:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
		root:SetAlpha(0)
		root:SetScript("OnUpdate", fade)
	end

	ghost = body:CreateTexture(nil, "BACKGROUND")
	ghost:SetAllPoints(body)
	ghost:SetVertexColor(1, 1, 1, 0.22)
	tex = body:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints(body)
	local mask = body:CreateMaskTexture()
	mask:SetTexture(ns.TEX.mask_v, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)
	mask:SetPoint("TOPRIGHT", bar:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
	tex:AddMaskTexture(mask)

	font = CreateFont("SpellForeverShieldAmount")
	font:SetTextColor(1, 0.96, 0.78)
	font:SetShadowColor(0, 0, 0, 1)
	font:SetShadowOffset(2, -2)
	pill = body:CreateTexture(nil, "ARTWORK", nil, 1)
	pill:SetTexture(ns.TEX.timer_pill)
	pill:SetVertexColor(1, 1, 1, 0.80)
	pill:SetPoint("CENTER", body, "BOTTOM", 0, 0)
	amount = body:CreateFontString(nil, "OVERLAY")
	amount:SetPoint("CENTER", pill, "CENTER", 0, 0)
	icon = body:CreateTexture(nil, "ARTWORK", nil, 2)
	iconTime = body:CreateFontString(nil, "OVERLAY")
	iconTime:SetFont(NUM_FONT, 12, "THICKOUTLINE")
end

local function side() return settings.shieldSide == "RIGHT" and "RIGHT" or "LEFT" end

-- Where Parser.ownPlace says. Never moved, it hangs from the group of proc pictures, as their frames with an icon do.
local function place()
	local x, y, size, placed = P.ownPlace(settings, BAR.id, side(), mode ~= "example" and ns.Bars.nth(BAR.id) or 1)
	local w, h = math.floor(BAR.w * size + 0.5), math.floor(BAR.h * size + 0.5)
	root:SetSize(w, h)
	root:ClearAllPoints()
	if placed then
		root:SetPoint("CENTER", ns.Camera.view(), "CENTER", x, y)
	else
		root:SetPoint("CENTER", ns.Camera.middle(), "CENTER", x - (settings.overlayOffsetX or 0), y - (settings.overlayOffsetY or 0))
	end
	-- The game's side pictures are empty for about a tenth of their height at the bottom: the last bit of a shield is above it
	bar:ClearAllPoints()
	bar:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, h * 0.10)
	bar:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
	local left, right = ns.sideCoords(Shield.art(settings, shownClass or ns.Core.playerClass()), side())
	ghost:SetTexCoord(left, right, 0, 1)
	tex:SetTexCoord(left, right, 0, 1)

	local px = math.max(8, math.floor((tonumber(settings.timerSize) or 22) * 0.8 * size + 0.5))
	font:SetFont(NUM_FONT, px, "THICKOUTLINE")
	amount:SetFontObject(font)
	pill:SetSize(px * 3.4, px * 1.6)
	local text = settings.shieldText ~= false
	amount:SetShown(text)
	pill:SetShown(text)
end

-- The row has another place for it
function Shield.move()
	if root and mode ~= "example" then place() end
end

-- Core.changed, and Edit Mode closed
function Shield.applySettings(s)
	settings = s
	if not Shield.supported() then return end
	if not root then build() end
	place()
	body:SetAlpha(s.overlayAlpha or 0.90)
	mode = false -- (the next render draws it again)
end

-- `state`: "live", "example" (Edit Mode, the live preview) or nil for hidden. `class`: whose picture.
function Shield.render(state, class)
	if not root then return end
	if not Shield.enabled(settings, class) then state = nil end
	if state == mode and class == shownClass then
		if state == "live" and alone ~= onlyWard() then refresh() end -- (one ran out, and the amount did not change)
		return
	end
	mode, shownClass = state, class
	root:SetShown(state ~= nil)
	if not state then return end
	place()
	local example = state == "example" and ns.Bars.showsTime(settings) == true
	icon:SetShown(example)
	iconTime:SetShown(example)
	if example then
		local _, _, size = P.ownPlace(settings, BAR.id, side(), 1)
		local px = math.max(8, math.floor((tonumber(settings.timerSize) or 22) * 0.8 * size + 0.5))
		icon:SetTexture(ns.Core.getRuleIcon({ spellIds = { BAR.icons[class] or BAR.icons.ALL } }))
		ns.Bars.dressIcon(icon, iconTime, root, px, settings.shieldText ~= false and -px * 0.85 or 0)
		iconTime:SetText((ns.Bars.secondsFormat() or "%.0f"):format(21))
	end
	local picture = ns.resolveArtTexture(Shield.art(settings, class), side())
	ghost:SetTexture(picture)
	tex:SetTexture(picture)
	if state == "example" then show(650, 1000, 1) else refresh() end
end

function Shield.setSide(s, to)
	s.shieldSide = to
	P.flipPlace(s, BAR.id, to)
end

-- Its box in Edit Mode is dragged
function Shield.follow(box)
	if not root then return end
	ns.Camera.stopPreview()
	root:ClearAllPoints()
	root:SetPoint("CENTER", box, "CENTER", 0, 0)
end

-- For /sf debug
function Shield.state()
	if not Shield.supported() then return "not on this client" end
	local _, secret = read()
	return ("%s failed=%s secret=%s full=%s known=%.0fs onlyWard=%s"):format(tostring(mode or "hidden"), tostring(failed), tostring(secret),
		tostring(hasFull), math.max(0, knownUntil - GetTime()), tostring(onlyWard()))
end
