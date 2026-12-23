local ADDON, ns = ...
local P = ns.Parser

-- The bars of single buffs next to the shield bar (Shield.lua): a mage's wards, a shaman's Lightning Shield, Shield Wall...
-- One of the game's side pictures that empties with the time (`charges` nil) or the charges that are left, the number under
-- it and, where the game does not show the buff's icon itself, that under it. ns.BARS lists them.
--
-- WoW Forever hides buffs from addons in a fight. There each bar is an aura button of the game (Blizzard_AuraContainer, as
-- in AuraEngine.lua): the game finds the buff, shows the button and fills its status bar and its text. Nothing of it can be
-- read, and it can only be set up outside of a fight. On Classic Era, and for the examples in Edit Mode and the live
-- preview, frames of our own show the same thing.
--
-- The bar of a ward (`school`: the damage it takes) shows how much it still absorbs there; its time is in the icon. Outside
-- of a fight the buff tells the amount. In one there is only the total of all shields, and that is secret (Shield.lua): the
-- school of each blow tells which of them it took from.
local Bars = {}
ns.Bars = Bars

local SIZE = ns.SHIELD_BAR
local NUM_FONT = "Fonts\\FRIZQT__.TTF"
local TIME_DOWN = 1.3 -- so far under the number are the seconds, in the number's size
local EMPTY = 0.10 -- the game's side pictures are empty for about a tenth of their height at the bottom

local settings = {}
local root           -- what the game's buttons hang from; it goes in and out of sight with its opacity, in a fight too
local container      -- the game's buttons, where there are any
local buttons = {}   -- [bar id] = button
local frames = {}    -- [bar id] = our own frame
local looks = {}     -- [bar id] = the parts of its button
local stands = {}    -- [bar id or "shield"] = the frame of ours that the game's button hangs on: that one can be moved in a fight
local pending = false -- set up again when the buttons can be touched
local mode, shownClass = nil, nil -- "live", "example" or nil: hidden
local now = {}       -- [bar id] = { ends, lasts, count }: the buffs our own frames show

local function held()
	return ns.AuraEngine.buttonsHeld and ns.AuraEngine.buttonsHeld() or false
end

-- ---------------------------------------------------------------------------------------------
-- What is chosen

local function saved(s, bar) return s.bars and s.bars[bar.id] or nil end

function Bars.enabled(s, bar)
	local own = saved(s, bar)
	if own and own.on ~= nil then return own.on end
	return bar.on ~= false
end

function Bars.art(s, bar)
	local own = saved(s, bar)
	return own and own.art or not ns.hasNativeBlizzOverlays() and bar.eraArt or bar.art
end

-- The game's Cooldown Manager has an icon with the time for all of these buffs: no second one under the bar
function Bars.showsIcons(s)
	return s.barIcons ~= false and ns.Core.procIcons() ~= "game"
end

function Bars.side(s, bar)
	local own = saved(s, bar)
	return own and own.side or bar.side or "RIGHT"
end

-- Sets one of "on", "art" and "side"; nil: as it was at first
function Bars.set(s, bar, key, value)
	s.bars[bar.id] = s.bars[bar.id] or {}
	s.bars[bar.id][key] = value
	if key == "side" then P.flipPlace(s, bar.id, value or bar.side or "RIGHT") end
end

-- The bars of a class that this client has
function Bars.of(class)
	local list = {}
	for _, bar in ipairs(ns.BARS) do
		if bar.class == class and (not bar.forever or ns.hasNativeBlizzOverlays()) then list[#list + 1] = bar end
	end
	return list
end

-- A bar with a place of its own (dragged alone in Edit Mode) is not in the row of its side
local function alone(s, id) return s.ownPlaces[id] ~= nil end

-- Those that are on, each with its side and its place in the row there, where the shield bar is always the first.
function Bars.shown(s, class)
	local list, count = {}, { LEFT = 0, RIGHT = 0 }
	if ns.Shield.enabled(s, class) and not alone(s, SIZE.id) then count[s.shieldSide == "RIGHT" and "RIGHT" or "LEFT"] = 1 end
	for _, bar in ipairs(Bars.of(class)) do
		if Bars.enabled(s, bar) then
			local side = Bars.side(s, bar)
			list[#list + 1] = { id = bar.id, bar = bar, side = side, nth = count[side] + 1 }
			if not alone(s, bar.id) then count[side] = count[side] + 1 end
		end
	end
	return list
end

function Bars.icon(bar)
	return ns.Core.getRuleIcon(bar)
end

-- ---------------------------------------------------------------------------------------------
-- The row of each side: who comes up first stands next to the character, the next one behind it. When one ends, those
-- behind it close up; when it is cast again while they are still there, it has its place back. In a fight the game does
-- not tell of the buffs, but it does of the player's casts: what was cast is taken to be up for as long as it can last.

local LONG = 600     -- a buff whose end nobody knows
local up = {}        -- [bar id or "shield"] = until when it is there, as far as one can tell
local order = {}     -- the same IDs as they came up. One that ended stays in it as long as another one of its side is up.
local seats = {}     -- [the same] = its place, counted from the character. One that is not up waits behind those that are.
local shieldEnds, spentEnds -- when the shield of the shield bar ends; the one of which is known that it was used up before
local arrange        -- (below)

-- All in the rows: { id, side, nth = its place when all of them are shown }, the shield bar first
local function members(s)
	local class, list = ns.Core.playerClass(), {}
	if ns.Shield.enabled(s, class) and not alone(s, SIZE.id) then
		list[1] = { id = SIZE.id, side = s.shieldSide == "RIGHT" and "RIGHT" or "LEFT", nth = 1 }
	end
	for _, shown in ipairs(Bars.shown(s, class)) do
		if not alone(s, shown.id) then list[#list + 1] = shown end
	end
	return list
end

-- How many of each side need room (Parser.sideDistance)
function Bars.recount(s)
	local count = { LEFT = 0, RIGHT = 0 }
	for _, m in ipairs(members(s)) do count[m.side] = count[m.side] + 1 end
	P.barCount = count
end

local function isUp(id) return (up[id] or 0) > GetTime() end

local function seat()
	if not settings.ownPlaces then return end -- (no settings yet)
	local list, side, count, moved = members(settings), {}, { LEFT = 0, RIGHT = 0 }, false
	for _, m in ipairs(list) do
		side[m.id] = m.side
		if isUp(m.id) then count[m.side] = count[m.side] + 1 end
	end
	for id in pairs(seats) do
		if not side[id] then seats[id] = nil end
	end
	for i = #order, 1, -1 do
		local on = side[order[i]]
		if on and count[on] == 0 then table.remove(order, i) end -- (nobody is left: the next one is the first again)
	end
	local before = { LEFT = 0, RIGHT = 0 }
	local function take(id, n)
		moved = moved or seats[id] ~= n
		seats[id] = n
	end
	for _, id in ipairs(order) do
		local on = side[id]
		if on and isUp(id) then
			before[on] = before[on] + 1
			take(id, before[on])
		end
	end
	for _, m in ipairs(list) do
		if not isUp(m.id) then take(m.id, count[m.side] + 1) end
	end
	if moved then arrange() end
end

local function came(id, ends)
	local was, changed = isUp(id), up[id] ~= ends
	if not was then seat() end -- (who has ended by now makes room first)
	up[id] = ends
	if changed and ends < math.huge then C_Timer.After(ends - GetTime() + 0.05, seat) end
	if was then return end
	local known = false
	for _, other in ipairs(order) do known = known or other == id end
	if not known then order[#order + 1] = id end
	seat()
end

local function gone(id)
	if not up[id] then return end
	up[id] = nil
	seat()
end

-- Its place in the row now; nil: it is in none
function Bars.nth(id) return seats[id] end

-- Shield.lua: a shield that its bar shows is up until `ends`, as far as one can tell
function Bars.shieldUp(ends)
	shieldEnds = ends
	if ends > GetTime() and ends ~= spentEnds then came(SIZE.id, ends) else gone(SIZE.id) end
end

-- What the buffs say, where they can be read. Several at once, after a login: in the order they were cast.
local function readRow(buffs)
	local here = {}
	for i = 1, #buffs do
		local spell = spentEnds and buffs[i].spellId and ns.SHIELD_SPELLS[buffs[i].spellId]
		if spell and not spell.extra then -- (it is still there)
			spentEnds = nil
			came(SIZE.id, shieldEnds)
		end
	end
	for _, bar in ipairs(Bars.of(ns.Core.playerClass())) do
		local found
		for i = 1, #buffs do
			local b = buffs[i]
			if b.spellId and bar.ids[b.spellId] then
				local ends = (b.expirationTime or 0) > 0 and b.expirationTime or math.huge
				if not found or ends > found.ends then found = { id = bar.id, ends = ends, from = ends < math.huge and ends - (b.duration or 0) or 0 } end
			end
		end
		if found then here[#here + 1] = found else gone(bar.id) end
	end
	table.sort(here, function(a, b) return a.from < b.from end)
	for _, found in ipairs(here) do came(found.id, found.ends) end
end

-- Both sides of the character: every bar of the class back in its row, the two rows level and as far from the character as
-- the one of `side` is
function Bars.lineUp(s, side)
	local class = ns.Core.playerClass()
	s.ownPlaces[SIZE.id] = nil
	for _, bar in ipairs(Bars.of(class)) do s.ownPlaces[bar.id] = nil end
	local row = s.barRows[side]
	s.barRows = row and P.rowsAround(s, row.x, row.y) or {}
end

-- ---------------------------------------------------------------------------------------------
-- How a bar looks, the game's button and our own frame alike. `look`: { bar, ghost, tex, mask, number, pill, icon }, with
-- `time`, the seconds, where the number is something else, and `base`, what the bar and the number stand on when that is not
-- the button (`under`: what the seconds stand on then)

local function showsAmount(bar)
	return bar.school ~= nil and ns.Shield.supported() == true
end

local function pixels(size) return math.max(8, math.floor((tonumber(settings.timerSize) or 22) * 0.8 * size + 0.5)) end

local function style(text, px)
	text:SetFont(NUM_FONT, px, "THICKOUTLINE")
	text:SetTextColor(1, 0.96, 0.78, 1)
	text:SetShadowColor(0, 0, 0, 1)
	text:SetShadowOffset(1, -1)
	text:SetAlpha(settings.shieldText ~= false and 1 or 0) -- (the game may show its texts again; it does not touch this)
	text:Show()
end

-- Are the seconds shown where the number is something else: in the icon, or (barTime) under the number?
function Bars.showsTime(s) return Bars.showsIcons(s) or s.barTime == true end

-- They are "21" in the icon, "21s" where they are written by themselves
function Bars.secondsFormat()
	return Bars.showsIcons(settings) and "%.0f" or "%.0fs"
end

-- The icon of a buff under its bar, `time`: with the seconds that are left in it. Without the icon they are right under the
-- number, if they are wanted there; or on `under`, where that is given. (Shield.lua has one too)
function Bars.dressIcon(icon, time, frame, px, y, under)
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	icon:ClearAllPoints()
	icon:SetPoint("TOP", frame, "BOTTOM", 0, y)
	icon:SetSize(px * 1.5, px * 1.5)
	icon:SetAlpha(settings.overlayAlpha or 0.90)
	local on = Bars.showsIcons(settings)
	icon:SetShown(on)
	if not time then return end
	style(time, math.max(8, math.floor(px * 0.8 + 0.5)))
	time:ClearAllPoints()
	if on then
		time:SetPoint("CENTER", icon, "CENTER", 0, 0)
	elseif under then
		time:SetPoint("CENTER", under, "CENTER", 0, 0)
	else
		time:SetPoint("CENTER", frame, "BOTTOM", 0, -px * TIME_DOWN)
	end
	if not Bars.showsTime(settings) then time:SetAlpha(0) end
end

local function dress(look, frame, bar, side, size)
	local base = look.base or frame
	local w, h = math.floor(SIZE.w * size + 0.5), math.floor(SIZE.h * size + 0.5)
	frame:SetSize(w, h)
	base:SetSize(w, h)
	look.bar:ClearAllPoints()
	look.bar:SetPoint("BOTTOMLEFT", base, "BOTTOMLEFT", 0, h * EMPTY)
	look.bar:SetPoint("TOPRIGHT", base, "TOPRIGHT", 0, 0)
	look.mask:ClearAllPoints()
	look.mask:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
	look.mask:SetPoint("TOPRIGHT", look.bar:GetStatusBarTexture(), "TOPRIGHT", 0, 0)

	local alpha = settings.overlayAlpha or 0.90
	local picture = ns.resolveArtTexture(Bars.art(settings, bar), side)
	local left, right = ns.sideCoords(Bars.art(settings, bar), side)
	for _, t in ipairs({ look.ghost, look.tex }) do
		t:SetTexture(picture)
		t:SetTexCoord(left, right, 0, 1)
	end
	look.ghost:SetVertexColor(1, 1, 1, alpha * 0.22)
	look.tex:SetVertexColor(1, 1, 1, alpha)

	local px, text = pixels(size), settings.shieldText ~= false
	style(look.number, px)
	look.number:ClearAllPoints()
	look.number:SetPoint("CENTER", base, "BOTTOM", 0, 0)
	look.pill:ClearAllPoints()
	look.pill:SetPoint("CENTER", base, "BOTTOM", 0, 0)
	look.pill:SetSize(px * 3.4, px * 1.6)
	look.pill:SetAlpha(0.80)
	look.pill:SetShown(text)
	look.icon:SetTexture(Bars.icon(bar))
	Bars.dressIcon(look.icon, look.time, frame, px, text and -px * 0.85 or 0, look.under)
end

-- ---------------------------------------------------------------------------------------------
-- WoW Forever: how much each shield still absorbs. Outside of a fight the buffs tell. In one there is only the total of all
-- of them, which is secret, and the school of every blow, which is not. So each has an account here: when the total changes,
-- all but one keep what they had, and that one has the rest of the total. Which one it is:
--  * A blow: the first of those that take its school. A ward takes Fire or Frost alone, an Ice Barrier takes everything. Who
--    is first where two of them take it: the game's table has the same priority for all of these (SpellEffect,
--    EffectMiscValue_1: 0), and then it is the one that was there first. learn() looks whether the game does it like that.
--  * A cast: the shield that was cast.
--  * Nothing that was told: the others. The blow of a weapon is told about a second late, someone else's shield not at all.
-- A Mana Shield comes after all of these and is not in the total: a blow that it takes changes nothing here.

local LANDED_BEFORE, LANDS_AFTER = 0.2, 0.5 -- the total changes at most this long before or after the spell's own event
local NEAR, LONGEST = 0.1, 0.3 -- a change waits this long for its blow: when there is one by then, and when there is none
local HIT_LATE = 1.2    -- the game tells of a blow at most this long after it took from the total
local OTHERS_LAST = 30  -- how long a shield is taken to be there when nobody knows whose it is
local GOT_THROUGH = { [""] = true, CRITICAL = true, CRUSHING = true, GLANCING = true } -- a hit that was not all absorbed
local RULER = 10000     -- more than all shields together absorb
local ANY = 127         -- every school
local LATER = 1e9       -- `since` of what came in a fight: after all that the buffs told of

local gauges = {}      -- [bar id] = { base, bar, label, number, pill, under, def, on = it is wanted }
-- [bar id] = the ward that is up: { id, ends, lasts, takes = its school, since = its place in the order they came, known = it
-- is in the total with `amount`, `top` = what it had when it was whole, castAt = when that was seen }. amount and top may be
-- secret: ask `known`.
local wards = {}
-- All the other shields, as if they were one: the same, with `whole` = its top is known
local others = { amount = 0, known = true, since = 0, takes = ANY }
local othersUntil = -10 -- until then there are others, as far as one can tell
local sizes = {}       -- [spell ID] = what the shield absorbed when it was whole
local total, changedAt = 0, -10 -- the total, which may be secret, and when it last changed
local changes = {}     -- of the total, not booked yet: { total, at }
local blows = {}       -- that no change was found for yet: { school, through = some of it hurt, at }
local landing          -- a shield that was cast and is not in the total yet: { who, at }
local undo             -- the last change that nothing explained, and the amounts before it: its blow may still be told
local job              -- the coroutine that books a change: it has to wait for what it measures
local scale            -- what it measures with
local refused = false  -- a client that does not take the secret amounts: the time, then
local exact            -- [bar id or "shield"] = what the buffs said last; nil when that cannot be compared with any more
local struck = {}      -- [bar id] = a blow came since then that this ward takes
local lag = {}         -- for /sf debug: how long after the total the last blow was told of

local function readTotal()
	local ok, v = pcall(UnitGetTotalAbsorbs, "player")
	if not ok then return 0 end
	if ns.isSecret(v) then return v end
	return tonumber(v) or 0
end

-- A secret cannot be calculated with. But on a status bar of one pixel for each point the filled part ends as far from the
-- left as the number says, and the width of a frame between two such ends is their difference. `from` is as long as the
-- smaller one of two numbers: its filled part is inside that of another bar.
local function makeScale()
	scale = CreateFrame("Frame", nil, root)
	scale:SetSize(2, 2)
	scale:SetPoint("BOTTOMLEFT", root, "BOTTOMLEFT", 0, 0)
	local function ruler()
		local r = CreateFrame("StatusBar", nil, scale)
		ns.Shield.hideFill(r)
		return r
	end
	scale.sum, scale.most, scale.from = ruler(), ruler(), ruler()
	for _, r in ipairs({ scale.sum, scale.most }) do
		r:SetSize(RULER, 1)
		r:SetPoint("BOTTOMLEFT", scale, "BOTTOMLEFT", -1, 0)
		r:SetMinMaxValues(-1, RULER - 1) -- (at 0 there is a filled part too, to hold on to)
	end
	scale.from:SetPoint("BOTTOMLEFT", scale, "BOTTOMLEFT", -1, 0)
	scale.from:SetPoint("TOPRIGHT", scale.most:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
	scale.part = CreateFrame("Frame", nil, scale)
	scale.part:SetPoint("BOTTOMLEFT", scale, "BOTTOMLEFT", 0, 0)
	scale.part:SetPoint("TOPRIGHT", scale.from:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
	scale.left = CreateFrame("Frame", nil, scale)
	scale.left:SetPoint("BOTTOMLEFT", scale.from:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
	scale.left:SetPoint("TOPRIGHT", scale.sum:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
end

-- Takes `part` out of `sum`, or as much of it as there is. Returns that, and what is left. Only in a job: the widths are
-- known when the game has laid the frames out.
local function split(sum, part)
	if not ns.isSecret(part) then
		if part <= 0 then return 0, sum end
		if not ns.isSecret(sum) then
			part = math.min(part, sum)
			return part, sum - part
		end
	end
	scale.sum:SetValue(sum)
	scale.most:SetValue(sum)
	scale.from:SetMinMaxValues(-1, sum)
	scale.from:SetValue(part)
	coroutine.yield()
	coroutine.yield()
	return scale.part:GetWidth(), scale.left:GetWidth()
end

-- The bar is as full as `amount` is of `top`, and the number is the amount
local function makeGauge(def)
	local g = { def = def }
	g.base = CreateFrame("Frame", nil, root)
	g.base:EnableMouse(false)
	g.bar = CreateFrame("StatusBar", nil, g.base)
	g.bar:SetOrientation("VERTICAL")
	ns.Shield.hideFill(g.bar)
	g.label = CreateFrame("Frame", nil, g.base) -- its opacity is the amount: none, and it cannot be seen
	g.label:SetAllPoints(g.base)
	g.label:SetFrameLevel(g.base:GetFrameLevel() + 20)
	g.label:SetAlpha(0)
	g.under = CreateFrame("Frame", nil, g.base) -- (the seconds are the game's and stay out of reach in a fight: this one does not)
	g.under:SetSize(2, 2)
	g.pill = g.label:CreateTexture(nil, "ARTWORK")
	g.pill:SetTexture(ns.TEX.timer_pill)
	g.number = g.label:CreateFontString(nil, "OVERLAY")
	g.number:SetFont(NUM_FONT, 12, "THICKOUTLINE")
	return g
end

-- The seconds are under the number, and in its place while the amount is not known
local function putTime(g, alone)
	local y = alone and 0 or -g.px * TIME_DOWN
	if g.timeAt == y or InCombatLockdown() and g.under:IsProtected() then return end
	g.timeAt = y
	g.under:ClearAllPoints()
	g.under:SetPoint("CENTER", g.base, "BOTTOM", 0, y)
end

local function drawAmount(g, w)
	g.bar:SetMinMaxValues(0, w.top)
	g.bar:SetValue(w.amount)
	g.number:SetFormattedText("%.0f", w.amount)
	if ns.isSecret(w.amount) then g.label:SetAlpha(w.amount) else g.label:SetAlpha(w.amount > 0 and 1 or 0) end
	putTime(g, false)
end

local function drawTime(g, w)
	g.bar:SetMinMaxValues(0, w.lasts)
	g.bar:SetValue(math.max(0, w.ends - GetTime()))
	g.label:SetAlpha(0)
	putTime(g, true)
end

-- A client that refuses one of these would do so at every hit: once is enough
local function attempt(what, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then ns.Core.log("ERROR (bar " .. what .. "): " .. (ns.isSecret(err) and "?" or tostring(err))) end
	return ok
end

local drawWard -- (below)

local function tickWard(base, elapsed)
	base.wait = (base.wait or 0) - elapsed
	if base.wait > 0 then return end
	base.wait = 0.05
	local g = base.gauge
	local w = wards[g.def.id]
	if not w or GetTime() > w.ends + 1 then
		wards[g.def.id] = nil
		drawWard(g)
	elseif not w.known or refused then
		drawTime(g, w)
	end
end

function drawWard(g)
	if not g.on then return end
	local w = wards[g.def.id]
	if not w then
		g.bar:SetMinMaxValues(0, 1) -- (one that is up and was never seen, after a /reload in a fight: the whole picture, and its time)
		g.bar:SetValue(1)
		g.label:SetAlpha(0)
		putTime(g, true)
	elseif not w.known or refused then
		drawTime(g, w)
	elseif not attempt("amount", drawAmount, g, w) then
		refused = true
		drawTime(g, w)
	end
	g.base.gauge = g
	g.base:SetScript("OnUpdate", w and tickWard or nil)
end

local function drawWards()
	for _, g in pairs(gauges) do drawWard(g) end
	ns.Shield.refresh() -- (what is the ward's is not the shield bar's)
end

-- Is there a ward, and how much of the total is not the ward's? That may be secret. Third and fourth, also without a ward:
-- whether it is known how much that was at first, and how much.
function Bars.underWard()
	local t = GetTime()
	for _, w in pairs(wards) do
		if not refused and t < w.ends and (w.known or landing and landing.who == w) then return true, others.amount, others.whole, others.top end
	end
	return false, 0, others.whole, others.top
end

local function takes(w, school) return bit.band(w.takes, school) ~= 0 end

-- Who pays for a blow of `school` before whom: the lowest first. Without a school nobody does.
local function rank(w, school)
	if not school or not takes(w, school) then return math.huge end
	if w.known and not ns.isSecret(w.amount) and w.amount <= 0 then return LATER * 3 end -- (it is known to have nothing)
	if w == others and settings.wardsFirst then return LATER * 2 end
	return w.since
end

-- Everyone in the total keeps what it had, as far as there is enough, and `first` has what is left; without it, the first
-- of those that pay for a blow of `school`
local function share(sum, first, school)
	local list, news = { others }, {}
	for _, w in pairs(wards) do
		if w.known or w == first then list[#list + 1] = w end
	end
	table.sort(list, function(a, b)
		if a == first or b == first then return b == first and a ~= first end
		return rank(a, school) > rank(b, school)
	end)
	for i = 1, #list - 1 do news[i], sum = split(sum, list[i].amount) end
	news[#list] = sum
	for i, w in ipairs(list) do w.amount, w.known = news[i], true end
end

local function othersGone()
	others.amount, others.takes, others.whole, othersUntil = 0, ANY, false, -10
	if next(wards) then ns.Shield.onOthers(nil) end
end

-- A blow took from the total. What got through means that nothing is left of those that take it.
local function strike(sum, blow)
	if not blow.through then
		share(sum, nil, blow.school)
		return
	end
	local rest
	local function spent(w) -- (one that was cast since then is a new one)
		return takes(w, blow.school) and (w.castAt or -10) < blow.at - (blow.school == 1 and HIT_LATE or 0)
	end
	for id, w in pairs(wards) do
		if spent(w) then wards[id] = nil elseif w.known then rest = w end
	end
	if spent(others) then othersGone() else rest = others end
	if rest then share(sum, rest) end
end

local function taken(school)
	if takes(others, school) then return true end
	for _, w in pairs(wards) do
		if w.known and takes(w, school) then return true end
	end
	return false
end

-- Books a change of the total
local function book(change)
	local t = change.at
	undo = nil
	for id, w in pairs(wards) do
		if t > w.ends + LANDS_AFTER then wards[id] = nil end
	end
	if change.who and (change.who == others or wards[change.who.id] == change.who) then
		share(change.total, change.who)
		change.who.top, change.who.whole = change.who.amount, true
	elseif change.blow and taken(change.blow.school) then
		strike(change.total, change.blow)
	else
		local ward
		for id, w in pairs(wards) do
			if t >= w.ends - LANDS_AFTER then wards[id] = nil elseif w.known then ward = w end -- (it ran out)
		end
		if math.abs(t - othersUntil) <= LANDS_AFTER then
			othersGone()
			share(change.total, ward or others)
		else
			undo = { total = change.total, at = t, until_ = othersUntil, amounts = { [others] = others.amount } }
			for _, w in pairs(wards) do
				if w.known then undo.amounts[w] = w.amount end
			end
			if t >= othersUntil then
				othersUntil, others.since, others.takes, others.whole = t + OTHERS_LAST, LATER + t, ANY, false
				if next(wards) then ns.Shield.onOthers(othersUntil) end
			end
			share(change.total, others)
		end
	end
	drawWards()
end

-- No change came with this blow. It may belong to the last one, which nothing explained then; or nobody absorbed any of it.
local function bookLate(blow)
	local known = undo
	if blow.through then
		strike(total, blow)
	elseif known and blow.school ~= 1 and blow.at >= known.at and blow.at - known.at <= HIT_LATE then
		undo = nil
		for w, amount in pairs(known.amounts) do w.amount = amount end
		if othersUntil ~= known.until_ and known.until_ < known.at then othersGone() end
		strike(known.total, blow)
	else
		return
	end
	drawWards()
end

-- The blow that was told of with this change, if there is one
local function blowOf(change)
	local best, gap, nth
	for i, blow in ipairs(blows) do
		local d = math.abs(blow.at - change.at)
		local fits = d <= (blow.at < change.at and NEAR or LONGEST)
		for k = 2, #changes do fits = fits and math.abs(blow.at - changes[k].at) >= d end -- (else it is the next one's)
		if fits and (not best or d < gap or d == gap and best.school == 1 and blow.school ~= 1) then best, gap, nth = blow, d, i end
	end
	if best then table.remove(blows, nth) end
	return best
end

local function start(fn, arg)
	job = coroutine.create(fn)
	return coroutine.resume(job, arg)
end

local function work()
	local t, change, blow = GetTime(), changes[1], blows[1]
	local ok, err = true, nil
	if job then
		ok, err = coroutine.resume(job)
	elseif blow and t >= blow.at + LONGEST and (not change or blow.at + LONGEST < change.at) then
		table.remove(blows, 1)
		ok, err = start(bookLate, blow)
	elseif change then
		if not change.who then
			if t < change.at + NEAR then return end
			change.blow = blowOf(change)
			if not change.blow and landing and change.at >= landing.at - LANDED_BEFORE and change.at <= landing.at + LANDS_AFTER
				and not (change.at < landing.at and changes[2]) then
				change.who, landing = landing.who, nil
			elseif not change.blow and t < change.at + LONGEST then
				return
			end
		end
		table.remove(changes, 1)
		ok, err = start(book, change)
	elseif not blow then
		scale:SetScript("OnUpdate", nil)
	end
	if not ok then
		refused, changes, blows = true, {}, {}
		ns.Core.log("ERROR (bar amounts): " .. (ns.isSecret(err) and "?" or tostring(err)))
		drawWards()
	end
	if job and coroutine.status(job) == "dead" then job = nil end
end

local function wake()
	if scale and not refused then scale:SetScript("OnUpdate", work) end
end

local function wardOf(spellId)
	for _, g in pairs(gauges) do
		if g.def.ids[spellId] then return g.def end
	end
end

-- Which of two shields does the game take from when a blow fits both? Two readings of the buffs tell, when blows for the
-- ward came between them, both are still there, and the ward is the later one.
local function learn(id, left, rest)
	local w = wards[id]
	if not exact or not struck[id] or not w or w.since <= others.since or rest <= 0 or not exact[id] or exact[SIZE.id] <= 0 then return end
	local first
	if left < exact[id] then first = true elseif rest < exact[SIZE.id] then first = false else return end
	if settings.wardsFirst ~= first then
		settings.wardsFirst = first
		ns.Core.log(("shields: %s, cast last, %s"):format(id, first and "is used first all the same" or "waits for the one before it"))
	end
end

-- What the buffs say, where they can be read
local function readWards(buffs)
	local found, sum, whole, ends, mask, since, told = {}, 0, 0, -10, 0, math.huge, true
	for i = 1, #buffs do
		local b = buffs[i]
		local spell, potion = b.spellId and ns.SHIELD_SPELLS[b.spellId], b.spellId and ns.ITEM_ABSORBS[b.spellId]
		if spell or potion then
			if b.amount then
				local fresh = b.duration > 0 and b.expirationTime - GetTime() > b.duration - 1
				sizes[b.spellId] = fresh and b.amount or math.max(sizes[b.spellId] or 0, b.amount)
			end
			b.since = b.instance or b.expirationTime - b.duration
			local def = wardOf(b.spellId)
			if def then
				found[def.id] = b
			else
				ends = math.max(ends, b.expirationTime > 0 and b.expirationTime or math.huge)
				sum, whole, told = sum + (b.amount or 0), whole + (sizes[b.spellId] or 0), told and b.amount ~= nil
				mask, since = bit.bor(mask, potion or ANY), math.min(since, b.since)
			end
		end
	end
	for id, b in pairs(found) do
		if b.amount and told then learn(id, b.amount, sum) end
	end
	exact, struck = told and { [SIZE.id] = sum } or nil, {}
	changes, blows, landing, undo, job = {}, {}, nil, nil, nil
	othersUntil = ends
	others.since, others.takes = ends > 0 and since or 0, ends > 0 and mask or ANY
	if told then others.amount, others.top, others.whole = sum, whole, whole > 0 end
	for id, g in pairs(gauges) do
		local b = found[id]
		wards[id] = b and {
			id = id, ends = b.expirationTime, lasts = b.duration > 0 and b.duration or g.def.lasts, takes = g.def.school, since = b.since,
			amount = b.amount, known = b.amount ~= nil, top = b.amount and math.max(1, sizes[b.spellId]) or nil,
		} or nil
		if exact then exact[id] = b and b.amount end
	end
	if not told then -- (what the wards leave of the total)
		changes[1] = { total = total, at = GetTime(), who = others }
		wake()
	end
end

-- The player has cast a spell
function Bars.onCast(spellId)
	local t = GetTime()
	for _, bar in ipairs(Bars.of(ns.Core.playerClass())) do
		if bar.ids[spellId] then came(bar.id, t + (bar.lasts or LONG)) end
	end
	local spell = ns.SHIELD_SPELLS[spellId]
	if next(gauges) == nil or not spell or spell.ally then return end
	local def, w = wardOf(spellId), others
	exact = nil
	if def then
		w = wards[def.id]
		if not w or t >= w.ends then w = { id = def.id, since = LATER + t, takes = def.school } end
		wards[def.id] = w
		w.ends, w.lasts = t + def.lasts, def.lasts
	else
		if t >= othersUntil then others.since = LATER + t end
		others.takes, othersUntil = ANY, math.max(othersUntil, t + spell.lasts)
	end
	w.castAt = t
	landing = { who = w, at = t }
	wake()
	drawWards()
end

-- The total changed
function Bars.onAbsorb()
	if next(gauges) == nil then return end
	total, changedAt = readTotal(), GetTime()
	changes[#changes + 1] = { total = total, at = changedAt }
	wake()
end

local function shieldSpent()
	spentEnds = shieldEnds
	gone(SIZE.id)
end

-- A blow landed, all of it absorbed or not: what that tells of who is used up, long before its time is over
local function blowTold(absorbed, school)
	local t, mana = GetTime(), false
	for _, bar in ipairs(Bars.of(ns.Core.playerClass())) do
		local fits = bar.uncounted and school == 1 or bar.school and bit.band(school, bar.school) ~= 0
		if fits and not absorbed then gone(bar.id) end
		mana = mana or fits and bar.uncounted and isUp(bar.id)
	end
	if not isUp(SIZE.id) then return end
	if not absorbed then
		shieldSpent()
	elseif mana then -- a Mana Shield comes last and is not in the total: if that did not change, it was the Mana Shield alone
		C_Timer.After(0.4, function()
			if ns.Shield.changedAt() < t - HIT_LATE then shieldSpent() end
		end)
	end
end

-- The player was hit (UNIT_COMBAT: how much is secret, the rest is not)
function Bars.onHit(action, flag, school)
	if action ~= "WOUND" or ns.isSecret(flag) or ns.isSecret(school) or type(school) ~= "number" then return end
	local absorbed, through = flag == "ABSORB", GOT_THROUGH[flag or ""]
	if not absorbed and not through then return end
	blowTold(absorbed, school)
	if next(gauges) == nil then return end
	local t = GetTime()
	if t - changedAt < 2 then lag[school == 1 and "weapon" or "spell"] = t - changedAt end
	for id, g in pairs(gauges) do struck[id] = struck[id] or bit.band(g.def.school, school) ~= 0 end
	blows[#blows + 1] = { school = school, through = through, at = t }
	wake()
end

-- ---------------------------------------------------------------------------------------------
-- WoW Forever: the game's own buttons

local formatters = {}
local function formatter(format)
	if formatters[format] == nil then
		formatters[format] = false
		if C_StringUtil and C_StringUtil.CreateNumericRuleFormatter then
			local ok, f = pcall(C_StringUtil.CreateNumericRuleFormatter)
			if ok and f and f.AddBreakpoint then
				local up = Enum and Enum.NumericRuleFormatRounding and Enum.NumericRuleFormatRounding.Up or 0
				if pcall(f.AddBreakpoint, f, { threshold = 0, step = 1, rounding = up, format = format }) then formatters[format] = f end
			end
		end
	end
	return formatters[format] or nil
end

-- Which text of a button the game writes the seconds in, and how
local function writeSeconds(btn, text)
	local format = Bars.secondsFormat()
	if looks[text] == format then return end
	btn:SetDurationText(text, { textFormatter = formatter(format) })
	looks[text] = format
end

-- Only once: which of its numbers the game writes where. The parts are those of the addon's own template (Templates.xml).
local function makeLook(btn, bar)
	local item = btn.pulsableItem.applicationBar
	local look = {
		bar = item.durationBar, ghost = item.ghostTexture, tex = item.customTexture, mask = item.durationMask,
		number = item.durationText, pill = item.durationBg, icon = item.buffIcon,
	}
	if btn.EnableMouse then btn:EnableMouse(false) end
	look.bar:SetOrientation("VERTICAL")
	if bar.charges then
		btn:SetApplicationBar(look.bar, { minApplications = 0, maxApplications = bar.charges })
		btn:SetApplicationCount(look.number, { formatter = formatter("%.0f") })
		if bar.lasts then
			look.time = item:CreateFontString(nil, "OVERLAY")
			look.time:SetFont(NUM_FONT, 12, "THICKOUTLINE")
		end
	elseif gauges[bar.id] then
		local g = gauges[bar.id]
		look.base, look.bar, look.number, look.pill, look.time, look.under = g.base, g.bar, g.number, g.pill, item.durationText, g.under
		item.durationBg:Hide()
	else
		btn:SetDurationBar(look.bar, { direction = Enum and Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1 })
		btn:SetDurationText(look.number, { textFormatter = formatter("%.0fs") })
	end
	look.mask:SetTexture(ns.TEX.mask_v, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	look.tex:AddMaskTexture(look.mask)
	look.mask:Show()
	look.ghost:Show()
	look.tex:Show()
	return look
end

-- The game's buttons cannot be touched in a fight. What they hang on is ours, and takes them along.
local function putStand(m)
	local f = stands[m.id]
	if not f then
		f = CreateFrame("Frame", nil, root)
		f:SetSize(10, 10)
		f:EnableMouse(false)
		stands[m.id] = f
	end
	if InCombatLockdown() and f:IsProtected() then -- (a client that sees it another way: after the fight)
		pending = true
		return f
	end
	local x, y, size = P.ownPlace(settings, m.id, m.side, Bars.nth(m.id) or m.nth)
	f:ClearAllPoints()
	f:SetPoint("CENTER", root, "CENTER", x, y)
	return f, size
end

local function dressButton(btn, shown)
	local look = looks[shown.id] or makeLook(btn, shown.bar)
	looks[shown.id] = look
	if look.time then writeSeconds(btn, look.time) end
	local stand, size = putStand(shown)
	if gauges[shown.id] then gauges[shown.id].px = pixels(size) end
	for _, f in ipairs({ btn, look.base }) do
		f:ClearAllPoints()
		f:SetPoint("CENTER", stand, "CENTER", 0, 0)
	end
	dress(look, btn, shown.bar, shown.side, size)
end

-- The shield bar has its shields under it: the seconds that are left of each, in its icon if those are shown. The wards have
-- bars of their own.
-- What the class casts itself comes first, the shields of others share the place beside it.
local function shieldIcons(class)
	local list, others = {}, { id = "shield_others", spellIds = {} }
	for _, spell in ipairs(ns.SHIELD_LIST) do
		if not spell.extra then
			if spell.class == class then
				list[#list + 1] = { id = "shield_" .. (#list + 1), spellIds = spell }
			else
				for _, id in ipairs(spell) do others.spellIds[#others.spellIds + 1] = id end
			end
		end
	end
	list[#list + 1] = others
	return list
end

local function dressShieldIcon(btn, nth)
	local item = btn.pulsableItem.applicationBar
	if not looks[btn] then
		looks[btn] = true
		if btn.EnableMouse then btn:EnableMouse(false) end
		btn:SetIcon(item.buffIcon)
		for _, part in ipairs({ "ghostTexture", "customTexture", "durationMask", "durationBg" }) do item[part]:Hide() end
	end
	writeSeconds(btn, item.durationText)
	local side = settings.shieldSide == "RIGHT" and "RIGHT" or "LEFT"
	local stand, size = putStand({ id = SIZE.id, side = side, nth = 1 })
	local px = pixels(size)
	btn:SetSize(px * 1.5, 2)
	btn:ClearAllPoints()
	-- (towards the character: on the other side the next bar may stand)
	btn:SetPoint("BOTTOM", stand, "CENTER", (nth - 1) * px * 1.65 * (side == "LEFT" and 1 or -1), -math.floor(SIZE.h * size + 0.5) / 2)
	Bars.dressIcon(item.buffIcon, item.durationText, btn, px, settings.shieldText ~= false and -px * 0.85 or 0)
end

local function addButton(id, spellIds)
	local ids, any = {}, false
	for _, spellId in ipairs(spellIds) do
		if ns.AuraEngine.clientKnowsSpellId(spellId) then ids[spellId], any = true, true end
	end
	if not any then return end
	local ok, btn = pcall(container.AddAuraSlot, container, "sf_" .. id, "HELPFUL", {
		templateNames = { "SpellForeverAuraSlotTemplate" },
		initializeFrame = function(b) buttons[id] = b end,
		sortMethod = AuraContainerSortMethod and AuraContainerSortMethod.ExpirationOnly,
		sortDirection = AuraContainerSortDirection and AuraContainerSortDirection.Reverse,
		candidateFilters = { includeSpellIDs = ids },
	})
	if ok and type(btn) == "table" then buttons[id] = btn end
end

-- Every button as the settings want it. Not in a fight, nor while the game holds its buttons back: after it.
local function setUpButtons()
	pending = ns.hasNativeBlizzOverlays() and (not ns.AuraEngine.isActive() or held()) -- (a login in a fight: no engine yet)
	if pending or not ns.AuraEngine.isActive() then return end
	local class = ns.Core.playerClass()
	if not container then
		root = root or CreateFrame("Frame", "SpellForeverBars", UIParent)
		root:SetSize(10, 10)
		root:SetPoint("CENTER", ns.Camera.view(), "CENTER", 0, 0)
		root:SetFrameStrata("MEDIUM")
		root:EnableMouse(false)
		root:SetAlpha(0)
		ns.Camera.add(root)
		container = ns.AuraEngine.createContainer("SpellForeverBarsContainer", "player", root)
		if not container then return end
		mode = false -- (the next render draws it again, without our own frames)
		if ns.Shield.supported() then
			total = readTotal()
			others.amount = total
			makeScale()
		end
		for _, bar in ipairs(Bars.of(class)) do
			addButton(bar.id, bar.spellIds)
			if buttons[bar.id] and showsAmount(bar) then gauges[bar.id] = makeGauge(bar) end
		end
		if ns.Shield.supported() then
			for _, icon in ipairs(shieldIcons(class)) do addButton(icon.id, icon.spellIds) end
		end
	end
	local on = {}
	for _, shown in ipairs(Bars.shown(settings, class)) do
		if buttons[shown.id] then on[shown.id] = attempt(shown.id, dressButton, buttons[shown.id], shown) end
	end
	if ns.Shield.enabled(settings, class) and Bars.showsTime(settings) then
		for nth, icon in ipairs(shieldIcons(class)) do
			if buttons[icon.id] then on[icon.id] = attempt(icon.id, dressShieldIcon, buttons[icon.id], nth) end
		end
	end
	for id in pairs(buttons) do pcall(container.SetAuraSlotEnabled, container, "sf_" .. id, on[id] == true) end
	for id, g in pairs(gauges) do
		g.on = on[id] == true
		g.base:SetShown(g.on)
	end
	drawWards()
end

-- ---------------------------------------------------------------------------------------------
-- Our own frames

-- The seconds: in the icon, or under the number, where that is something else
local function tick(f)
	local t, look = f.data, f.look
	local left = t.lasts > 0 and math.max(0, t.ends - GetTime()) or 0
	local number = f.counts == nil
	if number then
		look.bar:SetMinMaxValues(0, t.lasts > 0 and t.lasts or 1)
		look.bar:SetValue(t.lasts > 0 and left or 1)
	end
	local s = t.lasts > 0 and (number and "%.0fs" or Bars.secondsFormat()):format(math.ceil(left)) or ""
	if f.said ~= s then
		f.said = s
		if number then look.number:SetText(s) else look.time:SetText(s) end
	end
end

local function makeFrame()
	local f = CreateFrame("Frame", nil, UIParent)
	f:SetFrameStrata("MEDIUM")
	f:EnableMouse(false)
	f:Hide()
	ns.Camera.add(f)
	local look = {
		bar = CreateFrame("StatusBar", nil, f), ghost = f:CreateTexture(nil, "BACKGROUND"), tex = f:CreateTexture(nil, "ARTWORK"),
		mask = f:CreateMaskTexture(), pill = f:CreateTexture(nil, "ARTWORK", nil, 1), icon = f:CreateTexture(nil, "ARTWORK", nil, 2),
		number = f:CreateFontString(nil, "OVERLAY"), time = f:CreateFontString(nil, "OVERLAY"),
	}
	look.bar:SetOrientation("VERTICAL")
	look.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	look.bar:SetStatusBarColor(1, 1, 1, 0)
	look.ghost:SetAllPoints(f)
	look.tex:SetAllPoints(f)
	look.mask:SetTexture(ns.TEX.mask_v, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	look.tex:AddMaskTexture(look.mask)
	look.pill:SetTexture(ns.TEX.timer_pill)
	f.look = look
	return f
end

local function showFrame(shown, data)
	local f = frames[shown.id]
	if not f then
		f = makeFrame()
		frames[shown.id] = f
	end
	local x, y, size, placed = P.ownPlace(settings, shown.id, shown.side, mode ~= "example" and Bars.nth(shown.id) or shown.nth)
	if not f.following then
		f:ClearAllPoints()
		if placed then
			f:SetPoint("CENTER", ns.Camera.view(), "CENTER", x, y)
		else -- with the group of proc pictures, also while that is dragged
			f:SetPoint("CENTER", ns.Camera.middle(), "CENTER", x - (settings.overlayOffsetX or 0), y - (settings.overlayOffsetY or 0))
		end
	end
	local look = f.look
	dress(look, f, shown.bar, shown.side, size)
	f.data, f.said = data, nil
	f.counts = shown.bar.charges and data.count or data.amount -- (nil: the number is the time)
	if f.counts then
		look.bar:SetMinMaxValues(0, shown.bar.charges or data.size)
		look.bar:SetValue(f.counts)
		look.number:SetText(f.counts)
	end
	look.time:SetShown(f.counts ~= nil and shown.bar.lasts ~= nil and Bars.showsTime(settings))
	f:SetScript("OnUpdate", not data.still and tick or nil)
	tick(f)
	f:Show()
end

local function exampleOf(bar)
	local data = { ends = 0, lasts = 0, still = true }
	if bar.lasts then data.ends, data.lasts = GetTime() + bar.lasts * 0.7, bar.lasts end
	if bar.charges then data.count = math.max(1, math.ceil(bar.charges * 0.65)) end
	if showsAmount(bar) then data.amount, data.size = 520, 800 end
	return data
end

local function drawFrames(class)
	local want = {}
	if mode then
		for _, shown in ipairs(Bars.shown(settings, class)) do
			local data
			if mode == "example" then
				data = exampleOf(shown.bar)
			elseif not container then
				data = now[shown.id]
			end
			if data then
				want[shown.id] = true
				showFrame(shown, data)
			end
		end
	end
	for id, f in pairs(frames) do
		if not want[id] then f:Hide() end
	end
end

-- Somebody has another place in the row
function arrange()
	ns.Shield.move()
	if container then
		for _, m in ipairs(members(settings)) do
			if stands[m.id] then putStand(m) end
		end
	elseif mode == "live" then
		drawFrames(shownClass)
	end
end

-- The player's buffs were read again. `readable`: the game does not hide them now.
function Bars.onAuras(buffs, readable)
	if readable then readRow(buffs) end
	if container then
		if next(gauges) == nil then return end
		if readable then
			total = readTotal()
			readWards(buffs)
			drawWards()
		end
		return
	end
	wipe(now)
	for _, bar in ipairs(Bars.of(ns.Core.playerClass())) do
		for i = 1, #buffs do
			local b = buffs[i]
			if b.spellId and bar.ids[b.spellId] and (not now[bar.id] or b.expirationTime > now[bar.id].ends) then
				now[bar.id] = { ends = b.expirationTime or 0, lasts = b.duration or 0, count = math.max(1, b.stacks or 0) }
				if b.amount and showsAmount(bar) then
					sizes[b.spellId] = math.max(sizes[b.spellId] or 1, b.amount)
					now[bar.id].amount, now[bar.id].size = b.amount, sizes[b.spellId]
				end
			end
		end
	end
	if mode == "live" then drawFrames(shownClass) end
end

-- ---------------------------------------------------------------------------------------------

-- Core.changed, and Edit Mode closed
function Bars.applySettings(s)
	settings = s
	for _, f in pairs(frames) do f.following = nil end
	seat()
	setUpButtons()
	mode = false -- (the next render draws it again)
end

-- `state`: "live", "example" (Edit Mode, the live preview) or nil for hidden. `class`: whose bars.
function Bars.render(state, class)
	if pending and not held() then setUpButtons() end
	if state == mode and class == shownClass then return end
	mode, shownClass = state, class
	if root then root:SetAlpha(state == "live" and 1 or 0) end
	drawFrames(class)
end

-- Its box in Edit Mode is dragged
function Bars.follow(id, box)
	local f = frames[id]
	if not f then return end
	ns.Camera.stopPreview()
	f.following = true
	f:ClearAllPoints()
	f:SetPoint("CENTER", box, "CENTER", 0, 0)
end

-- For /sf debug
function Bars.state()
	local n, said = 0, ""
	for id, until_ in pairs(up) do
		if until_ > GetTime() then said = said .. (" %s:%s"):format(id, tostring(Bars.nth(id))) end
	end
	for _ in pairs(buttons) do n = n + 1 end
	for id, w in pairs(wards) do
		local secret = w.known and ns.isSecret(w.amount)
		said = said .. (" %s=%s"):format(id, (not w.known or refused) and "time" or secret and "secret" or ("%.0f"):format(w.amount))
	end
	for what, t in pairs(lag) do said = said .. (" %s told after %.2fs"):format(what, t) end
	if settings.wardsFirst ~= nil then said = said .. " wardsFirst=" .. tostring(settings.wardsFirst) end
	return ("%s %s buttons=%d pending=%s refused=%s%s"):format(tostring(mode or "hidden"), container and "game" or "own", n, tostring(pending),
		tostring(refused), said)
end
