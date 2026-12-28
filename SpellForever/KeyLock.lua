local ADDON, ns = ...

-- The key of a paladin's Seal casts nothing while the Seal has time left: cast again, it costs its mana for nothing. It opens
-- db.sealAgain seconds before the end, when the frame and the button light up (Data.lua, pressAgain).
--
-- In a fight the game tells no key whether a buff is on or how long it lasts. Two things of its own make up for it:
--   /castsequence reset=N <Seal>, null: goes on to its empty second step only when the cast has worked, so a cast that failed
--     locks nothing. But each press starts its N seconds anew: whoever keeps pressing would never get out.
--   RegisterAutoHide: hides a frame so many seconds after the pointer has left it, in a fight too. The first press puts such frames
--     under the pointer (the clock). When one is gone the keys go on to another writing of the sequence, which the game counts by
--     itself: open, however often they were pressed.
-- The game counts only when it has seen the pointer on the frame first. A pointer on the move is off a tiny one before the game
-- looks, and that lock never opened (seen in a fight on 2026-12-28); so there are bigger ones around it, and the first to end opens.
-- The clock starts with the first move of the mouse. While that has not come the lock is no good, so it gives way after STILL
-- presses. With the held key (Alt) it always casts.
--
-- The key on the game's bars stays the player's: here it gets an override that clicks a button of ours with the sequence. Where
-- anything about it is in doubt there is no override, and the key does what it always did.
local KeyLock = {}
ns.KeyLock = KeyLock

KeyLock.OPENS = { 3, 5, 10 }
KeyLock.HOLD = { "ALT", "SHIFT", "CTRL" }

local STILL = 6
local SIZES = { 1, 24, 120 }     -- of the clock's frames; the first one keeps the state
local P = ns.Parser
local TURNS = 20 -- (so many Seals cannot be cast before the first writing is free again)
local db
local fixed, paged            -- the owners of the overrides: for the bars that stay, and for the one with pages
local buttons = {}            -- [n] = our secure button
local signature = ""
local pending = false
local locked, skipped = {}, 0 -- the keys that have it; how many Seal keys do not
local clock                   -- the first of its frames
local clocks = {}
local seals = {}              -- [spell ID] = which Seal
local turnSeen, started       -- the lock that is on, and since when
local tries, triedSince = 0, nil
local told = 0

-- The first bar changes in a fight. Then its keys are the game's again, until the page is back.
local PAGE = "[vehicleui][overridebar][possessbar][bonusbar:5] x; [bonusbar:1] b1; [bonusbar:2] b2; [bonusbar:3] b3; [bonusbar:4] b4; "
	.. "[bar:2] 2; [bar:3] 3; [bar:4] 4; [bar:5] 5; [bar:6] 6; 1"
local ON_PAGE = [[
	self:ClearBindings()
	if newstate ~= self:GetAttribute("home") then return end
	for i = 1, self:GetAttribute("count") or 0 do
		self:SetBindingClick(false, self:GetAttribute("key" .. i), self:GetAttribute("button" .. i), "LeftButton")
	end
]]

-- Another Seal is free at once, and so is the first one after it.
local ON_CLICK = [[
	if not down then return end
	local clock, seal, hold = self:GetFrameRef("clock1"), self:GetAttribute("seal"), self:GetAttribute("hold")
	local on = clock:GetAttribute("runs") and clock:GetAttribute("last") == seal
	if (hold == "ALT" and IsAltKeyDown()) or (hold == "SHIFT" and IsShiftKeyDown()) or (hold == "CTRL" and IsControlKeyDown()) then on = false end
	if on and clock:IsUnderMouse() then
		local still = clock:GetAttribute("still") + 1
		clock:SetAttribute("still", still)
		on = still <= self:GetAttribute("most")
	end
	if not on then
		for i = 1, self:GetAttribute("clocks") do self:GetFrameRef("clock" .. i):Hide() end
		clock:SetAttribute("last", seal)
		clock:SetAttribute("still", 0)
		clock:SetAttribute("runs", true)
		clock:SetAttribute("turn", clock:GetAttribute("turn") % self:GetAttribute("turns") + 1)
		for i = 1, self:GetAttribute("clocks") do
			local one = self:GetFrameRef("clock" .. i)
			one:ClearAllPoints()
			one:SetPoint("CENTER", "$cursor")
			one:Show()
			one:RegisterAutoHide(self:GetAttribute("wait"))
		end
	end
	self:SetAttribute("macrotext", self:GetAttribute("turn" .. clock:GetAttribute("turn")))
]]
local ON_TIME = [[
	self:GetFrameRef("clock1"):SetAttribute("runs", nil)
]]

local function clean(v, kind)
	if ns.isSecret and ns.isSecret(v) then return nil end
	if type(v) == kind then return v end -- (false is an answer too)
	return nil
end

local function spellIdOf(name)
	if C_Spell and C_Spell.GetSpellIDForSpellIdentifier then
		local ok, id = pcall(C_Spell.GetSpellIDForSpellIdentifier, name)
		return ok and clean(id, "number") or nil
	end
	if not GetSpellInfo then return nil end
	local ok, _, _, _, _, _, _, id = pcall(GetSpellInfo, name)
	return ok and clean(id, "number") or nil
end

-- What /castsequence has to be told to cast just this spell, in this rank. nil: the game does not know it by a name.
local function castName(id)
	local ok, name, rank
	if C_Spell and C_Spell.GetSpellName then ok, name = pcall(C_Spell.GetSpellName, id) elseif GetSpellInfo then ok, name = pcall(GetSpellInfo, id) end
	name = ok and clean(name, "string")
	if not name or name == "" or name:find("[,;%[%]\n]") then return nil end
	if spellIdOf(name) == id then return name end
	local subtext = C_Spell and C_Spell.GetSpellSubtext or _G.GetSpellSubtext
	if not subtext then return nil end
	ok, rank = pcall(subtext, id)
	rank = ok and clean(rank, "string")
	if not rank or rank == "" or rank:find("[,;%[%]\n]") then return nil end
	name = name .. "(" .. rank .. ")"
	return spellIdOf(name) == id and name or nil
end

-- (the last number means nothing to the game, but it makes another sequence of it; the seconds are the first one)
function KeyLock.sequence(name, seconds, hold, turn)
	return "/castsequence reset=" .. seconds .. "/" .. hold:lower() .. "/" .. turn .. " " .. name .. ", null"
end

-- The Seal keys on the game's bars: { key, seal = which one, name, paged }
local function findKeys()
	local list = {}
	skipped = 0
	wipe(seals)
	local _, class = UnitClass("player")
	local rule
	for _, r in ipairs(ns.RULES) do
		if r.againRules and r.class == class then
			rule = r
			for i, one in ipairs(rule.againRules) do
				for _, id in ipairs(one.spellIds) do seals[id] = i end
			end
		end
	end
	if not next(seals) then return list end
	for _, bar in ipairs(ns.Glow.GAME_BARS) do
		for i = 1, bar.count do
			local btn = bar.bind and _G[bar.prefix .. i]
			local slot = btn and ns.Glow.readActionSlot(btn)
			local ok, kind, id = false, nil, nil
			if slot then ok, kind, id = pcall(GetActionInfo, slot) end
			-- (a macro is the player's own: it is left as it is)
			local seal = ok and clean(kind, "string") == "spell" and clean(id, "number") and seals[id]
			for _, key in ipairs(seal and { GetBindingKey(bar.bind .. i) } or {}) do
				local name = castName(id)
				-- (a key that has the held one in it would never lock)
				if name and not key:find(db.sealLockKey .. "-", 1, true) then
					list[#list + 1] = { key = key, seal = seal, id = id, name = name, wait = rule.estDuration - db.sealAgain, paged = bar.prefix == "ActionButton" }
				else
					skipped = skipped + 1
				end
			end
		end
	end
	return list
end

-- Stunned, feared, silenced or dead: no key casts then, and that says nothing about the lock
local function helpless()
	if UnitIsDeadOrGhost and clean(UnitIsDeadOrGhost("player"), "boolean") then return true end
	if HasFullControl and clean(HasFullControl(), "boolean") == false then return true end
	local count = C_LossOfControl and C_LossOfControl.GetActiveLossOfControlDataCount
	if not count then return false end
	local ok, n = pcall(count)
	-- (a number the game keeps to itself: rather wait than give the lock up)
	return ok and n ~= nil and (clean(n, "number") == nil or n > 0)
end

-- After each press: whether the lock was on, by the game's own count. Said once in a while, and with the way out.
local function tell(text)
	local now = GetTime()
	if now - told < 1.5 or not UIErrorsFrame then return end
	told = now
	UIErrorsFrame:AddMessage(ns.T(text), 1, 0.1, 0.1) -- (the red of the game's own errors)
end

local function afterPress(b, _, down)
	if not down then return end
	local now, turn = GetTime(), clock:GetAttribute("turn")
	if turn ~= turnSeen then turnSeen, started = turn, now end
	local ok, step = pcall(QueryCastSequence, b:GetAttribute("macrotext"):gsub("^/castsequence ", ""), nil)
	if not (ok and clean(step, "number")) then return end
	if step > 1 then
		tries = 0
		if not db.sealLockWarn then return end
		local hold = db.sealLockKey:sub(1, 1) .. db.sealLockKey:sub(2):lower()
		local left = math.ceil(b.wait - (now - started))
		if left > 0 then
			tell(ns.L("Mühür açık, " .. left .. " sn sonra bas (hemen: " .. hold .. ")", "Your Seal is on: press in " .. left .. " s (now: hold " .. hold .. ")"))
		else -- (the mouse stood still: the clock came late)
			tell(ns.L("Kilit gecikti: " .. hold .. " ile bas", "The lock is late: hold " .. hold .. " and press"))
		end
		return
	end
	-- Pressed and pressed, and the game never even tried to cast: something is wrong with it on this client. Then no lock.
	if helpless() then
		tries = 0
		return
	end
	local usable = C_Spell and C_Spell.IsSpellUsable
	if usable then
		local okU, can = pcall(usable, b.spell)
		if okU and clean(can, "boolean") == false then return end
	end
	if tries == 0 then triedSince = now end
	tries = tries + 1
	if tries >= 8 and now - triedSince > 4 then
		KeyLock.broken = true
		if InCombatLockdown() then
			tell(ns.L("Mühür kilidi çalışmadı: dövüşten sonra kapanacak", "The Seal's lock does not work here: it goes off after the fight"))
		else
			tell(ns.L("Mühür kilidi çalışmadı, kapatıldı", "The Seal's lock does not work here: it is off"))
		end
		KeyLock.sync()
	end
end

local sent = CreateFrame("Frame")
sent:SetScript("OnEvent", function(_, _, _, _, _, spellId)
	local id = clean(spellId, "number")
	if not id or seals[id] then tries = 0 end
end)

local function makeButton(n)
	local b = CreateFrame("Button", "SpellForeverSealKey" .. n, UIParent, "SecureActionButtonTemplate")
	b:SetSize(1, 1)
	b:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -50, 50)
	b:EnableMouse(false)
	b:RegisterForClicks("AnyDown", "AnyUp")
	b:SetAttribute("type", "macro")
	b:SetAttribute("turns", TURNS)
	b:SetAttribute("most", STILL)
	b:SetAttribute("clocks", #clocks)
	for i, one in ipairs(clocks) do SecureHandlerSetFrameRef(b, "clock" .. i, one) end
	SecureHandlerWrapScript(b, "OnClick", fixed, ON_CLICK)
	b:HookScript("PostClick", afterPress)
	return b
end

local function release()
	if fixed then ClearOverrideBindings(fixed) end
	if paged then
		UnregisterStateDriver(paged, "page")
		paged:SetAttribute("count", 0)
		ClearOverrideBindings(paged)
	end
	for _, one in ipairs(clocks) do one:Hide() end
	wipe(locked)
end

local function setUp(list)
	if not fixed then
		fixed = CreateFrame("Frame", nil, UIParent, "SecureHandlerBaseTemplate")
		paged = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate")
		paged:SetAttribute("_onstate-page", ON_PAGE)
		-- (no parent: hiding the interface must not hide it)
		for i, size in ipairs(SIZES) do
			local one = CreateFrame("Frame", "SpellForeverSealClock" .. i, nil, "SecureHandlerShowHideTemplate")
			one:SetSize(size, size)
			one:EnableMouse(false)
			one:Hide()
			SecureHandlerSetFrameRef(one, "clock1", clocks[1] or one)
			one:SetAttribute("_onhide", ON_TIME)
			clocks[i] = one
		end
		clock = clocks[1]
		clock:SetAttribute("turn", 1)
		clock:SetAttribute("still", 0)
		sent:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
	end
	local count = 0
	for n, one in ipairs(list) do
		buttons[n] = buttons[n] or makeButton(n)
		local b = buttons[n]
		b.wait, b.spell = one.wait, one.id
		b:SetAttribute("seal", one.seal)
		b:SetAttribute("wait", one.wait)
		b:SetAttribute("hold", db.sealLockKey)
		for turn = 1, TURNS do b:SetAttribute("turn" .. turn, KeyLock.sequence(one.name, one.wait, db.sealLockKey, turn)) end
		b:SetAttribute("macrotext", b:GetAttribute("turn1"))
		if one.paged then
			count = count + 1
			paged:SetAttribute("key" .. count, one.key)
			paged:SetAttribute("button" .. count, b:GetName())
		end
	end
	paged:SetAttribute("count", count)
	if count > 0 then
		paged:SetAttribute("home", SecureCmdOptionParse(PAGE))
		RegisterStateDriver(paged, "page", PAGE)
	end
	-- (last: a key is taken over only when all behind it stands)
	for n, one in ipairs(list) do
		SetOverrideBindingClick(one.paged and paged or fixed, false, one.key, buttons[n]:GetName(), "LeftButton")
		locked[#locked + 1] = one.key
	end
end

-- On Classic Era a Judgement uses the Seal up, and the key would be locked just when it is needed. On WoW Forever it does not.
function KeyLock.supported()
	local version = GetBuildInfo and select(4, GetBuildInfo())
	return type(version) == "number" and version >= 16000 and version < 20000 and RegisterAutoHide ~= nil and QueryCastSequence ~= nil
end

-- It goes with the Active Seal: without its number and light nobody would know when the key is open
function KeyLock.sealOff()
	local raw = ns.RULE_BY_ID.pal_seal
	return not P.effectiveRule(raw, db.rules and db.rules[raw.id]).enabled
end

-- After each look at the bars, and when a setting or a key changes. Nothing of it can be done in a fight: then after it.
function KeyLock.sync(settings)
	db = settings or db
	if not db then return end
	if InCombatLockdown and InCombatLockdown() then
		pending = true
		return
	end
	pending = false
	local on = db.enabled ~= false and db.sealLock == true and KeyLock.supported() and not KeyLock.broken and not KeyLock.sealOff()
	local list = {}
	if on then
		local ok, found = pcall(findKeys)
		if ok then list = found else KeyLock.error = tostring(found) end
	end
	local parts = { on and db.sealAgain .. db.sealLockKey .. SecureCmdOptionParse(PAGE) or "off" }
	for _, one in ipairs(list) do parts[#parts + 1] = one.key .. "=" .. one.name .. one.seal .. tostring(one.paged) end
	local now = table.concat(parts, "|")
	if now == signature then return end -- (our overrides send UPDATE_BINDINGS too)
	signature = now
	local ok, err = pcall(function()
		release()
		if #list > 0 then setUp(list) end
	end)
	if not ok then
		pcall(release)
		KeyLock.error = tostring(err)
	end
end

function KeyLock.afterFight()
	if pending then KeyLock.sync() end
end

-- Outside a fight the buffs can be read: a Seal that is gone, or is another one now, leaves no lock behind
function KeyLock.onAuras(buffs, readable)
	if not (readable and clock and clock:GetAttribute("runs")) or (InCombatLockdown and InCombatLockdown()) then return end
	if not started or GetTime() - started < 1.5 then return end -- (the buff comes a moment after the press)
	for _, aura in ipairs(buffs) do
		local id = clean(aura.spellId, "number")
		if id and seals[id] == clock:GetAttribute("last") then return end
	end
	for _, one in ipairs(clocks) do one:Hide() end
end

-- The keys that have it, as they are written on the buttons: "E, 2". And how many Seal keys have not.
function KeyLock.keys()
	local out = {}
	for i, key in ipairs(locked) do out[i] = P.shortenKeybind(key) end
	return table.concat(out, ", "), skipped
end
