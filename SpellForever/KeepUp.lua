local _, ns = ...

-- What you keep up and pay for again when you press it too early: a warrior's Battle Shout, a rogue's Slice and Dice, a
-- shaman's totems. The button counts down like a spell on cooldown until some seconds before the end, then it lights up.
-- Only the button, and no key is locked: an early press can be right (a totem at a new place, a friend who just came near).
--
-- WoW Forever hides buffs and totems from addons in a fight, the player's own casts it does not. So the time is counted from
-- the cast, by the durations in the game's data, and what can be read has the last word. Classic Era has other durations and
-- hides nothing: there it is only read.
local KeepUp = {}
ns.KeepUp = KeepUp

local SLICE_TALENT = 14165 -- Improved Slice and Dice: 15% longer for each of its 3 ranks
local MAGMA_TALENT = 16086 -- Trial by Fire: Magma Totem lasts 10 seconds longer for each of its 2 ranks
local MAGMA = 8190
local RECALL = { [36936] = true, [39104] = true, [1323420] = true } -- Totemic Recall
local FIRE, EARTH, WATER, AIR = 1, 2, 3, 4 -- (the game's totem slots: a new totem replaces the one in its slot)

-- { name, slot, seconds, icon, the button's spells }. With `ids` alone: it only takes the slot. It is free or has a cooldown
-- of its own, whose number the game shows itself.
local TOTEMS = {
	{ "Searing Totem", FIRE, 30, 135825, 3599, 6363, 6364, 6365, 10437, 10438 },
	{ "Magma Totem", FIRE, 20, 135826, 8190, 10585, 10586, 10587 },
	{ "Flametongue Totem", FIRE, 300, 136040, 8227, 8249, 10526, 16387 },
	{ "Frost Resistance Totem", FIRE, 300, 135866, 8181, 10478, 10479 },
	{ "Strength of Earth Totem", EARTH, 300, 136023, 8075, 8160, 8161, 10442, 25361 },
	{ "Stoneskin Totem", EARTH, 300, 136098, 8071, 8154, 8155, 10406, 10407, 10408 },
	{ "Tremor Totem", EARTH, 300, 136108, 8143 },
	{ "Mana Spring Totem", WATER, 300, 136053, 5675, 10495, 10496, 10497 },
	{ "Healing Stream Totem", WATER, 300, 135127, 5394, 6375, 6377, 10462, 10463 },
	{ "Fire Resistance Totem", WATER, 300, 135832, 8184, 10537, 10538 },
	{ "Windfury Totem", AIR, 300, 136114, 8512, 10613, 10614 },
	{ "Grace of Air Totem", AIR, 300, 136046, 8835, 10627, 25359 },
	{ "Nature Resistance Totem", AIR, 300, 136061, 10595, 10600, 10601 },
	{ "Windwall Totem", AIR, 300, 136022, 15107, 15111, 15112 },
	{ slot = FIRE, ids = { 1535, 8498, 8499, 11314, 11315, 8264, 1302352 } }, -- Fire Nova, Lava Spout
	{ slot = EARTH, ids = { 2484, 1213480, 5730, 6390, 6391, 6392, 10427, 10428 } }, -- Earthbind, Stoneclaw
	{ slot = WATER, ids = { 8166, 8170, 16190, 17354, 17359, 1325256 } }, -- Poison and Disease Cleansing, Mana Tide
	{ slot = AIR, ids = { 8177, 6495 } }, -- Grounding, Sentry
}
local SEARING = { [6363] = 35, [6364] = 40, [6365] = 45, [10437] = 50, [10438] = 55 }

local function spell(id, name, color, ...)
	return { id = "keep_" .. id, name = name, color = color, spellIds = { ... }, glowSpellIds = { ... }, glowSpellNames = { name } }
end

-- One for each class, with one row in the settings and its choices in db.keepUp[id]
KeepUp.LIST = {
	{ id = "shout", class = "WARRIOR", name = "Battle Shout", nameTr = "Battle Shout", icon = "Interface\\Icons\\Ability_Warrior_BattleShout",
		spells = { spell("shout", "Battle Shout", { 1.00, 0.45, 0.25 }, 6673, 5242, 6192, 11549, 11550, 11551, 25289) } },
	{ id = "slice", class = "ROGUE", name = "Slice and Dice", nameTr = "Slice and Dice", icon = "Interface\\Icons\\Ability_Rogue_SliceDice",
		spells = { spell("slice", "Slice and Dice", { 1.00, 0.82, 0.20 }, 5171, 6774) } },
	{ id = "totem", class = "SHAMAN", name = "Totems", nameTr = "Totemler", icon = "Interface\\Icons\\Spell_Nature_StrengthOfEarthTotem02", spells = {} },
}
local bySpell, byIcon = {}, {} -- the spell of the button; `slot`: which countdown it has
for _, keep in ipairs(KeepUp.LIST) do
	for _, one in ipairs(keep.spells) do
		one.slot = keep.id
		for _, id in ipairs(one.spellIds) do bySpell[id] = one end
	end
end
for i, t in ipairs(TOTEMS) do
	local one = t.ids and { slot = "totem" .. t.slot, none = true, spellIds = t.ids } or spell("totem" .. i, t[1], { 0.40, 0.75, 1.00 }, unpack(t, 5))
	if not one.none then
		one.slot, one.lasts = "totem" .. t[2], t[3]
		byIcon[t[4]] = one
		table.insert(KeepUp.LIST[3].spells, one)
	end
	for _, id in ipairs(one.spellIds) do bySpell[id] = one end
end

local mine            -- the entry of the player's class
local up = {}         -- [slot] = { one, start, ends, cast = when we saw the cast, seen = the game has shown it, points = spent on it }
local ranks           -- [spell ID of a talent] = its rank. nil: the game does not tell
local points, pointsAt = nil, 0 -- combo points when the finisher was sent
local sliceFactor     -- how much longer it is than the table says, as last read
local lights = {}

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
local function number(v) return not isSecret(v) and type(v) == "number" and v or nil end
local function options() local db = ns.Core.db() return db, db and mine and db.keepUp[mine.id] end

-- Classic Era hides nothing and has other durations
local function counts() return (tonumber(GetBuildInfo and select(4, GetBuildInfo())) or 0) >= 16000 end

-- When to press again. A short one (Slice and Dice with one point) keeps two thirds of its time for the countdown.
local function due(u, opt) return u.ends - math.min(opt.again, (u.ends - u.start) / 3) end

local function wake(at)
	local wait = at - GetTime()
	if wait > 0 and C_Timer and C_Timer.After then C_Timer.After(wait + 0.02, function() pcall(ns.Core.evaluate) end) end
end

local function show(slot)
	local db, opt = options()
	local u = up[slot]
	if u and opt and opt.on and db.enabled ~= false and GetTime() < u.ends then
		local at = due(u, opt)
		wake(at)
		wake(u.ends)
		if GetTime() < at then return ns.Glow.countdown(slot, u.one, u.start, at - u.start) end
	end
	ns.Glow.countdown(slot, nil)
end

local function set(slot, one, start, ends, cast)
	local u = up[slot]
	if not one then
		up[slot] = nil
		if u then show(slot) end
		return
	end
	if u and u.one == one and math.abs(u.ends - ends) < 0.3 then
		u.seen = u.seen or not cast
		return
	end
	up[slot] = { one = one, start = start, ends = ends, cast = cast or u and u.one == one and u.cast, seen = not cast,
		points = not cast and u and u.one == one and u.points or nil }
	show(slot)
end

-- (the game shows a buff or a totem a moment after the cast)
local function justCast(u) return u.cast and not u.seen and GetTime() - u.cast < 1.5 end

local function readPoints()
	local v
	if GetComboPoints then
		local ok, n = pcall(GetComboPoints, "player", "target")
		v = ok and number(n)
	end
	if not v and UnitPower then
		local ok, n = pcall(UnitPower, "player", 4)
		v = ok and number(n)
	end
	return v and v >= 1 and v <= 5 and v or nil
end

-- Every talent the player has, and its rank. One with several ranks is one spell on WoW Forever.
local function scanTalents()
	local config = C_ClassTalents.GetActiveConfigID()
	local info = config and C_Traits.GetConfigInfo(config)
	local found, nodes = {}, 0
	for _, tree in ipairs(info and info.treeIDs or {}) do
		for _, id in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
			local node = C_Traits.GetNodeInfo(config, id)
			if node then nodes = nodes + 1 end
			local rank = node and node.activeEntry and number(node.activeRank)
			if rank and rank > 0 then
				local entry = C_Traits.GetEntryInfo(config, node.activeEntry.entryID)
				local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
				local spellId = def and number(def.spellID)
				if spellId then found[spellId] = rank end
			end
		end
	end
	return nodes > 0 and found or nil
end

-- 0: not learned. nil: learned, but the game does not tell how far
local function rankOf(talent)
	if ranks then return ranks[talent] or 0 end
	local ok, known = pcall(IsPlayerSpell or function() end, talent)
	return ok and not isSecret(known) and not known and 0 or nil
end

local function sliceLasts()
	if not (points and GetTime() - pointsAt < 3) then return nil end
	local rank = rankOf(SLICE_TALENT)
	local factor = sliceFactor or rank and 1 + 0.15 * rank
	return factor and (6 + 3 * points) * factor
end

local function totemLasts(one, spellId)
	if one ~= bySpell[MAGMA] then return SEARING[spellId] or one.lasts end
	local rank = rankOf(MAGMA_TALENT)
	return rank and one.lasts + 10 * rank
end

local function readTotem(slot)
	if not (mine and mine.id == "totem" and GetTotemInfo) then return end
	local ok, _, name, start, long, icon, _, id = pcall(GetTotemInfo, slot)
	start, long = number(start), number(long)
	if not ok or isSecret(name) or not (start and long) then return end -- (hidden: the clock goes on)
	local key = "totem" .. slot
	local u = up[key]
	if long <= 0 then
		if u and not justCast(u) then set(key, nil) end
		return
	end
	-- (the one before it, a moment after the cast)
	if u and justCast(u) and start < u.start - 1 then return end
	local one = number(id) and bySpell[id] or number(icon) and byIcon[icon]
	if one and not one.none and one.slot == key then set(key, one, start, start + long) else set(key, nil) end
end

function KeepUp.of(class)
	for _, keep in ipairs(KeepUp.LIST) do if keep.class == class then return keep end end
end

-- At login: whose they are
function KeepUp.init(class)
	mine = KeepUp.of(class)
	KeepUp.onTalents()
end

function KeepUp.onTalents()
	if not (mine and C_Traits and C_ClassTalents) then return end
	local ok, found = pcall(scanTalents)
	if not (ok and found) then return end
	if ranks and ranks[SLICE_TALENT] ~= found[SLICE_TALENT] then sliceFactor = nil end
	ranks = found
end

-- The spells whose buttons it looks for (Core.lua finds their names in the client's language)
function KeepUp.spells() return mine and mine.spells or {} end

-- A finisher is on its way: its points are gone once it is cast
function KeepUp.onSent(spellId)
	if not (mine and mine.id == "slice") or isSecret(spellId) or not bySpell[spellId] then return end
	points, pointsAt = readPoints(), GetTime()
end

function KeepUp.onCast(spellId)
	if not mine or not counts() then return end
	if mine.id == "totem" and RECALL[spellId] then
		for slot = 1, 4 do set("totem" .. slot, nil) end
		return ns.Core.evaluate()
	end
	local one = bySpell[spellId]
	if not one or (one.slot ~= mine.id and mine.id ~= "totem") then return end
	local lasts
	if mine.id == "shout" then lasts = 180 elseif mine.id == "slice" then lasts = sliceLasts() elseif not one.none then lasts = totemLasts(one, spellId) end
	local t = GetTime()
	-- (without the points no one knows how long it lasts: no number rather than a wrong one)
	if lasts then set(one.slot, one, t, t + lasts, t) else set(one.slot, nil) end
	if mine.id == "slice" and up.slice then up.slice.points = points end
	ns.Core.evaluate()
end

function KeepUp.onAuras(buffs, readable)
	if not (mine and readable) or mine.id == "totem" then return end
	local u = up[mine.id]
	for _, aura in ipairs(buffs) do
		local id, ends, long = number(aura.spellId), number(aura.expirationTime), number(aura.duration)
		local one = id and bySpell[id]
		if one and one.slot == mine.id and ends and long and long > 0 then
			-- (the one before it, a moment after the cast)
			if u and justCast(u) and ends - long < u.start - 1 then return end
			if u and u.points and u.one == one and math.abs(ends - long - u.cast) < 1 then
				sliceFactor = long / (6 + 3 * u.points)
			end
			return set(mine.id, one, ends - long, ends)
		end
	end
	if u and not justCast(u) then set(mine.id, nil) end
end

function KeepUp.onTotem(slot)
	if not (mine and mine.id == "totem") then return end
	if slot and number(slot) then readTotem(slot) else for i = 1, 4 do readTotem(i) end end
	ns.Core.evaluate()
end

-- Dead, or in another place: totems stay behind
function KeepUp.forget()
	for slot in pairs(up) do
		up[slot] = nil
		ns.Glow.countdown(slot, nil)
	end
	for i = 1, 4 do readTotem(i) end
end

function KeepUp.applySettings()
	for slot in pairs(up) do show(slot) end
end

-- What Glow.apply lights besides the procs: the buttons whose last seconds run
function KeepUp.lights(inFight)
	wipe(lights)
	local db, opt = options()
	if not (opt and opt.on) or db.enabled == false or (db.combatOnly and not inFight) then return lights end
	local t = GetTime()
	for _, u in pairs(up) do
		if t < u.ends and t >= due(u, opt) then
			lights[#lights + 1] = { showGlow = true, urgent = false, rule = u.one, glowRule = u.one, color = u.one.color }
		end
	end
	return lights
end
