-- Fake WoW game simulation for Spell Forever:
-- Loads every file in TOC order, runs PLAYER_LOGIN, simulates Mage & Warrior combat procs,
-- verifies zero-taint action button glows (Blizzard + Macro), Mouse HUD class/proc switching,
-- Live Buff Catcher custom rule addition, Midnight secret-value filtering, and ZERO combat lockdown violations!
local dir, files, ADDON = "%DIR%", %FILES%, "%ADDON%"
local clock = 1000
local frames, timers, combatCalls = {}, {}, {}
local inCombat = false
local playerClassName, playerClassToken = "Mage", "MAGE"
local playerStance = 1
local targetExists, targetHostile, targetDead, targetHp = false, false, false, 100
local fakeBuffs, fakeDebuffs, fakeTargetDebuffs = {}, {}, {}
local knownSpells = {}
local usableSpells = {}
local playedSounds = {}
local currentCLEU = nil

local function expect(ok, what)
	if not ok then error("FAILED: " .. what, 2) end
	print("  ok  " .. what)
end

local GUARDED = {
	Show = true, Hide = true, SetShown = true, SetPoint = true, ClearAllPoints = true, SetSize = true,
	SetWidth = true, SetHeight = true, SetScale = true, SetAttribute = true, SetParent = true, SetAllPoints = true,
	StartMoving = true, StopMovingOrSizing = true, EnableMouse = true, SetFrameLevel = true, SetFrameStrata = true,
	RegisterForClicks = true, SetAlpha = true,
}
local function guard(self, k)
	if GUARDED[k] and rawget(self, "_protected") and InCombatLockdown and InCombatLockdown() then
		combatCalls[#combatCalls + 1] = (rawget(self, "_name") or "frame") .. ":" .. k .. "\n" .. debug.traceback("", 3)
	end
end

local function expectNoCombatViolations(what)
	if #combatCalls > 0 then
		error("FAILED: " .. (what or "combat lockdown violation") .. "\n" .. table.concat(combatCalls, "\n"), 2)
	end
	print("  ok  " .. (what or "no combat lockdown violations"))
end

-- The game's pictures by name. Its files list many of them with "-2x" at the end; the game itself knows none by such a name.
local function atlasInfo(name)
	return not name:lower():find("[-_]2x$") and { file = 1 } or nil
end

local FIELDS = { Text = true, TabSystem = true, NineSlice = true, Bg = true, TitleText = true, CloseButton = true, Icon = true, Applications = true }
local frameStub
local function frameMethod(k, self)
	if k == "SetScript" then return function(self, ev, fn) self["_" .. ev] = fn end end
	if k == "SetAtlas" then return function(self, name)
		if name and not atlasInfo(name) then error("no such atlas: " .. name, 2) end
		self._atlas = name
	end end
	if k == "GetScript" then return function(self, ev) return self["_" .. ev] end end
	if k == "HookScript" then return function(self, ev, fn)
		local old = self["_" .. ev]
		self["_" .. ev] = function(...) if old then old(...) end fn(...) end
	end end
	if k == "RegisterEvent" then return function(self, ev)
		if ev == "COMBAT_LOG_EVENT_UNFILTERED" then
			error("FORBIDDEN on WoW Forever 1.60: RegisterEvent(COMBAT_LOG_EVENT_UNFILTERED)", 2)
		end
		self._events = self._events or {}; self._events[ev] = true
	end end
	if k == "RegisterUnitEvent" then return function(self, ev)
		if ev == "COMBAT_LOG_EVENT_UNFILTERED" then
			error("FORBIDDEN on WoW Forever 1.60: RegisterUnitEvent(COMBAT_LOG_EVENT_UNFILTERED)", 2)
		end
		self._events = self._events or {}; self._events[ev] = true
	end end
	if k == "UnregisterEvent" then return function(self, ev) if self._events then self._events[ev] = nil end end end
	if k == "CreateAnimationGroup" then return function(self) local g = frameStub() g._target = self return g end end
	if k == "CreateAnimation" then return function(self, kind)
		local anim = frameStub()
		anim._set = {}
		if kind == "FlipBook" and rawget(self, "_target") then self._target._flip = anim._set end
		return anim
	end end
	if k == "CreateTexture" or k == "CreateMaskTexture" then return function() return frameStub() end end
	if k == "CreateFontString" then return function(_, _, _, template)
		local f = frameStub()
		f._noFont = template == nil or nil
		return f
	end end
	if (k == "SetText" or k == "SetFormattedText") and rawget(self, "_noFont") then -- (as the game does)
		return function() error("FontString:" .. k .. "(): Font not set", 2) end
	end
	if k == "SetText" then return function(self, s) self._text = s end end
	if k == "SetTexture" then return function(self, t) self._tex = t end end
	if k == "SetMinMaxValues" then return function(self, low, high) self._low, self._high = low, high end end
	if k == "SetValue" then return function(self, v, interp) self._value, self._interp = v, interp end end
	if k == "SetFormattedText" then return function(self, ...) self._format = { ... } end end
	if k == "SetTexCoord" then return function(self, ...) self._uv = { ... } end end
	if k == "GetText" then return function(self) return self._text end end
	if k == "SetAttribute" then return function(self, a, v) self["@" .. a] = v end end
	if k == "GetAttribute" then return function(self, a) return self["@" .. a] end end
	if k == "SetPoint" then return function(self, ...)
		-- Catch anchoring to a protected Blizzard button (source of combat taint!)
		for i = 1, select("#", ...) do
			local arg = select(i, ...)
			if type(arg) == "table" and rawget(arg, "_protected") then
				combatCalls[#combatCalls + 1] = "SetPoint anchored to protected frame " .. (rawget(arg, "_name") or "frame") .. "\n" .. debug.traceback("", 3)
			end
		end
		self._pt = { ... }
	end end
	if k == "GetPoint" then return function(self)
		if self._pt then return unpack(self._pt) end
		return "CENTER", nil, "CENTER", 0, 0
	end end
	if k == "GetParent" then return function(self) return rawget(self, "_parent") end end
	if k == "SetParent" then return function(self, p)
		if type(p) == "table" and rawget(p, "_protected") then
			combatCalls[#combatCalls + 1] = "SetParent to protected frame " .. (rawget(p, "_name") or "frame") .. "\n" .. debug.traceback("", 3)
		end
		self._parent = p
	end end
	if k == "SetAllPoints" then return function(self, target)
		if type(target) == "table" and rawget(target, "_protected") then
			combatCalls[#combatCalls + 1] = "SetAllPoints anchored to protected frame " .. (rawget(target, "_name") or "frame") .. "\n" .. debug.traceback("", 3)
		end
		self._all = type(target) == "table" and target or rawget(self, "_parent")
	end end
	if k == "GetSize" then return function(self) return self._w or 36, self._h or 36 end end
	if k == "GetScale" then return function() return 1 end end
	if k == "SetScale" then return function(self, v) self._scale = v end end
	if k == "SetFont" then return function(self, _, size) self._fontSize, self._noFont = size, nil end end
	if k == "SetFontObject" then return function(self, f) self._fontObj, self._noFont = f, nil end end
	if k == "SetFrameStrata" then return function(self, s) self._strata = s end end
	if k == "GetFrameStrata" then return function(self) return self._strata or "MEDIUM" end end
	if k == "SetFrameLevel" then return function(self, l) self._level = l end end
	if k == "GetFrameLevel" then return function(self) return self._level or 1 end end
	if k == "SetSize" then return function(self, w, h) self._w, self._h = w, h end end
	if k == "SetWidth" then return function(self, w) self._w = w end end
	if k == "SetHeight" then return function(self, h) self._h = h end end
	if k == "GetWidth" then return function(self) return self._w or 36 end end
	if k == "GetHeight" then return function(self) return self._h or 36 end end
	if k == "GetEffectiveScale" then return function() return 1 end end
	if k == "GetCenter" then return function() return 500, 500 end end
	if k == "SetChecked" then return function(self, v) self._checked = v and true or false end end
	if k == "GetChecked" then return function(self) return self._checked == true end end
	if k == "SetAlpha" then return function(self, a) self._alpha = a end end
	if k == "GetAlpha" then return function(self) return self._alpha ~= nil and self._alpha or 1 end end
	if k == "IsShown" then return function(self) return self._shown ~= false end end
	if k == "IsVisible" then return function(self)
		local p = self
		while p do
			if rawget(p, "_shown") == false then return false end
			p = rawget(p, "_parent")
		end
		return true
	end end
	if k == "GetEffectiveAlpha" then return function(self)
		local a, p = 1, self
		while p do
			local pa = rawget(p, "_alpha")
			if pa ~= nil then a = a * pa end
			p = rawget(p, "_parent")
		end
		return a
	end end
	if k == "Show" then return function(self)
		local was = self._shown ~= false
		self._shown = true
		if not was and self._OnShow then self._OnShow(self) end
	end end
	if k == "Hide" then return function(self)
		local was = self._shown ~= false
		self._shown = false
		if was and self._OnHide then self._OnHide(self) end
	end end
	if k == "SetShown" then return function(self, v)
		if v then self:Show() else self:Hide() end
	end end
	if k:match("^SetFlipBook") then return function(self, v) self._set[k] = v end end
	if k == "GetName" then return function(self) return self._name end end
	if FIELDS[k] or not k:match("^%u") then return nil end
	return function() end
end

frameStub = function(name, parent)
	local f = { _name = name, _parent = parent, _shown = true }
	frames[#frames + 1] = f
	return setmetatable(f, { __index = function(_, k)
		local fn = frameMethod(k, _)
		if type(fn) ~= "function" or not GUARDED[k] then return fn end
		return function(self, ...) guard(self, k) return fn(self, ...) end
	end })
end

-- Where a frame is on the screen, from its anchors: { x, y of its middle, width, height }, (0, 0) the screen's middle
local function place(f)
	if f == UIParent then return { 0, 0, UIParent._w, UIParent._h } end
	if rawget(f, "_all") then return place(f._all) end
	local pt = f._pt
	local point, rel, relPoint, x, y = pt[1], pt[2], pt[3], pt[4], pt[5]
	if type(rel) == "number" then rel, relPoint, x, y = nil, nil, pt[2], pt[3] end -- SetPoint(point, x, y)
	local r = place(type(rel) == "table" and rel or UIParent)
	local function off(p, w, h)
		return p:find("LEFT") and -w / 2 or p:find("RIGHT") and w / 2 or 0, p:find("BOTTOM") and -h / 2 or p:find("TOP") and h / 2 or 0
	end
	local w, h = f._w or 36, f._h or 36
	local rx, ry = off(type(relPoint) == "string" and relPoint or point, r[3], r[4])
	local mx, my = off(point, w, h)
	return { r[1] + rx + (x or 0) - mx, r[2] + ry + (y or 0) - my, w, h }
end

local function fire(event, ...)
	for _, f in ipairs(frames) do
		if f._events and f._events[event] and f._OnEvent then f._OnEvent(f, event, ...) end
	end
end

local function advance(seconds)
	clock = clock + (seconds or 1)
end

local function runTimers(rounds)
	for _ = 1, rounds or 5 do
		local batch = timers
		timers = {}
		if #batch == 0 then return end
		for _, item in ipairs(batch) do
			if not item._cancelled then
				local ok, err = pcall(item.fn, item)
				if not ok then error("timer error: " .. tostring(err), 2) end
			end
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- WoW Lua 5.1 standard globals
tinsert, tremove = table.insert, table.remove
unpack = unpack or table.unpack
format = string.format
strmatch, strfind, strsub, strlower, strupper = string.match, string.find, string.sub, string.lower, string.upper
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end

-- ---------------------------------------------------------------------------------------------
-- WoW Game API Stubs
GetTime = function() return clock end
do -- the game has this library; Lua 5.1 and 5.3 by themselves have not
	local function each(a, b, both)
		local sum, n = 0, 1
		while a > 0 or b > 0 do
			local x, y = a % 2, b % 2
			if both and x + y == 2 or not both and x + y > 0 then sum = sum + n end
			a, b, n = (a - x) / 2, (b - y) / 2, n * 2
		end
		return sum
	end
	bit = { band = function(a, b) return each(a, b, true) end, bor = function(a, b) return each(a, b, false) end }
end
time, date = os.time, os.date
UIParent, GameTooltip, Minimap = frameStub("UIParent"), frameStub("GameTooltip"), frameStub("Minimap")
UIParent:SetSize(1920, 1080)
CreateFrame = function(_, name, parent, template)
	-- Catch parenting any addon frame to a protected Blizzard button!
	if type(parent) == "table" and rawget(parent, "_protected") then
		combatCalls[#combatCalls + 1] = "CreateFrame parented to protected frame " .. (rawget(parent, "_name") or "frame") .. "\n" .. debug.traceback("", 3)
	end
	local f = frameStub(name, parent)
	if name then _G[name] = f end
	if type(template) == "string" and template:find("^EditModeSystemSelection") then -- Edit Mode's box over a frame
		f.parent = parent
		f.ShowHighlighted = function(self) self.isSelected = false self:Show() end
		f.ShowSelected = function(self) self.isSelected = true self:Show() end
	end
	if type(template) == "string" and template:find("Secure") then
		local p = f
		while p and p ~= UIParent do rawset(p, "_protected", true); p = rawget(p, "_parent") end
	end
	return f
end
CreateFont = function() return frameStub() end
UISpecialFrames, StaticPopupDialogs = {}, {}
StaticPopup_Show = function() end
InCombatLockdown = function() return inCombat end
IsShiftKeyDown = function() return false end
UnitAffectingCombat = function() return inCombat end
BackdropTemplateMixin = {}
C_Timer = {
	After = function(_, fn) timers[#timers + 1] = { fn = fn } end,
	NewTicker = function(_, fn)
		local h = { fn = fn, Cancel = function(self) self._cancelled = true end }
		timers[#timers + 1] = h
		return h
	end,
}
local chatErrors = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m)
	print("  [chat] " .. m)
	if type(m) == "string" and (m:find("Error (", 1, true) or m:find("ERROR (", 1, true)) then
		chatErrors[#chatErrors + 1] = m
	end
end }
UnitClass = function() return playerClassName, playerClassToken end
UnitGUID = function() return "Player-1600-000001" end
UnitExists = function(u) return u == "player" or (u == "target" and targetExists) end
UnitCanAttack = function() return targetHostile end
UnitIsDeadOrGhost = function() return targetDead end
UnitHealth = function() return targetHp end
UnitHealthMax = function() return 100 end
UnitCreatureType = function() return "Humanoid" end
UnitPower = function() return 80 end
UnitPowerMax = function() return 100 end
GetComboPoints = function() return 0 end
GetShapeshiftForm = function() return playerStance end
GetCursorPosition = function() return 640, 360 end
UnitCastingInfo = function() return nil end
UnitChannelInfo = function() return nil end
GetSpellCooldown = function() return 0, 0 end
GetSpellInfo = function(id)
	local map = {
		[11366] = "Pyroblast",
		[48108] = "Hot Streak",
		[12536] = "Clearcasting",
		[7384]  = "Overpower",
		[5308]  = "Execute",
		[30455] = "Ice Lance",
		[44614] = "Frostfire Bolt",
	}
	return map[id] or ("Spell" .. tostring(id)), nil, "Interface\\Icons\\Spell_Fire_Fireball02"
end
GetSpellTexture = function() return "Interface\\Icons\\Spell_Fire_Fireball02" end
IsSpellKnown = function(id) return knownSpells[id] == true end
IsUsableSpell = function(id) return usableSpells[id] == true end
PlaySound = function(id) playedSounds[#playedSounds + 1] = id; return true end
SOUNDKIT = { UI_POWER_AURA_GENERIC = 3175, READY_CHECK = 8960, MAP_PING = 3175, IG_PVP_UPDATE = 4574, RAID_WARNING = 8959 }
CombatLogGetCurrentEventInfo = function()
	if currentCLEU then return unpack(currentCLEU) end
	return nil
end

-- Secret value simulator for WoW Forever 1.60 / Retail Midnight safety (poison metatable catches unguarded ops!)
local SECRET_TOKEN = setmetatable({}, {
	__lt = function() error("attempted to compare secret value", 2) end,
	__le = function() error("attempted to compare secret value", 2) end,
	__add = function() error("attempted to perform arithmetic on secret value", 2) end,
	__concat = function() error("attempted to concatenate secret value", 2) end,
	__index = function() error("attempted to index secret value", 2) end,
})
local SECRET_STR = "__SECRET_AURA_NAME__"
local SECRET_NUM = 987654321
local secretNumbers = {} -- [secret] = what it is, for the tests only
local function secretNumber(n)
	local s = setmetatable({}, getmetatable(SECRET_TOKEN))
	secretNumbers[s] = n
	return s
end
issecretvalue = function(v) return v == SECRET_TOKEN or v == SECRET_STR or v == SECRET_NUM or (v ~= nil and secretNumbers[v] ~= nil) end

C_UnitAuras = {
	GetAuraDataByIndex = function(unit, idx, filter)
		local src = (unit == "player" and filter == "HELPFUL") and fakeBuffs
			or (unit == "player" and filter == "HARMFUL") and fakeDebuffs
			or (unit == "target" and filter == "HARMFUL") and fakeTargetDebuffs
			or {}
		return src[idx]
	end,
}

-- Simulate protected Blizzard ActionButton1 (Pyroblast spell) and ActionButton2 (Macro -> Ice Lance)
local btn1 = CreateFrame("CheckButton", "ActionButton1", UIParent, "SecureActionButtonTemplate")
btn1.action = 1
btn1.HotKey = frameStub(); btn1.HotKey:SetText("SHIFT-Q")
local btn2 = CreateFrame("CheckButton", "ActionButton2", UIParent, "SecureActionButtonTemplate")
btn2.action = 2
btn2.HotKey = frameStub(); btn2.HotKey:SetText("F")
local btn3 = CreateFrame("CheckButton", "ActionButton3", UIParent, "SecureActionButtonTemplate")
btn3.action = 3
btn3.HotKey = frameStub(); btn3.HotKey:SetText("E")

GetActionInfo = function(slot)
	if slot == 1 then return "spell", 11366 end           -- Pyroblast
	if slot == 2 then return "macro", 30455, "spell" end  -- WoW 10.2+ / Forever 1.60 spell macro -> Ice Lance!
	if slot == 3 then return "spell", 120 end             -- Cone of Cold!
	return nil
end
GetMacroSpell = function(id)
	if id == 10 then return 30455 end -- Ice Lance
	return nil
end
GetBindingKey = function() return nil end
SlashCmdList = {}

-- ---------------------------------------------------------------------------------------------
-- The game's Edit Mode, as LibEditMode (libs\LibEditMode, loaded for real) reads it. Showing EditModeManagerFrame opens it.
EventRegistry = { _cb = {} }
function EventRegistry:RegisterCallback(event, fn, owner)
	self._cb[event] = self._cb[event] or {}
	table.insert(self._cb[event], function(...) fn(owner, ...) end)
end
function EventRegistry:TriggerEvent(event, ...)
	for _, fn in ipairs(self._cb[event] or {}) do fn(...) end
end
EventRegistry.RegisterFrameEventAndCallback = EventRegistry.RegisterCallback
Mixin = function(t, ...)
	for _, m in ipairs({ ... }) do for k, v in pairs(m) do t[k] = v end end
	return t
end
CopyTable = function(t)
	local c = {}
	for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end
	return c
end
securecallfunction = function(fn, ...) return fn(...) end
GenerateClosure = function(fn, ...)
	local bound = { ... }
	return function(...) return fn(unpack(bound), ...) end
end
hooksecurefunc = function(t, k, fn)
	if type(t) == "string" then t, k, fn = _G, t, k end
	local old = t[k]
	t[k] = function(...) local r = { old(...) } fn(...) return unpack(r) end
end
Enum = { EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 } }
EDIT_MODE_MODERN_SYSTEM_MAP = {} -- the one preset layout here: 1 is "Modern", 2... are the player's
HEADER_COLON, RESET_TO_DEFAULT, HUD_EDIT_MODE_RESET_POSITION = ":", "Reset To Default", "Reset Position"
local editLayouts = { layouts = {} }
C_EditMode = { GetLayouts = function()
	local l = {}
	for i, name in ipairs(editLayouts.layouts) do l[i] = { layoutName = name } end
	return { activeLayout = editLayouts.active, layouts = l }
end }
CreateUnsecuredObjectPool = function(create, reset)
	local pool = { free = {}, active = {} }
	function pool:Acquire()
		local o = table.remove(self.free)
		local new = o == nil
		if new then o = create(self) end
		self.active[#self.active + 1] = o
		return o, new
	end
	function pool:ReleaseAll()
		for _, o in ipairs(self.active) do
			if reset then reset(self, o) end
			self.free[#self.free + 1] = o
		end
		self.active = {}
	end
	return pool
end
EditModeManagerFrame, EditModeSystemSettingsDialog = frameStub("EditModeManagerFrame"), frameStub("EditModeSystemSettingsDialog")
EditModeManagerFrame:Hide()
EditModeManagerFrame.IsSnapEnabled = function() return true end
EditModeManagerFrame.Grid = frameStub("EditModeGrid")
EditModeManagerFrame.Grid:Hide()

-- ---------------------------------------------------------------------------------------------
-- Load addon in TOC order
local ns = {}
for _, f in ipairs(files) do
	local chunk, err = loadfile(dir .. "/" .. f)
	if not chunk then error("load " .. f .. ": " .. tostring(err)) end
	chunk(ADDON, ns)
end

fire("ADDON_LOADED", ADDON)
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD", true, false)
runTimers()

expect(ns.Core.db() ~= nil, "SpellForeverDB initialized on PLAYER_LOGIN")
expect(ns.Glow.getScannedCount() == 3, "Scanned Pyroblast, Ice Lance macro, and Cone of Cold buttons")
expect(ns.CursorHUD.isVisible() == false, "Mouse HUD starts hidden out of combat by default (combat mode)")
expect(ns.CursorHUD.currentStyle() == "comet_star", "Default unified Mouse HUD is comet_star across all classes")
expectNoCombatViolations("clean login with no protected combat calls")

-- Scenario 1: Enter combat -> Mouse HUD activates IMMEDIATELY even if UnitAffectingCombat lags 1 frame on PLAYER_REGEN_DISABLED!
inCombat = false -- intentionally false on the event frame to simulate real WoW engine timing!
fire("PLAYER_REGEN_DISABLED")
expect(ns.CursorHUD.isVisible() == true, "Mouse HUD activates immediately on PLAYER_REGEN_DISABLED even with 0 procs and 1-frame API lag")
inCombat = true
fakeBuffs = {
	{ spellId = 48108, name = "Hot Streak", icon = "tex_hs", applications = 0, duration = 10, expirationTime = clock + 8 },
	{ spellId = 44544, name = "Fingers of Frost", icon = "tex_fof", applications = 2, duration = 15, expirationTime = clock + 12 },
}
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 4, "Hot Streak (L1+R1) + Fingers of Frost (spaced L2+R2) show 4 concentric side slots")
expect(ns.Overlay.isStripShown() == true, "Active Proc Strip shown in combat")
expect(ns.Glow.getActiveCount() == 3, "Zero-taint glow lights Pyroblast, Ice Lance macro, and Cone of Cold buttons")
expect(#playedSounds == 0, "Default procs keep original WoW audio (zero extra addon sounds)")
ns.Core.db().soundEnabled = true
ns.Core.playSound("proc")
expect(#playedSounds == 1, "Optional extra proc chime still works cleanly when user opts in")
ns.Core.db().soundEnabled = false
expectNoCombatViolations("zero combat lockdown violations while glowing protected ActionButtons in combat!")

-- Scenario 2: Live Buff Catcher captures recent buffs & creates 1-click custom rule
expect(#ns.Core.recentAuras() >= 2, "Live Buff Catcher recorded Hot Streak and Fingers of Frost")
do
	-- World buffs are not pushed off the list by the procs of a fight
	local fight = fakeBuffs
	fakeBuffs = {}
	for i = 1, 6 do fakeBuffs[i] = { spellId = 99200 + i, name = "Sim Proc " .. i, icon = "p", applications = 0, duration = 10 + i, expirationTime = clock + 10 } end
	fakeBuffs[7] = { spellId = 16609, name = "Warchief's Blessing", icon = "wb", applications = 0, duration = 3600, expirationTime = clock + 3000 }
	fakeBuffs[8] = { spellId = 22888, name = "Rallying Cry of the Dragonslayer", icon = "rc", applications = 0, duration = 7200, expirationTime = clock + 7000 }
	fire("UNIT_AURA", "player")
	local worldBuffs = { fakeBuffs[7], fakeBuffs[8] }
	fakeBuffs = worldBuffs
	clock = clock + 2
	fire("UNIT_AURA", "player")
	local recent = ns.Core.recentAuras()
	expect(recent[1].name == "Rallying Cry of the Dragonslayer" and recent[2].name == "Warchief's Blessing" and recent[3].shortProc and not recent[3].onYou,
		"world buffs on you come before the procs that are over")
	local first = recent[1]
	fire("UNIT_AURA", "player")
	expect(ns.Core.recentAuras()[1] == first and #recent >= 10, "read again: the same entries, nothing lost")
	fakeBuffs = { { spellId = SECRET_NUM, name = SECRET_STR, duration = SECRET_NUM, expirationTime = SECRET_NUM } }
	fire("UNIT_AURA", "player")
	expect(ns.Core.recentAuras()[1] == first, "auras the game hides do not push them down")

	local function buttonOf(match)
		for _, f in ipairs(frames) do if rawget(f, "entry") and f:IsVisible() and f.entry.name:find(match, 1, true) then return f end end
	end
	ns.UI.openTab(3)
	local row = buttonOf("Rallying Cry")
	expect(row and row.text:GetText():find("(2h)", 1, true) and buttonOf("Warchief"):IsShown(), "the Custom tab shows them, with the hours")
	expect(not buttonOf("Sim Proc 6"), "more than five: the rest is on the next page")
	row._OnMouseWheel(row, -1)
	expect(buttonOf("Sim Proc 6") and not buttonOf("Rallying Cry"), "the wheel turns the page")
	for _ = 1, 20 do row._OnMouseWheel(row, -1) end
	for _ = 1, 20 do row._OnMouseWheel(row, 1) end
	expect(buttonOf("Rallying Cry"), "and back, never past the ends")
	ns.UI.toggle()
	fakeBuffs = fight
	fire("UNIT_AURA", "player")
end
local added = ns.Core.addCustomRule({ name = "Trinket Power", auraInput = "99123, Trinket Power", position = "TOP", art = "arcane" })
expect(added ~= nil and #ns.Core.db().customRules == 1, "Custom rule added cleanly")

-- Scenario 3: Midnight secret value event & partial-secret combat aura + server glow fallback!
fire("UNIT_AURA", SECRET_TOKEN)
-- Case 3a: Secret updateInfo on arg 2 must NOT drop UNIT_AURA for "player"!
fakeBuffs = {
	{ spellId = 48108, name = "Hot Streak", icon = "tex_hs", applications = SECRET_TOKEN, duration = SECRET_TOKEN, expirationTime = SECRET_TOKEN },
}
fire("UNIT_AURA", "player", SECRET_TOKEN)
expect(ns.Overlay.getVisibleSlotCount() == 2, "Hot Streak still renders even when duration/stacks/updateInfo are secret!")

-- Case 3b: Completely secret aura (including secret primitive string/number!) ignored, BUT native server glow still fires!
fire("UNIT_SPELLCAST_START", SECRET_TOKEN)
fire("UNIT_SPELLCAST_SUCCEEDED", SECRET_TOKEN, nil, SECRET_NUM)
fakeBuffs = {
	{ spellId = SECRET_NUM, name = SECRET_STR, duration = SECRET_NUM, expirationTime = SECRET_NUM },
}
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 0, "Completely secret primitive string/number aura safely ignored without crash")
fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 11366) -- Pyroblast server glow!
expect(ns.Overlay.getVisibleSlotCount() == 2, "Server SPELL_ACTIVATION_OVERLAY_GLOW_SHOW triggers Hot Streak overlay even with secret auras!")
fire("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", 11366)
expect(ns.Overlay.getVisibleSlotCount() == 0, "Server SPELL_ACTIVATION_OVERLAY_GLOW_HIDE cleanly hides overlay")

-- Case 3c: Unknown custom WoW Forever server glow auto-synthesizes class overlay!
fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 499999)
expect(ns.Overlay.getVisibleSlotCount() == 2, "Unknown custom 1.60 server proc auto-renders class overlay!")
fire("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", 499999)

-- Case 3d: WoW Forever 1.60 Blizzard Cooldown Manager bridge (Fingers of Frost 400669 while auras are SECRET in combat!)
C_Secrets = { ShouldAurasBeSecret = function() return true end }
GetCVarBool = function() return true end
C_CooldownViewer = {
	GetCooldownViewerCooldownInfo = function(cid)
		if cid == 777 then return { spellID = 400669 } end -- WoW Forever Fingers of Frost!
		return nil
	end,
}
local cdmIcon = frameStub("FakeCdmIcon")
cdmIcon.cooldownID = 777
cdmIcon.isActive = true
BuffIconCooldownViewer = frameStub("BuffIconCooldownViewer")
BuffIconCooldownViewer._protected = true -- verify ZERO combat-lockdown SetAlpha calls on protected Blizzard CDM!
BuffIconCooldownViewer.itemFramePool = {
	EnumerateActive = function()
		local done = false
		return function()
			if not done then done = true; return cdmIcon end
		end
	end,
}
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 2, "WoW Forever 1.60 Fingers of Frost (400669) triggers Left+Right Frost arcs via Cooldown Manager even when auras are secret!")
expect(ns.Glow.getActiveCount() == 2, "Ice Lance macro and Cone of Cold buttons glow during CDM Fingers of Frost proc!")
expectNoCombatViolations("ZERO combat-lockdown violations on protected Blizzard BuffIconCooldownViewer during combat!")
-- Leave combat briefly to verify out-of-combat Blizzard CDM alpha fade & Edit Mode restore!
inCombat = false
fire("PLAYER_REGEN_ENABLED")
expect(BuffIconCooldownViewer:GetAlpha() == 1 and ns.Core.procIcons() == "game", "the game's own proc icons are left alone by default")
ns.Core.db().procIcons = "own"
ns.Core.changed()
expect(BuffIconCooldownViewer:GetAlpha() == 0, "Blizzard BuffIconCooldownViewer fades cleanly to alpha=0 once out of combat lockdown")
EditModeManagerFrame:Show()
ns.Core.syncBlizzardCdmVisibility()
expect(BuffIconCooldownViewer:GetAlpha() == 1, "Blizzard BuffIconCooldownViewer restores alpha=1 while Edit Mode is open")
EditModeManagerFrame:Hide()
ns.Core.syncBlizzardCdmVisibility()
expect(BuffIconCooldownViewer:GetAlpha() == 0, "Blizzard BuffIconCooldownViewer hides again after Edit Mode closes")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
cdmIcon.isActive = false
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 0, "Fingers of Frost clears immediately when CDM icon deactivates")
C_Secrets = nil; C_CooldownViewer = nil; BuffIconCooldownViewer = nil

-- Case 3e: Secret-safe Fire Mage Hot Streak via castTime ratio (Pyroblast vs Fireball — requires knowing Pyroblast!)
local fakeCastTimes = { Pyroblast = 6000, Fireball = 3000 }
C_Spell = {
	GetSpellInfo = function(q)
		local ct = fakeCastTimes[q]
		if ct ~= nil then return { castTime = ct } end
		return nil
	end,
	GetSpellName = function(id) return (id == 11366 and "Pyroblast") or (id == 133 and "Fireball") or nil end,
}
knownSpells[11366] = false
fakeCastTimes.Pyroblast = 0
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 0, "Frost/Arcane Mage without Pyroblast NEVER false-triggers Hot Streak via castTimeRatio!")
knownSpells[11366] = true
fakeCastTimes.Pyroblast = 6000
fire("SPELLS_CHANGED"); runTimers(1) -- (as the game does when a spell is learned)
fire("UNIT_AURA", "player") -- establish baseline ratio 6000/3000 = 2.0
expect(ns.Overlay.getVisibleSlotCount() == 0, "Normal Pyroblast cast time does not trigger Hot Streak")
fakeCastTimes.Pyroblast = 0 -- Hot Streak makes Pyroblast instant!
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 2, "Instant Pyroblast castTime ratio triggers Hot Streak even with secret combat auras!")
fakeCastTimes.Pyroblast = 6000
fire("UNIT_AURA", "player")
expect(ns.Overlay.getVisibleSlotCount() == 0, "Hot Streak clears immediately when Pyroblast castTime returns to normal")
C_Spell = nil

-- Scenario 4: Spec Set 1-click theme + Cross-Class Visual Overlay Picker + Mouse HUD + Live Preview
-- First verify combat preview refusal (must NEVER pause AuraEngine / hide real procs in combat!)
expect(ns.Core.setTestMode(true, "MAGE") == false, "Refuses starting Live Preview during combat so real procs are never hidden")
expect(ns.Core.isPreviewActive() == false, "Preview remains inactive after combat refusal")
inCombat = false
fire("PLAYER_REGEN_ENABLED")
expect(ns.Core.applySpecSet("MAGE", "fire") == true, "1-click Mage Fire Spec Set applies cleanly")
expect(ns.Core.db().rules.mage_hot_streak.art == "blizz_fire", "Mage Fire Set assigns authentic WoW Hot Streak arc")
expect(ns.Core.db().rules.mage_wake_of_fire.art == "blizz_molten", "Mage Fire Set assigns distinct WoW Molten Core arc to the 2nd Fire proc")
expect(ns.Core.db().rules.mage_fingers_of_frost.art == "blizz_frost", "Mage Fire Set leaves a Frost proc its own ice picture")
expect(ns.Core.db().rules.mage_missile_barrage.art == "blizz_arcane", "Mage Fire Set keeps 3rd side skill visually distinct")
expect(ns.Core.db().rules.mage_shatter_frozen.art == "blizz_top_rime", "Mage Fire Set leaves Frostbite its own ice arch")
expect(ns.Core.applySpecSet("MAGE", "frost") == true, "1-click Mage Frost Spec Set applies cleanly")
expect(ns.Core.db().rules.mage_shatter_frozen.art == "blizz_top_rime", "Mage Frost Set assigns authentic WoW Rime frost top arch to Frostbite")
do
	local rules = ns.Core.db().rules
	expect(ns.Core.applySpecSet("MAGE", "runes") and rules.mage_hot_streak.art == "blizz_runes" and rules.mage_fingers_of_frost.art == "blizz_runes"
		and rules.mage_missile_barrage.art == "blizz_runes" and rules.mage_wits_end.art == "blizz_comet" and rules.mage_shatter_frozen.art == "blizz_top_circle"
		and rules.mage_clearcasting.art == "blizz_top_tide", "A class set: its side picture for the main proc of every build, others for what comes beside it")
	-- No proc of one school under the picture of another: Clearcasting must not look like a Frost proc
	local school = { blizz_frost = "frost", blizz_top_rime = "frost", blizz_top_brainfreeze = "frost",
		blizz_fire = "fire", blizz_molten = "fire", blizz_top_impact = "fire", blizz_top_lockload = "fire",
		blizz_arcane = "arcane", blizz_runes = "arcane", blizz_top_stars = "arcane", blizz_top_circle = "arcane", blizz_top_void = "arcane",
		blizz_clearcast = "no color", blizz_top_generic = "no color" }
	for _, id in ipairs({ "fire", "arcane", "frostfire", "frost" }) do
		ns.Core.applySpecSet("MAGE", id)
		local bad = {}
		for _, r in ipairs(ns.RULES) do
			local art = r.class == "MAGE" and rules[r.id].art
			if art and (not r.build or (school[art] or r.build) ~= r.build) then bad[#bad + 1] = r.id end
		end
		expect(#bad == 0, "The " .. id .. " set: no mage proc has a picture of another school " .. table.concat(bad, " "))
	end
	local arcane = ns.RULE_BY_ID.mage_missile_barrage.color
	expect(rules.mage_clearcasting.art == "blizz_top_circle" and rules.mage_missile_barrage.color[1] == arcane[1] and rules.mage_missile_barrage.color[2] == arcane[2],
		"The frost set: Clearcasting has the Arcane circle, and the glow of Missile Barrage stays violet")
end

-- Cross-class Visual Overlay Picker, as WoW Forever builds it: 5 tabs
C_Secrets = { GetSpellAuraSecrecy = function() return 1 end }
ns.UI.openRuleArtPicker("mage_fingers_of_frost")
C_Secrets = nil
expect(_G.SpellForeverArtPicker and _G.SpellForeverArtPicker:IsShown() == true, "Visual Overlay Picker opens for Mage Fingers of Frost")
expect(#_G.SpellForeverArtPicker.allCards == #ns.ART_STYLES and #_G.SpellForeverArtPicker.tabBtns == 5, "Picker shows every picture, in 5 tabs")
do
	local p = _G.SpellForeverArtPicker
	local box = place(p)
	local function edges(f)
		local r = place(f)
		return r[1] - r[3] / 2, r[1] + r[3] / 2, r[2] - r[4] / 2, r[2] + r[4] / 2
	end
	local cards = {}
	for _, c in ipairs(p.allCards) do cards[#cards + 1] = c end
	for _, b in ipairs(p.tabBtns) do cards[#cards + 1] = b end
	local bad = {}
	for i, a in ipairs(cards) do
		local l, r, b, t = edges(a)
		if l < box[1] - box[3] / 2 + 8 or r > box[1] + box[3] / 2 - 8 or b < box[2] - box[4] / 2 + 8 then bad[#bad + 1] = tostring(a.artId or a._text) end
		for j = i + 1, #cards do
			local o = cards[j]
			if not a.artId or not o.artId or a.groupId == o.groupId then
				local l2, r2, b2, t2 = edges(o)
				if l < r2 and l2 < r and b < t2 and b2 < t then bad[#bad + 1] = tostring(a.artId or a._text) .. "/" .. tostring(o.artId or o._text) end
			end
		end
	end
	expect(#bad == 0, "every card and tab fits in the picker, none over another " .. table.concat(bad, " "))
end
local holyCard, execCrownCard
for _, card in ipairs(_G.SpellForeverArtPicker.sideCards) do
	if card.artId == "holy" then holyCard = card end
end
for _, card in ipairs(_G.SpellForeverArtPicker.crownCards) do
	if card.artId == "crown_execute" then execCrownCard = card end
end
expect(holyCard ~= nil and execCrownCard ~= nil, "Picker exposes all side arcs and crowns across classes")
holyCard._OnClick(holyCard)
expect(ns.Core.db().rules.mage_fingers_of_frost.art == "holy", "Mage can pick Paladin Holy Wings overlay on Fingers of Frost")
expect(ns.Core.db().rules.mage_fingers_of_frost.position ~= "TOP", "Picking side arc keeps side orientation")
execCrownCard._OnClick(execCrownCard)
expect(ns.Core.db().rules.mage_fingers_of_frost.art == "crown_execute", "Mage can pick Warrior Execute Crown overlay on Fingers of Frost")
expect(ns.Core.db().rules.mage_fingers_of_frost.position == "TOP", "Picking a crown auto-switches slot to TOP to prevent squishing")
_G.SpellForeverArtPicker.resetBtn._OnClick(_G.SpellForeverArtPicker.resetBtn)
expect(ns.Core.db().rules.mage_fingers_of_frost.art == nil, "Default button cleanly resets rule art back to built-in default")
expect(ns.Core.isPreviewActive() == true and ns.Core.isPreviewFrozen() == true, "ArtPicker preview stays 100% frozen while picker is open")
_G.SpellForeverArtPicker:Hide()
expect(ns.Core.isPreviewActive() == false, "Closing ArtPicker cleanly ends its pinned preview")

-- The Custom tab: picture and slot of a rule that was added before
do
	local db = ns.Core.db()
	for _ = 2, 5 do ns.Core.addCustomRule({ name = "Filler", auraInput = "99200", position = "BOTH", art = "frost" }) end
	ns.UI.openTab(3)
	for _, f in ipairs(frames) do
		if f._text == "+ Add" or f._text == "+ Ekle" then f._OnClick(f) break end
	end
	expect(#db.customRules == 6, "a buff is added with one click")
	local mine = db.customRules[6]
	local row
	for _, f in ipairs(frames) do
		if rawget(f, "artBtn") and not rawget(f, "chk") and rawget(f, "ruleId") == mine.id then row = f end
	end
	expect(row ~= nil and row:IsShown(), "the list turns to the new rule")
	local function eff() return ns.Parser.effectiveRule(mine, db.rules[mine.id]) end

	local seen = {}
	for _ = 1, #ns.POSITIONS do
		row.posBtn._OnClick(row.posBtn)
		local e = eff()
		local st, horiz = ns.ART_BY_ID[e.art], e.position == "TOP" or e.position == "BOTTOM"
		seen[e.position] = true
		expect(e.position == "NONE" or (st.kind == "crown") == horiz, "Slot: " .. e.position .. " with a picture made for it")
	end
	expect(seen.BOTH and seen.LEFT and seen.RIGHT and seen.TOP and seen.BOTTOM and seen.NONE, "Slot goes through every place")

	row.artBtn._OnClick(row.artBtn)
	local picker, card = _G.SpellForeverArtPicker, nil
	expect(picker:IsShown(), "Art opens the picker for the saved rule")
	for _, c in ipairs(picker.allCards) do if c.artId == "icon_light" then card = c end end
	local icon = ns.Core.getRuleIcon(eff())
	for _, b in ipairs(picker.tabBtns) do if b.groupId == "icon" then b._OnClick(b) end end
	card._OnClick(card)
	expect(eff().art == "icon_light" and eff().position == "TOP", "a frame for the icon goes to the top")
	expect(card.buffIcon._tex == icon and icon ~= nil, "its card shows the buff's own icon")

	local slot, ownFrame = {}, nil
	for _, f in ipairs(frames) do
		if rawget(f, "slotKey") then slot[f.slotKey] = f end
		if rawget(f, "own") == mine.id then ownFrame = f end
	end
	expect(ownFrame and ownFrame:IsShown() and ownFrame.tex._tex == 629198 and not slot.TOP_1:IsShown(), "the frame is on the screen, in no slot of the group")
	expect(ownFrame.buffIcon:IsShown() and ownFrame.buffIcon._tex == icon, "with the buff's own icon in it")
	ns.Core.setRuleOverride(mine.id, "position", "BOTTOM")
	slot.BOTTOM_1._parent._OnUpdate(slot.BOTTOM_1._parent, 0.1)
	expect(ownFrame:IsShown() and place(ownFrame)[2] < -200 and ownFrame.tex._uv[3] == 0, "at the bottom it is not upside down")
	ns.Core.setRuleOverride(mine.id, "art", "crown_fire")
	slot.BOTTOM_1._parent._OnUpdate(slot.BOTTOM_1._parent, 0.1)
	expect(not ownFrame:IsShown() and slot.BOTTOM_1:IsShown() and slot.BOTTOM_1.tex._uv[3] == 1, "another picture: no icon, in the group, turned over as before")
	ns.Core.setRuleOverride(mine.id, "art", "icon_light")

	-- A long buff that is nearly over: its frame is as whole as in the first second, a glow has drained
	ns.Core.stopPreview()
	local long = ns.Core.addCustomRule({ name = "Sim Long Buff", auraInput = "99001", art = "icon_light", position = "TOP" })
	fakeBuffs = { { spellId = 99001, name = "Sim Long Buff", icon = "a", applications = 0, duration = 3600, expirationTime = clock + 500 } }
	fire("UNIT_AURA", "player")
	local longFrame
	for _, f in ipairs(frames) do if rawget(f, "own") == long.id then longFrame = f end end
	local screen = longFrame._parent
	screen._OnUpdate(screen, 0.1)
	expect(longFrame:IsShown() and not longFrame.ghostTex:IsShown() and not longFrame.maskAttached, "a long buff nearly over: its frame is still whole")
	ns.Core.setRuleOverrides(long.id, { art = "crown_fire", position = "TOP" })
	screen._OnUpdate(screen, 0.1)
	expect(slot.TOP_1:IsShown() and slot.TOP_1.ghostTex:IsShown() and not longFrame:IsShown(), "a glow drains as before")
	-- a proc that is over fades out, and only then is gone
	fakeBuffs = {}
	fire("UNIT_AURA", "player")
	local fading = slot.TOP_1:IsShown() and ns.Overlay.getVisibleSlotCount() == 0
	advance(0.15) screen._OnUpdate(screen, 0.15)
	local half = slot.TOP_1:GetAlpha()
	advance(0.2) screen._OnUpdate(screen, 0.2)
	expect(fading and half > 0.2 and half < 0.8 and not slot.TOP_1:IsShown() and slot.TOP_1:GetAlpha() == 1,
		"a proc that is over fades out, then is gone (" .. tostring(half) .. ")")
	ns.Core.removeCustomRule(long.id)
	fire("UNIT_AURA", "player")
	picker:Hide()
	expect(_G.SpellForeverMain:IsShown(), "closing the picker brings the window back")
	ns.UI.refresh() -- (the page's OnShow, which the game fires with the window's)
	expect(row.artBtn._text:find("Holy Light") or row.artBtn._text:find("Kutsal"), "the row names the new picture")
	db.ownPlaces[mine.id], db.ownSizes[mine.id] = { x = 1, y = 2 }, 1.2
	db.overlayPlaces.Test = { own = { [mine.id] = { x = 1, y = 2 } } }
	for i = #db.customRules, 2, -1 do ns.Core.removeCustomRule(db.customRules[i].id) end
	expect(db.rules[mine.id] == nil and db.ownPlaces[mine.id] == nil and db.ownSizes[mine.id] == nil and next(db.overlayPlaces.Test.own) == nil,
		"a removed rule leaves no settings behind")
	db.overlayPlaces.Test = nil
	ns.UI.toggle()
end

ns.Core.db().cursorStyle = "nova_flare"
ns.Core.db().cursorTrail = "rainbow_comet"
ns.Core.changed()
expect(ns.CursorHUD.currentStyle() == "nova_flare", "Player can switch Mouse HUD core style live to Supernova Flare")
expect(ns.CursorHUD.currentTrail() == "rainbow_comet", "Player can switch Comet Sparkle trail live to Rainbow Prism")
ns.Core.applySpecSet("MAGE", "fire")
expect(ns.Core.db().cursorStyle == "nova_flare", "Applying a Spec Set NEVER overwrites the player's unified Mouse HUD style")
ns.Core.setTestMode(true, "WARRIOR")
expect(ns.Overlay.getVisibleSlotCount() >= 3, "Live preview can preview Warrior skills cleanly from any class")
ns.Core.setTestMode(false)
-- Test panel auto-hide during single-rule preview: stays 100% frozen indefinitely (NO 4s expiry!), restores on Stop, cancels in combat!
inCombat = false
fire("PLAYER_REGEN_ENABLED")
ns.UI.toggle()
expect(_G.SpellForeverMain:IsShown() == true, "Main window opens cleanly")
ns.Core.setRuleOverride("mage_clearcasting", "position", "NONE")
ns.UI.hideForPreview("Preview")
ns.Core.previewRule("mage_clearcasting")
expect(_G.SpellForeverMain:IsShown() == false, "Main window auto-hides while previewing overlays")
expect(_G.SpellForeverPreviewBar:IsShown() == true, "Floating top Back-to-Panel bar shows during preview")
expect(ns.Core.isPreviewFrozen() == true, "Single-rule Test starts 100% FROZEN just like Live Preview")
expect(ns.Core.activeActivations()[1].position == "TOP", "TOP rule set to Glow Only still previews cleanly in its natural TOP slot (never mimics FoF sides!)")
advance(20.0)
ns.Core.evaluate()
expect(ns.Core.isPreviewActive() == true, "Single-rule Test NEVER auto-closes after 4s — stays frozen until Stop/Esc")
expect(_G.SpellForeverMain:IsShown() == false, "Main window stays hidden while user is still taking screenshots")
ns.Core.stopPreview()
expect(_G.SpellForeverMain:IsShown() == true, "Clicking Stop cleanly restores main window")
expect(_G.SpellForeverPreviewBar:IsShown() == false, "Floating top preview bar hides cleanly on Stop")
-- Simulate entering combat during preview -> cancels preview and NEVER pops main window mid-combat!
ns.UI.hideForPreview("Preview")
ns.Core.setTestMode(true, "MAGE")
inCombat = true
fire("PLAYER_REGEN_DISABLED")
expect(ns.Core.isTestMode() == false, "Entering combat immediately cancels active preview so real procs are never suppressed")
expect(_G.SpellForeverPreviewBar:IsShown() == false, "Preview bar hides immediately when entering combat")
expect(_G.SpellForeverMain:IsShown() == false, "Main window NEVER pops open mid-combat when preview cancels")
ns.Core.clearRuleOverride("mage_clearcasting", "position")

inCombat = false
fire("PLAYER_REGEN_ENABLED")
SlashCmdList["SPELLFOREVER"]("test")
expect(ns.Core.isTestMode() == true, "/sf test enables live preview mode")
expect(ns.Core.isPreviewFrozen() == true, "Live preview starts FROZEN (100% full, zero drain) for easy screenshots")
expect(SpellForeverProcStrip._OnDragStart == nil, "the proc strip has no drag of its own")
do
	local has = {}
	for _, f in ipairs(frames) do
		local s = f.GetText and f:GetText()
		if type(s) == "string" then has[s] = true end
	end
	expect(has["Timer Size"] or has["Süre Yazi Boyutu"], "the Display tab is built")
	for _, s in ipairs({ "Offset X", "Offset Y", "Lock Position (disable dragging)", "Reset Positions", "Move Strip",
		"Yatay Kaydirma X", "Dikey Kaydirma Y", "Konumu Kilitle (sürüklemeyi kapat)", "Konumlari Sifirla", "Çubugu Tasi" }) do
		expect(not has[s], "no place setting of our own: " .. s)
	end
end
expect(ns.Overlay.getVisibleSlotCount() >= 3, "Live preview renders balanced Mage side + top crown showcase")
do
	local a1 = ns.Core.activeActivations()[1]
	local remBefore = a1 and a1.remaining or 0
	expect(a1 and a1.frozen == true and a1.noDrain == true, "Frozen live preview marks overlays full & non-draining")
	advance(15.0)
	if _G.SpellForeverOverlayRoot and _G.SpellForeverOverlayRoot._OnUpdate then
		_G.SpellForeverOverlayRoot._OnUpdate(_G.SpellForeverOverlayRoot, 15.0)
	end
	expect(a1.remaining == remBefore, "Frozen live preview timers never drain or disappear while taking screenshots")
	-- Toggle to looping live drain mode
	ns.Core.togglePreviewFreeze()
	expect(ns.Core.isPreviewFrozen() == false, "Clicking Freeze toggle switches to looping live drain demo")
	local aLive = ns.Core.activeActivations()[1]
	expect(aLive and aLive.loopDrain == true and not aLive.frozen, "Unfrozen live preview loops drain smoothly")
end
SlashCmdList["SPELLFOREVER"]("test")
expect(ns.Core.isTestMode() == false, "/sf test again stops preview")
-- Test single-rule live drain toggle + /sf ss clean screenshot showcase mode!
ns.UI.hideForPreview("Stop")
ns.Core.previewRule("mage_fingers_of_frost")
ns.Core.togglePreviewFreeze()
expect(ns.Core.isPreviewFrozen() == false, "Single-rule Test can switch to looping live drain cleanly")
expect(ns.Core.activeActivations()[1].loopDrain == true, "Unfrozen single-rule Test loops drain instead of closing")
advance(20.0)
ns.Core.evaluate()
expect(ns.Core.isPreviewActive() == true, "Unfrozen single-rule Test stays visible until Stop/Esc")
ns.Core.stopPreview()
SlashCmdList["SPELLFOREVER"]("ss")
expect(ns.Core.isTestMode() == true and ns.Core.isPreviewFrozen() == true, "/sf ss starts clean frozen screenshot mode")
expect(_G.SpellForeverPreviewBar:IsShown() == false, "/sf ss hides the top preview bar for spotless full-screen captures")
SlashCmdList["SPELLFOREVER"]("ss")
expect(ns.Core.isTestMode() == false, "/sf ss again exits clean screenshot mode")
inCombat = true
fire("PLAYER_REGEN_DISABLED")

-- Scenario 5: Leave combat -> Mouse HUD hides IMMEDIATELY even if UnitAffectingCombat lags 1 frame on PLAYER_REGEN_ENABLED!
fakeBuffs = {}
fire("UNIT_AURA", "player")
inCombat = true -- intentionally true on the event frame to simulate real WoW engine lag!
fire("PLAYER_REGEN_ENABLED")
expect(ns.CursorHUD.isVisible() == false, "Mouse HUD hides immediately on PLAYER_REGEN_ENABLED even with 1-frame API lag")
inCombat = false
-- Scenario 5b: Smart Blizzard-Compatible Mouse HUD (FULLSCREEN strata, mouselook/drag/AoE/map suppression, OOC soft fade & idle decay, ArtPicker UI.toggle safety!)
do
	expect(_G.SpellForeverCursorHUD:GetFrameStrata() == "FULLSCREEN", "CursorHUD sits in FULLSCREEN strata (above DIALOG pickers, below GameTooltip!)")
	expect(_G.SpellForeverCursorTrail:GetFrameStrata() == "FULLSCREEN", "CursorTrail sits in FULLSCREEN strata below CursorHUD and below GameTooltip")
	ns.Core.db().cursorMode = "always"
	ns.Core.db().cursorHideOnMouselook = true
	ns.Core.db().cursorIdleFade = true
	ns.Core.changed()
	expect(ns.CursorHUD.isVisible() == true, "Always Visible Mouse HUD shows out of combat")
	expect(ns.CursorHUD.currentFade() <= 0.35, "Out-of-combat Always Visible starts at soft 32% alpha (never loud over UI!)")
	-- Simulate mouse sitting still for 2.0s out of combat -> fades smoothly to 0
	for _ = 1, 25 do
		if _G.SpellForeverCursorHUD._OnUpdate then _G.SpellForeverCursorHUD._OnUpdate(_G.SpellForeverCursorHUD, 0.1) end
	end
	expect(ns.CursorHUD.currentFade() < 0.05, "Stationary out-of-combat Mouse HUD fades cleanly down to 0 after idle")
	-- Simulate RMB mouselook -> suppresses ring + trail cleanly
	IsMouselooking = function() return true end
	if _G.SpellForeverCursorHUD._OnUpdate then _G.SpellForeverCursorHUD._OnUpdate(_G.SpellForeverCursorHUD, 0.05) end
	expect(ns.CursorHUD.isSuppressed() == true, "Mouse HUD suppresses cleanly during RMB IsMouselooking()")
	expect(_G.SpellForeverCursorTrail:IsShown() == false, "Comet trail hides cleanly during mouselook (no brightness spike or lingering particles)")
	IsMouselooking = function() return false end
	-- Simulate dragging an item on cursor -> suppresses cleanly
	GetCursorInfo = function() return "item", 12345 end
	if _G.SpellForeverCursorHUD._OnUpdate then _G.SpellForeverCursorHUD._OnUpdate(_G.SpellForeverCursorHUD, 0.05) end
	expect(ns.CursorHUD.isSuppressed() == true, "Mouse HUD suppresses cleanly while dragging an item/spell (GetCursorInfo)")
	GetCursorInfo = function() return nil end
	-- Simulate ground AoE spell targeting -> suppresses cleanly
	SpellIsTargeting = function() return true end
	if _G.SpellForeverCursorHUD._OnUpdate then _G.SpellForeverCursorHUD._OnUpdate(_G.SpellForeverCursorHUD, 0.05) end
	expect(ns.CursorHUD.isSuppressed() == true, "Mouse HUD suppresses cleanly during ground AoE targeting (SpellIsTargeting)")
	SpellIsTargeting = function() return false end
	-- Simulate World Map open -> suppresses cleanly
	WorldMapFrame = frameStub("WorldMapFrame")
	WorldMapFrame:Show()
	if _G.SpellForeverCursorHUD._OnUpdate then _G.SpellForeverCursorHUD._OnUpdate(_G.SpellForeverCursorHUD, 0.05) end
	expect(ns.CursorHUD.isSuppressed() == true, "Mouse HUD suppresses cleanly while WorldMapFrame is open")
	WorldMapFrame:Hide()
	if _G.SpellForeverCursorHUD._OnUpdate then _G.SpellForeverCursorHUD._OnUpdate(_G.SpellForeverCursorHUD, 0.05) end
	expect(ns.CursorHUD.isSuppressed() == false, "Mouse HUD resumes cleanly once Blizzard conflict ends")
	ns.Core.db().cursorMode = "combat"
	ns.Core.changed()

	-- Verify UI.toggle() closes ArtPicker cleanly so frozen previews can never be stranded!
	if _G.SpellForeverMain:IsShown() then ns.UI.toggle() end
	ns.UI.toggle()
	ns.UI.openRuleArtPicker("mage_hot_streak")
	expect(_G.SpellForeverArtPicker:IsShown() == true, "ArtPicker opens cleanly")
	ns.UI.toggle()
	expect(_G.SpellForeverArtPicker:IsShown() == false, "UI.toggle() closes ArtPicker cleanly before re-opening main window")
	expect(ns.Core.isPreviewActive() == false, "UI.toggle() leaves zero stranded previews")
	ns.UI.toggle()
end
-- Scenario 6: Native WoW Forever 1.60 / Midnight AuraContainer Engine (player buffs + target Frostbite + 1/2 stack split!)
do
	local origCreateFrame = CreateFrame
	local createdContainers = {}
	C_Secrets = { GetSpellAuraSecrecy = function() return 1 end }
	C_AddOns = { LoadAddOn = function(name) return name == "Blizzard_AuraContainer", nil end }
	Enum = {
		StatusBarFillStyle = { Standard = 0, Center = 1, StandardNoRangeFill = 2 },
		StatusBarTimerDirection = { RemainingTime = 1 },
		NumericRuleFormatRounding = { Up = 1 },
	}
	AuraContainerSortMethod = { ExpirationOnly = 1 }
	AuraContainerSortDirection = { Reverse = 1 }
	C_StringUtil = {
		CreateNumericRuleFormatter = function() return { AddBreakpoint = function() end } end,
	}
	CreateFrame = function(ftype, name, parent, template)
		if ftype == "AuraContainer" then
			local c = frameStub(name, parent)
			c._slots = {}
			c._enabled = {}
			c.SetUnit = function(self, u) self._unit = u end
			c.SetEnabled = function(self, v) self._on = v end
			c.editModePreviewEnabled = true -- (as the game's template has it)
			c.SetEditModePreviewEnabled = function(self, v) self.editModePreviewEnabled = v end
			c.UpdateAllAuras = function() end
			c.SetAuraSlotEnabled = function(self, key, en) self._enabled[key] = en end
			c.AddAuraSlot = function(self, key, filter, opts)
				local btn = frameStub(key, self)
				local appBar = frameStub()
				appBar.durationBar = frameStub()
				appBar.durationBar.GetStatusBarTexture = function() return frameStub() end
				appBar.customTexture = frameStub()
				appBar.customTexture.pulse = frameStub()
				appBar.ghostTexture = frameStub()
				appBar.buffIcon = frameStub()
				appBar.buffIcon:Hide()
				appBar.durationMask = frameStub()
				appBar.durationText = frameStub()
				btn.pulsableItem = { applicationBar = appBar, spentGhost = frameStub() }
				btn.pulsableItem.spentGhost:Hide()
				btn.SetApplicationBar = function(b, _, cfg) b._appCfg = cfg end
				btn.SetDurationBar = function(b, _, cfg) b._durCfg = cfg end
				btn.SetDurationText = function(b) b._hasDurText = true end
				self._slots[key] = { filter = filter, opts = opts, btn = btn }
				if opts and opts.initializeFrame then opts.initializeFrame(btn) end
				return btn
			end
			createdContainers[#createdContainers + 1] = c
			return c
		end
		return origCreateFrame(ftype, name, parent, template)
	end

	-- Reload AuraEngine cleanly inside simulated Forever environment
	local aeChunk = assert(loadfile(dir .. "/AuraEngine.lua"))
	local aeNs = {
		Camera = ns.Camera, Parser = ns.Parser, Glow = ns.Glow, RULES = ns.RULES, TEX = ns.TEX,
		CROWN_FOR_ART = ns.CROWN_FOR_ART, SIDE_FOR_CROWN = ns.SIDE_FOR_CROWN,
		ART_BY_ID = ns.ART_BY_ID, hasNativeBlizzOverlays = ns.hasNativeBlizzOverlays,
		resolveArtTexture = ns.resolveArtTexture, isIconFrame = ns.isIconFrame, ICON_FRAME_STRATA = ns.ICON_FRAME_STRATA, placeBuffIcon = ns.placeBuffIcon, iconTimeSize = ns.iconTimeSize, newIconSwipe = ns.newIconSwipe, placeIconSwipe = ns.placeIconSwipe, drawEnd = ns.drawEnd, clearEnd = ns.clearEnd, Core = ns.Core,
	}
	aeChunk(ADDON, aeNs)
	expect(aeNs.AuraEngine.init() == true, "Native AuraEngine activates cleanly on WoW Forever 1.60 / Midnight")
	expect(#createdContainers == 2, "AuraEngine creates both player and target AuraContainers")
	aeNs.AuraEngine.registerClassRules("MAGE", {}, ns.Core.db())
	expect(aeNs.AuraEngine.getRegisteredCount() >= 10, "AuraEngine registers Mage player buffs and target Frostbite debuff")

	local pCont, tCont = createdContainers[1], createdContainers[2]
	local fofA = pCont._slots["sf_mage_fingers_of_frost_A"]
	local fofB = pCont._slots["sf_mage_fingers_of_frost_B"]
	expect(fofA ~= nil and fofB ~= nil, "Fingers of Frost registers Left (A) and Right (B) native AuraSlots")
	expect(fofA.opts.candidateFilters.includeSpellIDs[400670] == true, "Fingers of Frost includes WoW Forever spell ID 400670")
	expect(fofA.btn._appCfg == nil and fofB.btn._appCfg.minApplications == 2, "Fingers of Frost Left skips SetApplicationBar (always lit at 0/1/2 apps), Right requires 2 stacks")
	expect(fofA.opts.templateNames[1] == "SpellForeverAuraSlotTemplate" and fofB.opts.templateNames[1] == "SpellForeverStackSlotRightTemplate", "Fingers of Frost picks non-stack Left XML template and stack-gated Right XML template")
	expect(fofA.btn.pulsableItem.spentGhost:IsShown() == false and fofB.btn.pulsableItem.spentGhost:IsShown() == true, "Fingers of Frost 2nd stack fades into dimmed spentGhost silhouette when 1 charge is cast")

	local frzA = tCont._slots["sf_mage_shatter_frozen_A"]
	expect(frzA ~= nil and frzA.filter == "HARMFUL", "Frozen Target (Frostbite/Nova) registers on TARGET HARMFUL AuraContainer")
	expect(frzA.opts.templateNames[1] == "SpellForeverAuraSlotTopTemplate" and frzA.btn._appCfg == nil, "Frozen Target uses sized visible-by-default Top XML template without SetApplicationBar (works on 1st lazy combat cast after /reload!)")
	expect(frzA.opts.candidateFilters.includeSpellIDs[12494] == true, "Frozen Target includes Frostbite (12494) for Top Crown display")
	expect(frzA.opts.candidateFilters.includeSpellIDs[122] == true and frzA.opts.candidateFilters.includeSpellIDs[10230] == true, "Frozen Target includes Frost Nova ranks (122..10230) on TARGET HARMFUL AuraContainer")
	expect(aeNs.AuraEngine.handlesGlow("mage_shatter_frozen") == true, "Frozen Target (Frost Nova / Frostbite) drives native secret-safe action bar glows in combat!")
	expect(aeNs.AuraEngine.getNativeGlowCount() >= 4, "Native AuraEngine glows bind Ice Lance + Cone of Cold for both Frost Nova and Fingers of Frost!")

	-- Verify Glow Only (overlayEnabled = false) hides overlay art while keeping native action bar glows active!
	local glowOnlyCfg = {}
	for k, v in pairs(ns.Core.db()) do glowOnlyCfg[k] = v end
	glowOnlyCfg.overlayEnabled = false
	glowOnlyCfg.glowEnabled = true
	aeNs.AuraEngine.applySettings(glowOnlyCfg)
	expect(tCont._enabled["sf_mage_shatter_frozen_A"] == true, "Frost Nova target slot stays active when Show Overlays is off and Glow Action Buttons is on")
	expect(frzA.btn.pulsableItem.applicationBar.customTexture:IsShown() == false, "Overlay art stays hidden in Glow Only mode while native button glows remain active")
	expect(aeNs.AuraEngine.handlesGlow("mage_shatter_frozen") == true, "Native Frost Nova button glows remain active in Glow Only mode")
	aeNs.AuraEngine.applySettings(ns.Core.db())

	-- Verify lazy mid-combat targetContainer slot initialization (e.g. first Frost Nova cast after reload with no target!)
	local lazySlot = tCont._slots["sf_mage_shatter_frozen_A"]
	inCombat = true
	if lazySlot and lazySlot.opts and lazySlot.opts.initializeFrame then
		lazySlot.opts.initializeFrame(lazySlot.btn)
	end
	expect(aeNs.AuraEngine.handlesGlow("mage_shatter_frozen") == true, "Lazy mid-combat Frost Nova slot init attaches native button glows immediately!")
	aeNs.AuraEngine.syncButtonGlows(ns.Core.db(), {})
	expectNoCombatViolations("ZERO combat lockdown violations during native AuraEngine action bar glow sync!")
	inCombat = false

	expect(pCont.editModePreviewEnabled == false and tCont.editModePreviewEnabled == false, "the game's made-up auras of Edit Mode are off in our containers: real procs show in a fight")

	-- The buff's own icon in a frame, and a rule that moved to another side, in the game's own half
	do
		local db = ns.Core.db()
		local bar = fofA.btn.pulsableItem.applicationBar
		expect(not bar.buffIcon:IsShown(), "no icon in a side picture")
		ns.Core.setRuleOverrides("mage_fingers_of_frost", { art = "icon_fel", position = "BOTTOM" })
		aeNs.AuraEngine.applySettings(db)
		expect(bar.customTexture._tex == 1466424 and bar.customTexture._uv[3] == 0, "the game's half draws the frame, the right way up")
		expect(bar.buffIcon:IsShown() and bar.buffIcon._tex == ns.Core.getRuleIcon(ns.RULE_BY_ID.mage_fingers_of_frost), "with the buff's icon")
		local size = fofA.btn._w * 49 / 256
		expect(math.abs(bar.buffIcon._w - size) < 0.01, "in the frame's size")
		expect(not bar.durationMask:IsShown() and not bar.ghostTexture:IsShown(), "and whole to the end: it does not drain")
		expect(math.abs(place(fofA.btn)[2] + 96 + 74 + 59) < 0.01 and place(fofA.btn)[1] == 0, "under the group's own bottom picture")
		db.ownPlaces.mage_fingers_of_frost, db.ownSizes.mage_fingers_of_frost = { x = -410, y = 222 }, 1.5
		db.overlayOffsetX, db.overlayOffsetY = 33, -44
		aeNs.AuraEngine.applySettings(db)
		local p = place(fofA.btn)
		expect(math.abs(p[1] + 410) < 0.01 and math.abs(p[2] - 222) < 0.01 and p[3] == 354 and bar.durationText._fontSize == ns.iconTimeSize(db, 354),
			"moved in Edit Mode: there, in its own size, wherever the group is")
		inCombat = true
		db.ownPlaces.mage_fingers_of_frost = { x = 0, y = 0 }
		aeNs.AuraEngine.applySettings(db)
		expect(math.abs(place(fofA.btn)[1] + 410) < 0.01, "the game's half does not move in a fight")
		expectNoCombatViolations("a place of its own: no protected call in a fight")
		inCombat = false
		db.ownPlaces, db.ownSizes, db.overlayOffsetX, db.overlayOffsetY = {}, {}, 0, 0
		ns.Core.clearRuleOverride("mage_fingers_of_frost")
		aeNs.AuraEngine.applySettings(db)
		expect(not bar.buffIcon:IsShown() and fofA.btn._pt[4] == 0 and bar.durationMask:IsShown(), "back on the sides: no icon, next to the character, and it drains")

		local function add(id, spell)
			aeNs.AuraEngine.registerRule({ id = id, custom = true, class = "ALL", trigger = "buff", name = id, spellIds = { spell },
				art = "frost", position = "BOTH" }, db, 0.56)
		end
		add("custom_sim1", 99300)
		add("custom_sim2", 99301)
		aeNs.AuraEngine.applySettings(db)
		local a, b = pCont._slots.sf_custom_sim1_A.btn, pCont._slots.sf_custom_sim2_A.btn
		expect(a._pt[4] == 0 and b._pt[4] < -60, "two new buffs on the sides stand next to each other, as after a reload")
		db.rules.custom_sim1 = { position = "BOTTOM", art = "icon_light" }
		aeNs.AuraEngine.applySettings(db)
		expect(place(a)[2] < -200 and a.pulsableItem.applicationBar.buffIcon:IsShown(), "moved to the bottom, with its icon")
		expect(b._pt[4] == 0, "and the other one moves up")
		db.rules.custom_sim1 = nil
		aeNs.AuraEngine.removeRule("custom_sim1")
		aeNs.AuraEngine.removeRule("custom_sim2")
	end

	-- The game's own half of the group follows the same place and size as the Lua half
	do
		local db = ns.Core.db()
		local old = { db.overlayOffsetX, db.overlayOffsetY, db.overlayScale, db.overlaySpread }
		local lua = {}
		for _, f in ipairs(frames) do
			if rawget(f, "slotKey") then lua[f.slotKey] = f end
		end
		local function same(a, b) -- (the game's crowns have always been 236 x 118, ours 240 x 120)
			for i = 1, 4 do if math.abs(a[i] - b[i]) > 1 + 4 * db.overlayScale then return false end end
			return true
		end
		for _, at in ipairs({ { 0, 0, 1.0, 128 }, { 140, -70, 1.0, 128 }, { 140, -70, 1.5, 128 }, { -33, 12, 0.6, 200 } }) do
			db.overlayOffsetX, db.overlayOffsetY, db.overlayScale, db.overlaySpread = at[1], at[2], at[3], at[4]
			ns.Core.changed()
			aeNs.AuraEngine.applySettings(db)
			local f, t = fofA.btn.pulsableItem.applicationBar.durationText, frzA.btn.pulsableItem.applicationBar.durationText
			local grow = at[3]
			expect(same(place(fofA.btn), place(lua.LEFT_1)) and same(place(fofB.btn), place(lua.RIGHT_1))
				and same(place(frzA.btn), place(lua.TOP_1)) and f._fontSize == math.floor(22 * grow + 0.5) and t._fontSize == f._fontSize,
				string.format("native and Lua pictures are one group at %d, %d, size %d%%, spread %d", at[1], at[2], at[3] * 100, at[4]))
		end
		db.overlayOffsetX, db.overlayOffsetY, db.overlayScale, db.overlaySpread = unpack(old)
		ns.Core.changed()
	end

	CreateFrame = origCreateFrame
	C_Secrets = nil; C_AddOns = nil; Enum = nil; AuraContainerSortMethod = nil; AuraContainerSortDirection = nil; C_StringUtil = nil
end

-- Scenario 7: Universal Zero-Taint Action Bar Discovery (LibActionButton-ElvUI/BT4, Dominos probe, Rank/Multi-clause/Conditional Macros, UIHider, Masque FrameLevel, [combat] statehidden vs Disabled Bars, Mouseover Fade)
do
	-- 7a. Anonymous LibActionButton-1.0-ElvUI button (no global name, uses GetSpellId + GetHotkey + Masque/ElvUI high-level Border!)
	local elvSpellId = 30455 -- Ice Lance
	local elvBtn = frameStub(nil, UIParent)
	elvBtn.GetObjectType = function() return "CheckButton" end
	elvBtn.GetSpellId = function() return elvSpellId end
	elvBtn.GetAction = function() return "spell", elvSpellId end
	elvBtn.GetHotkey = function() return "SHIFT-F" end
	elvBtn.GetCenter = function() return 420, 110 end
	elvBtn.GetWidth = function() return 36 end
	elvBtn.GetHeight = function() return 36 end
	elvBtn.Border = frameStub()
	elvBtn.Border:SetFrameLevel(22)

	-- 7b. Out-of-combat hidden [combat] third-party bar (parent bar hidden via Blizzard statehidden=true!)
	local combatBar = frameStub("CustomCombatBar", UIParent)
	combatBar:SetAttribute("statehidden", true)
	combatBar:Hide()
	local combatBtn = frameStub(nil, combatBar)
	combatBtn.GetObjectType = function() return "CheckButton" end
	combatBtn.GetSpellId = function() return 11366 end -- Pyroblast
	combatBtn.GetAction = function() return "spell", 11366 end
	combatBtn.GetCenter = function() return 380, 110 end
	combatBtn.GetWidth = function() return 36 end
	combatBtn.GetHeight = function() return 36 end

	-- 7b2. Permanently disabled third-party bar (hidden WITHOUT statehidden / [combat] driver -> must NOT get phantom glow!)
	local disabledBar = frameStub("ElvUI_DisabledBar", UIParent)
	disabledBar:Hide()
	local disabledBtn = frameStub(nil, disabledBar)
	disabledBtn.GetObjectType = function() return "CheckButton" end
	disabledBtn.GetSpellId = function() return 11366 end -- Pyroblast
	disabledBtn.GetAction = function() return "spell", 11366 end
	disabledBtn.GetCenter = function() return 340, 110 end
	disabledBtn.GetWidth = function() return 36 end
	disabledBtn.GetHeight = function() return 36 end

	-- 7c. Custom Neuron / ConsolePort macrotext button with trinket line + ranked semicolon clauses!
	local neuronBtn = frameStub("NeuronBar1Button4", UIParent)
	neuronBtn.GetObjectType = function() return "CheckButton" end
	neuronBtn:SetAttribute("*type1", "macrotext")
	neuronBtn:SetAttribute("*macrotext1", "#showtooltip\n/use 13\n/cast [mod:shift] Frostbolt(Rank 1); [harm] Cone of Cold(Rank 5)")
	neuronBtn.GetCenter = function() return 460, 110 end
	neuronBtn.GetWidth = function() return 38 end
	neuronBtn.GetHeight = function() return 38 end

	-- 7c2. Dominos Bar 2 button (DominosActionButton1 is nil; probe DominosActionButton13 + conditional GetMacroBody fallback!)
	local domBtn = frameStub("DominosActionButton13", UIParent)
	domBtn.GetObjectType = function() return "CheckButton" end
	domBtn.action = 13
	domBtn.GetCenter = function() return 500, 110 end
	domBtn.GetWidth = function() return 36 end
	domBtn.GetHeight = function() return 36 end
	_G["DominosActionButton13"] = domBtn
	local origGetActionInfo = GetActionInfo
	GetActionInfo = function(slot)
		if slot == 13 then return "macro", 25 end -- conditional macro where GetMacroSpell returns nil out of combat!
		return origGetActionInfo(slot)
	end
	GetMacroBody = function(idx)
		if idx == 25 then return "#showtooltip\n/cast [@mouseover,harm,nodead][harm] Ice Lance(Rank 1)" end
		return nil
	end

	-- 7d. Blacklisted SpellBook button + click-casting unit frame must NEVER be picked up by EnumerateFrames!
	local spellbookPanel = frameStub("SpellBookFrame", UIParent)
	local spellbookBtn = frameStub("SpellButton1", spellbookPanel)
	spellbookBtn.GetObjectType = function() return "CheckButton" end
	spellbookBtn:SetAttribute("type", "spell")
	spellbookBtn:SetAttribute("spell", "Cone of Cold")
	spellbookBtn.GetWidth = function() return 36 end
	spellbookBtn.GetHeight = function() return 36 end

	local clickUnitBtn = frameStub("CustomRaidFrame1", UIParent)
	clickUnitBtn.GetObjectType = function() return "Button" end
	clickUnitBtn:SetAttribute("unit", "party1")
	clickUnitBtn:SetAttribute("type1", "spell")
	clickUnitBtn:SetAttribute("spell1", "Cone of Cold")
	clickUnitBtn.GetWidth = function() return 42 end
	clickUnitBtn.GetHeight = function() return 42 end

	-- 7e. Replaced Blizzard ActionButton1 parked inside ElvUI_HiddenParent must NEVER get a ghost glow!
	local hiddenParent = frameStub("ElvUI_HiddenParent", UIParent)
	local origBtn1Parent = btn1._parent
	btn1._parent = hiddenParent

	local labCallbacks = {}
	local fakeLab = {
		GetAllButtons = function() return { [elvBtn] = true, [combatBtn] = true, [disabledBtn] = true } end,
		-- Enforce REAL CallbackHandler-1.0 dot-call signature: (owner, eventName, fn) with NO leading lib arg!
		RegisterCallback = function(owner, ev, fn)
			expect(type(ev) == "string", "LAB RegisterCallback uses real CallbackHandler-1.0 signature (eventName is string: " .. tostring(ev) .. ")")
			labCallbacks[ev] = fn
		end,
	}
	_G.LibStub = setmetatable({
		IterateLibraries = function()
			local done = false
			return function()
				if not done then done = true; return "LibActionButton-1.0-ElvUI", fakeLab end
			end
		end,
	}, { __call = function(_, name) if name == "LibActionButton-1.0-ElvUI" then return fakeLab end end })

	-- 7f. A spell on another addon's bar: a secure button without a slot, for which the game's CalculateAction answers 1
	local dockBtns = {}
	for i = 1, 2 do
		local b = frameStub("DocksForeverTest" .. i, UIParent)
		b.GetObjectType = function() return "Button" end
		b:SetAttribute("type1", "spell")
		b:SetAttribute("spell1", "Fire Blast")
		b.GetID = function() return i - 1 end -- (the second one has a number, but casts a spell)
		b.CalculateAction = function(self) return self:GetAttribute("action") or 1 end
		b.GetCenter = function() return 540 + i * 40, 110 end
		b.GetWidth = function() return 36 end
		b.GetHeight = function() return 36 end
		dockBtns[i] = b
	end
	local enumList = { spellbookBtn, clickUnitBtn, neuronBtn, dockBtns[1], dockBtns[2] }
	_G.EnumerateFrames = function(prev)
		if prev == nil then return enumList[1] end
		for i = 1, #enumList do
			if enumList[i] == prev then return enumList[i + 1] end
		end
		return nil
	end

	-- Run full discovery via /sf scan (out of combat)
	SlashCmdList["SPELLFOREVER"]("scan")
	local st = ns.Glow.getDiscoveryStats()
	expect(st.lab >= 3, "Universal discovery found anonymous LibActionButton-1.0-ElvUI buttons via LibStub")
	expect(st.named3p == 1, "DominosActionButton13 discovered cleanly even when DominosActionButton1 is nil (via conditional GetMacroBody!)")
	expect(st.enum == 3, "EnumerateFrames fallback found Neuron wildcard *macrotext1 button and two dock buttons while rejecting SpellBook & click-cast unit frame")
	expect(labCallbacks["OnButtonCreated"] ~= nil and labCallbacks["OnButtonContentsChanged"] ~= nil and labCallbacks["OnButtonUpdate"] ~= nil, "Subscribed to real CallbackHandler-1.0 LibActionButton callbacks")

	local fofRule = ns.RULE_BY_ID["mage_fingers_of_frost"]
	local fofRects = ns.Glow.getMatchingButtonRects(fofRule, {})
	local sawElv, sawNeuron, sawDom, elvLvl = false, false, false, 0
	for _, r in ipairs(fofRects) do
		if r.btn == elvBtn then sawElv = true; elvLvl = r.level end
		if r.btn == neuronBtn then sawNeuron = true end
		if r.btn == domBtn then sawDom = true end
	end
	expect(sawElv == true, "ElvUI/LibActionButton Ice Lance button matched cleanly for native glow")
	expect(elvLvl >= 22, "FrameLevel automatically climbs above Masque/ElvUI Border child level (22)")
	expect(sawNeuron == true, "Neuron/ConsolePort ranked multi-clause macrotext Cone of Cold(Rank 5) matched cleanly after skipping /use 13")
	expect(sawDom == true, "Dominos conditional [@mouseover,harm] Ice Lance(Rank 1) macro matched via GetMacroBody fallback!")

	-- Verify Hot Streak skips ElvUI_HiddenParent ActionButton1 AND permanently disabled bar, binding ONLY [combat] statehidden bar!
	local hsRule = ns.RULE_BY_ID["mage_hot_streak"]
	local hsRects = ns.Glow.getMatchingButtonRects(hsRule, {})
	expect(#hsRects == 1 and hsRects[1].btn == combatBtn, "Skips ElvUI_HiddenParent AND permanently disabled 3P bar, binding ONLY [combat] statehidden bar!")

	expect(select(2, GetActionInfo(1)) == 11366, "(slot 1 holds Pyroblast)")
	local dockLit = {}
	for _, r in ipairs(ns.Glow.getMatchingButtonRects(ns.RULE_BY_ID["mage_wake_of_fire"], {})) do dockLit[r.btn] = true end
	expect(dockLit[dockBtns[1]] and dockLit[dockBtns[2]], "A dock's button lights up for its own spell, not for the one in slot 1")

	-- Verify OnButtonUpdate ignores unchanged cooldown/range ticks (0 rescans!), and rescans ONLY when spell actually changes!
	runTimers() -- (the scan that was put off until the last fight ended)
	local scanCalls = 0
	local origScan = ns.Glow.scanButtons
	ns.Glow.scanButtons = function(...) scanCalls = scanCalls + 1; return origScan(...) end
	labCallbacks["OnButtonUpdate"]("OnButtonUpdate", elvBtn)
	runTimers()
	expect(scanCalls == 0, "OnButtonUpdate ignores noisy cooldown/range ticks when bound spell did not change (0 rescans!)")

	-- Now change elvBtn spell during combat -> 0 work in combat, flushes cleanly once out of combat!
	inCombat = true
	elvSpellId = 120 -- swapped to Cone of Cold
	labCallbacks["OnButtonUpdate"]("OnButtonUpdate", elvBtn)
	expectNoCombatViolations("ZERO combat violations when LibActionButton fires OnButtonUpdate during combat!")
	inCombat = false
	fire("PLAYER_REGEN_ENABLED")
	runTimers()
	expect(scanCalls == 1, "Deferred in-combat LAB spell change flushes cleanly once out of combat")

	-- Verify burst of 50 ACTIONBAR_SLOT_CHANGED events coalesces into ONE single scan (zero login/spec-swap stutter!)
	scanCalls = 0
	for _ = 1, 50 do fire("ACTIONBAR_SLOT_CHANGED") end
	runTimers()
	expect(scanCalls == 1, "50 rapid ACTIONBAR_SLOT_CHANGED events coalesce into 1 single debounced scan")
	ns.Glow.scanButtons = origScan

	-- Cleanup Scenario 7 stubs
	btn1._parent = origBtn1Parent
	GetActionInfo = origGetActionInfo
	GetMacroBody = nil
	_G["DominosActionButton13"] = nil
	_G.LibStub = nil
	_G.EnumerateFrames = nil
end

-- Scenario 8: garbage control. Aura lists are read again only when they can have changed, prepared rules follow overrides.
do
	local reads = { player = 0, target = 0 }
	local origGet, origSecrets = C_UnitAuras.GetAuraDataByIndex, C_Secrets
	C_UnitAuras.GetAuraDataByIndex = function(unit, idx, filter)
		if idx == 1 then reads[unit] = reads[unit] + 1 end
		return origGet(unit, idx, filter)
	end
	local aurasLocked = false
	C_Secrets = { ShouldAurasBeSecret = function() return aurasLocked end }
	local function resetReads() reads.player, reads.target = 0, 0 end
	local function activation(id)
		for _, a in ipairs(ns.Core.activeActivations()) do if a.id == id then return a end end
	end

	local rule
	for _, r in ipairs(ns.RULES) do
		if r.class == ns.Core.playerClass() and r.trigger == "buff" and r.defaultEnabled ~= false and (r.minStacks or 0) == 0 then rule = r; break end
	end
	expect(rule ~= nil, "Scenario 8 found a class buff rule to test with")
	ns.Core.clearRuleOverride(rule.id)

	targetExists, targetHostile, targetDead = true, true, false
	fakeBuffs, fakeDebuffs, fakeTargetDebuffs = {}, {}, {}
	inCombat = true
	fire("PLAYER_REGEN_DISABLED")
	fire("UNIT_AURA", "player")
	fire("PLAYER_TARGET_CHANGED")
	runTimers()

	resetReads()
	for _ = 1, 10 do fire("UNIT_POWER_UPDATE", "player"); fire("SPELL_UPDATE_USABLE"); runTimers() end
	expect(reads.player == 0 and reads.target == 0, "Power and usability updates evaluate without reading auras again")

	fakeBuffs = { { name = "x", spellId = rule.spellIds[1], icon = 1, applications = 0, duration = 10, expirationTime = clock + 10 } }
	fire("UNIT_AURA", "player")
	expect(reads.player == 2 and reads.target == 0, "Player UNIT_AURA reads only the player's buffs and debuffs")
	local first = activation(rule.id)
	expect(first ~= nil, "New buff shows on the same UNIT_AURA event")
	ns.Core.evaluate()
	expect(activation(rule.id) ~= first and activation(rule.id).rule == first.rule, "Prepared rule is reused between evaluations")

	advance(0.5)
	ns.Core.evaluate()
	expect(math.abs(activation(rule.id).remaining - 9.5) < 0.01, "Countdown keeps running on the kept aura list")

	ns.Core.setRuleOverride(rule.id, "enabled", false)
	expect(activation(rule.id) == nil, "Disabling a rule applies at once despite the prepared copy")
	ns.Core.setRuleOverride(rule.id, "enabled", true)
	ns.Core.setRuleOverrides(rule.id, { art = "holy", priority = 7 }, true)
	ns.Core.evaluate()
	expect(activation(rule.id).art == "holy" and activation(rule.id).priority == 7, "In-place override changes rebuild the prepared rule")
	ns.Core.clearRuleOverride(rule.id)
	expect(activation(rule.id).art == (rule.art or "arcane"), "Resetting a rule returns to its defaults at once")

	fakeBuffs = {}
	fire("UNIT_AURA", "player")
	expect(activation(rule.id) == nil, "Removed buff disappears on the same UNIT_AURA event")

	resetReads()
	fire("UNIT_AURA", "target"); runTimers()
	expect(reads.target == 1 and reads.player == 0, "Target UNIT_AURA reads only the target")
	resetReads()
	fire("PLAYER_TARGET_CHANGED")
	expect(reads.target == 1, "Target change reads the new target's debuffs")
	targetDead = true; ns.Core.evaluate()
	resetReads()
	targetDead = false; ns.Core.evaluate()
	expect(reads.target == 1, "A target that becomes valid again is read again")

	resetReads()
	fire("UNIT_AURA", SECRET_TOKEN)
	ns.Core.evaluate()
	expect(reads.player == 2 and reads.target == 1, "UNIT_AURA with a secret unit refreshes both on the next evaluation")
	resetReads()
	aurasLocked = true; ns.Core.evaluate()
	aurasLocked = false; ns.Core.evaluate()
	expect(reads.player == 4 and reads.target == 2, "Auras turning secret or readable are read again")
	resetReads()
	advance(1.1); ns.Core.evaluate()
	expect(reads.player == 2 and reads.target == 1, "Safety net reads auras again after one second")
	resetReads()
	inCombat = false
	fire("PLAYER_REGEN_ENABLED")
	expect(reads.player == 2, "Leaving combat reads auras again")
	runTimers()

	targetExists, targetHostile = false, false
	C_UnitAuras.GetAuraDataByIndex, C_Secrets = origGet, origSecrets
end

-- Scenario 9: The game's Edit Mode: the pictures are one group that is moved and sized there as a whole
do
	local db, lem = ns.Core.db(), ns.LibEditMode
	local group, root = SpellForeverOverlayGroup, SpellForeverOverlayRoot
	local sel = lem.frameSelections[group]
	local size, onlyCombat = lem.frameSettings[group][1], lem.frameSettings[group][2]
	local pictures = {} -- [slotKey] = frame
	for _, f in ipairs(frames) do
		if rawget(f, "slotKey") and f._parent == root then pictures[f.slotKey] = f end
	end
	local function near(a, b, by) return math.abs(a - b) <= (by or 0.001) end
	-- The game's side of a frame's place, for the library and the magnets
	local strip = SpellForeverProcStrip
	local oldCenter = { [group] = rawget(group, "GetCenter"), [strip] = rawget(strip, "GetCenter"), [UIParent] = rawget(UIParent, "GetCenter") }
	local function measure(f)
		f.GetRect = function(self)
			local p = place(self)
			return p[1] - p[3] / 2 + UIParent._w / 2, p[2] - p[4] / 2 + UIParent._h / 2, p[3], p[4]
		end
		f.GetLeft = function(self) return (self:GetRect()) end
		f.GetBottom = function(self) return (select(2, self:GetRect())) end
		f.GetRight = function(self) local l, _, w = self:GetRect() return l + w end
		f.GetTop = function(self) local _, b, _, h = self:GetRect() return b + h end
		f.GetCenter = function(self) local l, b, w, h = self:GetRect() return l + w / 2, b + h / 2 end
	end
	for _, f in ipairs({ group, strip, UIParent }) do measure(f) end
	local function drag(x, y) -- the box is taken by the mouse and let go at x, y from the middle of the screen
		sel._OnDragStart(sel)
		group._pt = { "CENTER", UIParent, "CENTER", x, y }
		sel._OnDragStop(sel)
	end
	local function snapshot() -- every picture and every countdown, from the middle of the group
		local c, out = place(group), {}
		for key, f in pairs(pictures) do
			for name, part in pairs({ [key] = f, [key .. " countdown"] = f.badge }) do
				local p = place(part)
				out[name] = { p[1] - c[1], p[2] - c[2], p[3], p[4] }
			end
		end
		return out, c
	end
	local function ratio(a, b, k, by) -- b is a, k times as big: places and sizes
		local n = 0
		for name, p in pairs(a) do
			n = n + 1
			for i = 1, 4 do if not near(b[name][i], p[i] * k, by) then return false, name end end
		end
		return n == 36 -- (18 pictures, 8 of them the small ones)
	end
	local function shown()
		local out = {}
		for _, key in ipairs({ "LEFT_1", "LEFT_2", "LEFT_3", "RIGHT_1", "RIGHT_2", "RIGHT_3", "TOP_1", "TOP_2", "BOTTOM_1", "BOTTOM_2" }) do
			if pictures[key]:IsShown() then out[#out + 1] = key end
		end
		return table.concat(out, " ")
	end

	fakeBuffs = {}
	ns.Core.resetPositions()
	fire("UNIT_AURA", "player")
	expect(sel and sel.parent == group and sel.system:GetSystemName() == "Spell Forever" and not sel:IsShown(),
		"Edit Mode has one box for the whole group; nothing of it shows outside Edit Mode")
	expect(not group:IsShown(), "outside Edit Mode the box is hidden: no other addon's frame snaps to it")
	expect(sel:GetFrameStrata() == "LOW", "the box lies under the other boxes, so they can still be clicked")
	local first = snapshot()
	local L1, R3, T2, B1 = first.LEFT_1, first.RIGHT_3, first.TOP_2, first["BOTTOM_1 countdown"]
	local aside = 155 -- (a mage's two bars of a side have room before the side pictures; without bars it is 92.16)
	expect(near(L1[1], -aside - 59) and L1[3] == 118 and L1[4] == 236 and near(R3[1], aside + 152 + 71) and R3[3] == 142
		and near(T2[2], 96 + 74 + 66) and T2[3] == 264 and near(B1[2], -96 - 120 + 18 - 14) and db.overlayScaleBase == 1,
		"at size 100% the pictures and countdowns are where they were before the group")
	expect(shown() == "" and root._OnUpdate == nil, "no procs: nothing on the screen")

	-- the game tells its layouts at login
	local function use(active, names)
		editLayouts = { active = active, layouts = names or editLayouts.layouts }
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
	end
	db.overlayOffsetX, db.overlayOffsetY = 25, -15
	ns.Core.changed()
	use(1, { "Raid" })
	expect(db.overlayOffsetX == 25 and db.overlayPlaces.Modern.x == 25 and db.overlayPlaces.Modern.y == -15,
		"the first layout takes the place there is: nothing moves by itself")
	ns.Core.resetPositions()

	-- open: examples on all four sides, with their countdowns
	EditModeManagerFrame:Show()
	expect(shown() == "LEFT_1 RIGHT_1 TOP_1 BOTTOM_1", "Edit Mode without procs: a picture on every side")
	expect(pictures.LEFT_1.badge.timer:GetText() == "12s" and pictures.TOP_1.badge:IsShown() and pictures.BOTTOM_1.badge:IsShown(),
		"and their countdowns")
	expect(group:IsShown() and sel:IsShown() and ns.Glow.getActiveCount() == 0 and #ns.Core.activeActivations() == 0, "the box shows; the examples light no button and count as no proc")
	local box = place(group)
	local inside = true
	for _, key in ipairs({ "LEFT_1", "RIGHT_1", "TOP_1", "BOTTOM_1" }) do
		local p = place(pictures[key])
		if math.abs(p[1]) + p[3] / 2 > box[3] / 2 + 0.01 or math.abs(p[2]) + p[4] / 2 > box[4] / 2 + 0.01 then inside = false end
	end
	expect(inside, "the box holds the four pictures")

	-- moved
	drag(137.04, -60)
	local moved, at = snapshot()
	expect(db.overlayOffsetX == 137 and db.overlayOffsetY == -60 and near(at[1], 137) and near(at[2], -60),
		"dragged: the place goes into the settings")
	expect(ratio(first, moved, 1, 0.001), "every picture, ring and countdown moved by the same amount")
	drag(4, -5)
	expect(db.overlayOffsetX == 0 and db.overlayOffsetY == 0, "dropped near the middle of the screen: it snaps to it")
	drag(137, -60)
	lem.internal:MoveParent(sel, 0.1)
	expect(near(db.overlayOffsetX, 137.1), "the arrow keys' smallest step is kept")
	lem.internal:MoveParent(sel, -0.1)
	local coords = lem.internal.dialog.Coords
	coords:Update(sel, "CENTER", 137.10000000000002, -3.0517578125e-05)
	expect(coords.XEditBox:GetText() == 137.1 and coords.XEditBox.value == 137.1 and coords.YEditBox:GetText() == 0 and coords.YEditBox.value == 0,
		"the X and Y boxes show tenths, not -3.0517578125e-05")

	-- sized
	expect(size.kind == lem.SettingType.Slider and size.get() == 100 and size.minValue == 50 and size.maxValue == 180, "Size in the box: 50% to 180%")
	local font = pictures.LEFT_1.badge.timer._fontObj
	for _, v in ipairs({ 150, 50, 180, 85 }) do
		size.set("Modern", v)
		local now, c = snapshot()
		local ok, what = ratio(first, now, v / 100, 1.6)
		expect(ok, "size " .. v .. "%: pictures, gaps and countdowns all " .. v / 100 .. " times as big" .. (what and " (not " .. what .. ")" or ""))
		expect(near(c[1], 137) and near(c[2], -60) and near(c[3], box[3] * v / 100, 2) and near(c[4], box[4] * v / 100, 2)
			and font._fontSize == math.floor(22 * v / 100 + 0.5), "its middle stays, the box and the countdown's letters follow")
		expect(db.overlayScale == v / 100 and size.get() == v, "the Display tab's Scale is the same value")
	end
	db.overlayScale, db.overlayOffsetX = 1.2, 40
	ns.Core.changed()
	runTimers()
	local again, c2 = snapshot()
	expect(ratio(first, again, 1.2, 1.6) and near(c2[1], 40) and size.get() == 120, "changed in the Display tab: the group and the box follow")

	-- a fight
	fakeBuffs = { { spellId = 48108, name = "Hot Streak", icon = "tex_hs", applications = 0, duration = 10, expirationTime = clock + 8 } }
	sel._OnDragStart(sel)
	group._pt = { "CENTER", UIParent, "CENTER", 200, 100 }
	expect(sel._events.PLAYER_REGEN_DISABLED == true, "a drag listens for a fight")
	fire("PLAYER_REGEN_DISABLED") -- (the lockdown comes after this event)
	inCombat = true
	expect(db.overlayOffsetX == 200 and db.overlayOffsetY == 100, "a fight starts in the middle of a drag: the group stays where it was let go")
	fire("UNIT_AURA", "player")
	expect(shown() == "LEFT_1 RIGHT_1" and pictures.TOP_1.badge:IsShown() and ns.Overlay.isStripShown(), "in the fight the real procs show, not the examples")
	drag(-300, 0)
	group._pt = { "CENTER", UIParent, "CENTER", 200, 100 }
	size.set("Modern", 60)
	onlyCombat.disabled("Modern")
	expect(db.overlayOffsetX == 200 and db.overlayScale == 1.2 and size.disabled() == true, "in the fight it cannot be moved or sized")
	lem.internal:MoveParentToPoint(sel, "CENTER", -400, 10)
	expect(near(place(group)[1], 200) and near(place(group)[2], 100) and db.overlayOffsetX == 200, "nor by a number typed in its X box")
	expectNoCombatViolations("Edit Mode open in a fight: no protected call")
	fakeBuffs = {}
	inCombat = false
	fire("PLAYER_REGEN_ENABLED")
	expect(shown() == "LEFT_1 RIGHT_1 TOP_1 BOTTOM_1", "after the fight the examples are back")

	-- a preview from the settings window, which the box opens
	local given
	local render = ns.Overlay.render
	ns.Overlay.render = function(a, b, c, d, examples) given = examples return render(a, b, c, d, examples) end
	ns.Core.setTestMode(true)
	expect(given == nil and shown() ~= "", "a preview shows instead of the examples")
	ns.Core.stopPreview()
	expect(given ~= nil and shown() == "LEFT_1 RIGHT_1 TOP_1 BOTTOM_1", "after it: the examples again")
	local side, best = given[1].art, nil
	for _, rule in ipairs(ns.RULES) do
		if rule.class == "MAGE" and rule.art == side and not best then best = rule.id end
	end
	local chosen = side == "frost" and "fire" or "frost"
	local kept = db.rules
	db.rules = setmetatable({}, { __index = function(_, id) return { art = chosen } end })
	ns.Core.changed()
	expect(best and given[1].art == chosen, "another picture chosen while Edit Mode is open: the examples show it")
	db.rules = kept
	ns.Core.changed()
	ns.Overlay.render = render

	-- both halves of the group wait for the end of a fight
	local realActive = ns.AuraEngine.isActive
	ns.AuraEngine.isActive = function() return true end
	inCombat = true
	fire("PLAYER_REGEN_DISABLED")
	db.overlayOffsetX, db.overlayScale = -80, 0.8
	ns.Core.changed()
	expect(near(place(group)[1], 200) and near(place(pictures.LEFT_1)[3], 142), "changed in a fight with the game's aura frames in use: neither half moves yet")
	inCombat = false
	fire("PLAYER_REGEN_ENABLED")
	expect(near(place(group)[1], -80) and near(place(pictures.LEFT_1)[3], 94), "after it, the whole group does")
	ns.AuraEngine.isActive = realActive

	-- closed, also in the middle of a drag (Esc)
	local dropped = false
	group.StopMovingOrSizing = function() dropped = true end
	sel._OnDragStart(sel)
	group._pt = { "CENTER", UIParent, "CENTER", 500, 300 }
	EditModeManagerFrame:Hide()
	group.StopMovingOrSizing = nil
	expect(dropped and near(place(group)[1], -80) and db.overlayOffsetX == -80, "Edit Mode closed in a drag: back to where it was")
	expect(shown() == "" and not sel:IsShown() and not group:IsShown() and root._OnUpdate == nil, "closed: no examples, no box, nothing running")
	fakeBuffs = { { spellId = 48108, name = "Hot Streak", icon = "tex_hs", applications = 0, duration = 10, expirationTime = clock + 8 } }
	fire("UNIT_AURA", "player")
	expect(shown() == "LEFT_1 RIGHT_1" and near(place(pictures.LEFT_1)[1], -80 - 155 * 0.8 - 47), "a proc shows at the new place and size")
	fakeBuffs = {}
	fire("UNIT_AURA", "player")

	-- no pictures wanted: no box
	db.overlayEnabled = false
	ns.Core.changed()
	EditModeManagerFrame:Show()
	expect(not group:IsShown() and shown() == "", "Show Overlays off: no box and no examples")
	db.overlayEnabled = true
	ns.Core.changed()
	expect(group:IsShown() and shown() == "LEFT_1 RIGHT_1 TOP_1 BOTTOM_1", "on again: both")

	-- a place in every Edit Mode layout
	use(2)
	expect(db.overlayOffsetX == -80 and lem:GetActiveLayoutName() == "Raid", "a layout without a place: it stays")
	drag(300, 120)
	use(1)
	expect(db.overlayOffsetX == -80 and near(place(group)[1], -80), "back in the other layout: its own place")
	use(2)
	expect(db.overlayOffsetX == 300 and db.overlayOffsetY == 120 and near(place(group)[1], 300), "and here again this one's")
	-- an account layout is made: the game puts it before the character's own "Raid", at the same number
	editLayouts = { active = 2, layouts = { "New", "Raid" } }
	lem._layoutCopySource = { layoutName = "Modern" }
	EventRegistry:TriggerEvent("EditMode.SavedLayouts")
	use(2)
	expect(db.overlayPlaces.Raid.x == 300 and db.overlayOffsetX == 300, "a new layout before it in the list: the old one keeps its place")
	drag(150, 60)
	expect(db.overlayPlaces.New.x == 150 and db.overlayPlaces.Raid.x == 300, "and a move in the new one is the new one's")
	use(3)
	expect(db.overlayOffsetX == 300, "back in the old one: its own place")
	editLayouts = { active = 3, layouts = { "Raid" } }
	EventRegistry:TriggerEvent("EditMode.SavedLayouts")
	use(2)
	expect(db.overlayPlaces.New == nil and db.overlayOffsetX == 300, "the new one deleted: the old one stays")
	editLayouts = { active = 2, layouts = { "Dungeon" } }
	EventRegistry:TriggerEvent("EditMode.SavedLayouts")
	expect(db.overlayPlaces.Raid == nil and db.overlayPlaces.Dungeon.x == 300 and db.overlayOffsetX == 300, "a renamed layout keeps its place")
	editLayouts = { active = 1, layouts = {} }
	EventRegistry:TriggerEvent("EditMode.SavedLayouts")
	use(1)
	expect(db.overlayPlaces.Dungeon == nil and db.overlayOffsetX == -80, "a deleted one's place goes")

	-- The active proc strip: a box of its own
	do
		local box = lem.frameSelections[strip]
		local align, stripSize = lem.frameSettings[strip][1], lem.frameSettings[strip][2]
		local tiles = {}
		for _, f in ipairs(frames) do
			if f._parent == strip and rawget(f, "barFill") then tiles[#tiles + 1] = f end
		end
		local function icons() -- from the left edge of the first to the right edge of the last, and how many
			local l, r, n = nil, nil, 0
			for _, f in ipairs(tiles) do
				if f:IsShown() then
					local q = place(f)
					l, r, n = math.min(l or 1e9, q[1] - q[3] / 2), math.max(r or -1e9, q[1] + q[3] / 2), n + 1
				end
			end
			return l, r, n
		end
		local function dragStrip(x, y)
			box._OnDragStart(box)
			strip._pt = { "CENTER", UIParent, "CENTER", x, y }
			box._OnDragStop(box)
		end
		expect(box and box.parent == strip and box:IsShown() and strip:IsShown() and box.system:GetSystemName() ~= "Spell Forever", "Edit Mode: the proc strip has a box of its own")
		local l, r, n = icons()
		local at = place(strip)
		expect(n == 3 and near((l + r) / 2, at[1], 1) and l >= at[1] - at[3] / 2 and r <= at[1] + at[3] / 2, "with example icons in the middle of it")
		local groupAt = place(group)
		dragStrip(-210.04, 230)
		expect(db.stripPos.point == "CENTER" and near(db.stripPos.x, -210) and db.stripPos.y == 230 and near(place(strip)[1], -210), "dragged: the place goes into the strip's own setting")
		expect(near(place(group)[1], groupAt[1]) and near(place(group)[2], groupAt[2]), "and the pictures stay where they are")

		align.set("Modern", "RIGHT")
		at = place(strip)
		l, r, n = icons()
		expect(near(at[1], -210, 0.11) and near(r, at[1] + at[3] / 2, 8) and db.stripPos.point == "RIGHT", "aligned right: the box stays, the icons go to its right side")
		local edge = at[1] + at[3] / 2
		stripSize.set("Modern", "large")
		at = place(strip)
		expect(db.stripSize == "large" and at[3] == 6 * 52 + 6 and near(at[1] + at[3] / 2, edge, 0.11), "a bigger strip: its right side stays")
		align.set("Modern", "LEFT")
		l = icons()
		at = place(strip)
		expect(near(at[1] + at[3] / 2, edge, 0.11) and near(l, at[1] - at[3] / 2, 8), "aligned left: the same for the left side")

		-- a place in every layout, with the pictures' place
		db.stripPos = { point = "CENTER", relPoint = "CENTER", x = 77, y = -88 }
		ns.Core.changed()
		use(2, { "Raid" })
		dragStrip(400, 300)
		use(1)
		expect(db.stripPos.x == 77 and near(place(strip)[1], 77), "another layout: the strip's own place there")
		use(2)
		expect(near(place(strip)[1], 400) and near(place(strip)[2], 300), "and back")
		use(1, {})
		expect(db.stripPos ~= db.overlayPlaces.Modern.strip, "what a layout remembers is a copy")

		-- a fight
		inCombat = true
		fire("PLAYER_REGEN_DISABLED")
		l, r, n = icons()
		expect(strip:IsShown() and n == 0, "a fight with Edit Mode open: no example icons, only real procs")
		dragStrip(-500, 0)
		strip._pt = { "CENTER", UIParent, "CENTER", 77, -88 }
		stripSize.set("Modern", "small")
		align.set("Modern", "RIGHT")
		lem.internal:MoveParentToPoint(box, "CENTER", -400, 10)
		expect(db.stripPos.x == 77 and db.stripSize == "large" and db.stripAlign == "LEFT" and near(place(strip)[1], 77), "in the fight the strip cannot be changed")
		inCombat = false
		fire("PLAYER_REGEN_ENABLED")
		expect(select(3, icons()) == 3, "after it the examples are back")

		db.procIcons = "off"
		ns.Core.changed()
		expect(not strip:IsShown(), "Proc Icons off: no strip and no box")
		db.procIcons, db.overlayEnabled = "own", false
		ns.Core.changed()
		expect(strip:IsShown() and select(3, icons()) == 3 and shown() == "", "Show Overlays off: the strip is still there to move")
		db.overlayEnabled = true

		lem.internal:MoveParentToPoint(box, "CENTER", 0, -135)
		for _, setting in ipairs(lem.frameSettings[strip]) do setting.set("Modern", setting.default, true) end
		expect(db.stripPos.point == "CENTER" and db.stripPos.x == 0 and db.stripPos.y == -135 and db.stripSize == "medium" and db.stripAlign == "CENTER",
			"Reset Position and Reset To Default: under the character, medium, centered")
	end

	-- A frame with a buff's icon in it: a box of its own for each
	do
		ns.Core.resetPositions()
		local one = ns.Core.addCustomRule({ name = "Warchief's Blessing", auraInput = "99101", art = "icon_horde", position = "TOP" })
		local two = ns.Core.addCustomRule({ name = "Sim Elixir", auraInput = "99102", art = "icon_keg", position = "TOP" })
		ns.Core.addCustomRule({ name = "Sim Wings", auraInput = "99103", art = "fire", position = "BOTH" })
		local box, pic = {}, {}
		for frame in pairs(lem.frameSelections) do
			if rawget(frame, "home") then measure(frame); box[frame.id] = frame end
		end
		for _, f in ipairs(frames) do if rawget(f, "own") then pic[f.own] = f end end
		local a, b = box[one.id], box[two.id]
		local ka, kb = a and lem.frameSelections[a], b and lem.frameSelections[b]
		expect(a and b and a:IsShown() and ka:IsShown() and ka.system:GetSystemName() == "Spell Forever: Warchief's Blessing",
			"Edit Mode: a buff with its icon in a frame gets a box of its own, with its name")
		local count = 0
		for id, f in pairs(box) do if f:IsShown() and id:sub(1, 4) ~= "bar_" and not f.side then count = count + 1 end end
		expect(count == 3 and box.all_crusader and box.all_crusader:IsShown(), "a buff with wings has none: it shows where the pictures of its sides are (the third one is Crusader's)")
		do -- Crusader's two frames: the box is around the first one, the other one is opposite it
			local c, p, q = place(box.all_crusader), place(pic.all_crusader), place(pic["all_crusader#2"])
			local mid = place(group)[1]
			expect(pic["all_crusader#2"]:IsShown() and near(c[1], p[1], 0.11) and near(c[2], p[2], 0.11) and near(p[1] - mid, mid - q[1], 1) and p[1] < mid and near(p[2], q[2], 0.11),
				"both of Crusader's frames are shown, one on each side")
			local frameSet
			for _, setting in ipairs(lem.frameSettings[box.all_crusader]) do if setting.name == "Frame" or setting.name == "Cerceve" or setting.name == "Çerçeve" then frameSet = setting end end
			local d = ns.Core.db()
			expect(frameSet and #frameSet.values >= 10 and frameSet.get() == "icon_light" and frameSet.default == "icon_light", "its box in Edit Mode has the frame to choose")
			local was = pic.all_crusader.tex._tex
			frameSet.set("Modern", "icon_blades")
			expect(frameSet.get() == "icon_blades" and d.rules.all_crusader.art == "icon_blades" and pic.all_crusader.tex._tex ~= was
				and pic["all_crusader#2"].tex._tex == pic.all_crusader.tex._tex, "another frame: both examples have it at once")
			frameSet.set("Modern", frameSet.default, true)
			expect(d.rules.all_crusader.art == nil and pic.all_crusader.tex._tex == was, "reset: the first one again")
		end
		expect(pic[one.id]:IsShown() and pic[two.id]:IsShown() and shown() == "LEFT_1 RIGHT_1 TOP_1 BOTTOM_1", "its picture shows in it, beside the group's examples")
		local function same(frame, picture)
			local p, q = place(frame), place(picture)
			return near(p[1], q[1], 0.11) and near(p[2], q[2], 0.11) and near(p[3], q[3], 1) and near(p[4], q[4], 1)
		end
		expect(same(a, pic[one.id]) and same(b, pic[two.id]) and place(b)[2] > place(a)[2] + 60, "the box is around the picture; two of them do not cover each other")
		expect(not ForeverSnapFrames[a] and not a.placed, "one that goes with the group is no magnet for it")

		local function dragOwn(frame, x, y)
			local k = lem.frameSelections[frame]
			k._OnDragStart(k)
			frame._pt = { "CENTER", UIParent, "CENTER", x, y }
			k._OnDragStop(k)
		end
		local gap = place(a)[2] - place(group)[2]
		sel._OnDragStart(sel)
		expect(not a:IsShown(), "the group is dragged: the boxes that go with it wait")
		group._pt = { "CENTER", UIParent, "CENTER", -120, 40 }
		expect(near(place(pic[one.id])[1], -120), "their pictures go with the mouse")
		sel._OnDragStop(sel)
		expect(a:IsShown() and near(place(a)[1], -120, 0.11) and near(place(a)[2] - 40, gap, 0.11) and same(a, pic[one.id]), "let go: never moved, it goes with the group")

		dragOwn(a, 333.04, -222)
		expect(db.ownPlaces[one.id].x == 333 and db.ownPlaces[one.id].y == -222 and same(a, pic[one.id]) and near(place(a)[1], 333), "dragged: it stands there")
		expect(near(place(group)[1], -120) and near(place(b)[1], -120, 0.11) and db.ownPlaces[two.id] == nil, "the group and the other frame stay")
		expect(ForeverSnapFrames[a] == true, "now other boxes snap to it")
		drag(60, 60)
		expect(near(place(a)[1], 333) and near(place(b)[1], 60, 0.11), "the group moves: this one stays, the other goes along")

		local ownSize = lem.frameSettings[a][1]
		ownSize.set("Modern", 150)
		expect(db.ownSizes[one.id] == 1.5 and ownSize.get() == 150 and place(pic[one.id])[3] == 354 and near(pic[one.id].badge._scale, 1.5) and same(a, pic[one.id])
			and near(place(a)[1], 333) and place(pic[two.id])[3] == 236, "its own size: the middle stays, the others keep theirs")
		size.set("Modern", 50)
		expect(place(pic[one.id])[3] == 354 and place(pic[two.id])[3] == 118 and near(pic[one.id].badge._scale, 3), "the group's size changes those without one")
		size.set("Modern", 100)

		-- the countdown is in the icon, under it the game's shadow; the player chooses how such a frame goes
		local f, ends = pic[one.id], lem.frameSettings[a][3]
		expect(f.badge.timer._pt[1] == "CENTER" and f.badge.timer._pt[2] == f and (f.badge.timer:GetText() or ""):match("^%d+$") and not f.badge.timerBg:IsShown(),
			"the seconds are in the icon, alone")
		expect(f.swipe and f.swipe:IsShown(), "with the game's cooldown shadow")
		expect(#ends.values == #ns.END_EFFECTS and ends.get() == "star", "the effects are in its settings")
		for _, e in ipairs(ns.END_EFFECTS) do
			ends.set("Modern", e.id)
			f._parent._OnUpdate(f._parent, 0.01)
			clock = clock + e.time * 0.5
			f._parent._OnUpdate(f._parent, 0.01)
			local half = f:GetAlpha()
			ns.Core.changed()
			local still = f.leaving
			clock = clock + e.time * 0.6
			f._parent._OnUpdate(f._parent, 0.01)
			expect(db.endEffect == e.id and half > 0 and half < 1 and still and f:IsShown() and f:GetAlpha() == 1 and f.badge:IsShown() and not f.leaving
				and near(f.buffIcon._w, f._w * 49 / 256), "chosen: the example shows " .. e.id .. " and is back")
		end
		ends.set("Modern", "star")

		-- a place in every layout
		use(2, { "Raid" })
		dragOwn(a, -50, 300)
		dragOwn(b, 500, 0)
		use(1)
		expect(db.ownPlaces[one.id].x == 333 and db.ownPlaces[two.id] == nil and near(place(a)[1], 333), "another layout: its own places")
		use(2)
		expect(near(place(a)[1], -50) and near(place(b)[1], 500), "and back")
		use(1, {})

		-- a fight, a hidden rule, closed
		inCombat = true
		fire("PLAYER_REGEN_DISABLED")
		lem.internal:MoveParentToPoint(ka, "CENTER", -400, 10)
		ownSize.set("Modern", 60)
		expect(near(place(a)[1], 333) and db.ownSizes[one.id] == 1.5, "in a fight it cannot be changed")
		expectNoCombatViolations("own boxes in a fight: no protected call")
		inCombat = false
		fire("PLAYER_REGEN_ENABLED")
		ns.Core.setRuleOverride(two.id, "position", "NONE")
		expect(not b:IsShown() and not pic[two.id]:IsShown() and a:IsShown(), "switched to glow only: no box")
		ns.Core.setRuleOverride(two.id, "position", "BOTTOM")
		expect(b:IsShown() and place(b)[2] < place(group)[2] - 200 and same(b, pic[two.id]), "at the bottom: its box is there")

		lem.internal:MoveParentToPoint(ka, "CENTER", a.home.x, a.home.y)
		expect(db.ownPlaces[one.id] == nil and not a.placed, "Reset Position: with the group again")
		for _, setting in ipairs(lem.frameSettings[a]) do setting.set("Modern", setting.default, true) end
		expect(db.ownSizes[one.id] == nil and place(pic[one.id])[3] == 236, "Reset To Default: the group's size")

		dragOwn(a, 10, 10)
		EditModeManagerFrame:Hide()
		expect(not a:IsShown() and not b:IsShown() and not pic[one.id]:IsShown() and root._OnUpdate == nil, "closed: no boxes, no pictures")
		fakeBuffs = { { spellId = 99101, name = "Warchief's Blessing", icon = "wb", applications = 0, duration = 3600, expirationTime = clock + 500 } }
		fire("UNIT_AURA", "player")
		expect(pic[one.id]:IsShown() and near(place(pic[one.id])[1], 10) and shown() == "", "the buff is there: its frame shows where it was put")
		fakeBuffs = {}
		fire("UNIT_AURA", "player")
		for i = #db.customRules, 1, -1 do
			if db.customRules[i].id == one.id or db.customRules[i].id == two.id or db.customRules[i].name == "Sim Wings" then ns.Core.removeCustomRule(db.customRules[i].id) end
		end
		EditModeManagerFrame:Show()
		expect(not a:IsShown() and not b:IsShown(), "removed buffs have no box")
	end

	-- back to the first place and size
	lem.internal:MoveParentToPoint(sel, "CENTER", 0, 0)
	expect(db.overlayOffsetX == 0 and db.overlayOffsetY == 0, "Edit Mode's Reset Position: the middle of the screen")
	for _, setting in ipairs(lem.frameSettings[group]) do setting.set("Modern", setting.default, true) end
	expect(db.overlayScale == 1 and db.overlayScaleBase == 1 and db.combatOnly == false, "Edit Mode's Reset To Default: 100%")
	expect(ratio(first, (snapshot()), 1, 0.001), "the group is as it was at first")
	db.overlayOffsetX, db.overlayScale, db.overlaySpread, db.overlayScaleBase = 90, 1.4, 200, 1.4
	ns.Core.resetPositions()
	expect(ratio(first, (snapshot()), 1, 0.001) and place(group)[1] == 0, "/sf reset does the same")
	EditModeManagerFrame:Hide()
	expect(not strip:IsShown(), "closed: the strip is gone until there is a proc")
	runTimers()

	-- Another login: the addon's files again, with what is saved. `edit` false: a client without Edit Mode.
	local function login(saved, edit)
		local keepDb, keepManager, keepGroup, keepRoot = SpellForeverDB, EditModeManagerFrame, SpellForeverOverlayGroup, SpellForeverOverlayRoot
		local before, other = #frames, {}
		SpellForeverDB = saved
		if not edit then EditModeManagerFrame = nil end
		Enum = { EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 } }
		for _, f in ipairs(files) do
			if edit or not f:find("LibEditMode/", 1, true) or f:find("namespaced") then
				assert(loadfile(dir .. "/" .. f))(ADDON, other)
			end
		end
		local count = #frames
		for i = before + 1, count do
			local f = frames[i]
			if f._events and f._events.PLAYER_LOGIN and f._OnEvent then f._OnEvent(f, "PLAYER_LOGIN") end
		end
		runTimers()
		local g, mine = SpellForeverOverlayGroup, {}
		for i = before + 1, #frames do
			local f = frames[i]
			if rawget(f, "slotKey") then mine[f.slotKey] = f end
			if f._events then f._events = {} end
		end
		Enum = nil
		SpellForeverDB, EditModeManagerFrame = keepDb, keepManager
		SpellForeverOverlayGroup, SpellForeverOverlayRoot = keepGroup, keepRoot
		return other, g, mine
	end
	local old = { overlayScale = 1.5, overlaySpread = 200, timerSize = 30, overlayOffsetX = 50, overlayOffsetY = -20 }
	local n2, g2, p2 = login(old, true)
	local l2, t2, f2 = place(p2.LEFT_2), place(p2.TOP_1), p2.LEFT_2.badge
	expect(old.overlayScaleBase == 1.5 and l2[3] == math.floor(118 * 1.5 * 1.1 + 0.5) and near(l2[1], 50 - (155 * 1.5 + 114) - l2[3] / 2)
		and near(t2[2], -20 + 150 + 90) and near(f2._pt[4], -12) and near(f2._pt[5], 14) and p2.LEFT_2.badge.timer._fontObj._fontSize == 30,
		"a profile with its own Scale from before: nothing on the screen changes")
	expect(#chatErrors == 0 and old.overlaySpread == 200 and old.timerSize == 30, "nor do its settings")
	old.overlayScale = 0.75
	n2.Core.changed()
	expect(near(place(p2.LEFT_1)[1], 50 - 155 * 0.75 - place(p2.LEFT_1)[3] / 2) and near(g2._pt[4], 50) and p2.LEFT_2.badge.timer._fontObj._fontSize == 15,
		"made half as big from there: gaps and countdowns are half as big too")
	local _, g3, p3 = login(old, true)
	expect(old.overlayScaleBase == 1.5 and near(place(g3)[1], 50) and near(place(g3)[2], -20) and near(place(p3.LEFT_1)[3], 89),
		"after /reload the place and the size are the same")
	local n4, g4, p4 = login(old, false)
	n4.Core.changed()
	n4.Core.setTestMode(true)
	expect(n4.LibEditMode.AddFrame == nil and near(place(g4)[1], 50) and near(place(p4.LEFT_1)[3], 89) and n4.Overlay.getVisibleSlotCount() > 0,
		"a client without Edit Mode: the pictures work, at the place and size of the Display tab")
	n4.Core.stopPreview()

	-- Exorcism keeps its own picture, and a key without a countdown looks like one
	do
		local saved = { lang = "en", rules = { pal_exorcism_target = { art = "blizz_top_serendipity" } } }
		local n5, _, p5 = login(saved, true)
		expect(saved.rules.pal_exorcism_target.art == nil, "Exorcism: Divine Favor's picture from an old set goes once")
		for _, set in ipairs(n5.SPEC_SETS.PALADIN) do
			n5.Core.applySpecSet("PALADIN", set.id)
			expect(saved.rules.pal_exorcism_target.art == "blizz_top_impact", "Exorcism: the set " .. set.id .. " leaves its picture alone")
		end
		saved.rules.pal_exorcism_target.art = "blizz_top_serendipity"
		login(saved, true)
		expect(saved.rules.pal_exorcism_target.art == "blizz_top_serendipity", "Exorcism: a picture chosen later stays")
		local rule, key = n5.RULE_BY_ID.pal_exorcism_target, "4"
		local badge = p5.BOTTOM_1.badge
		local function show(remaining)
			n5.Overlay.render({ { id = rule.id, rule = rule, showOverlay = true, position = "BOTTOM", art = rule.art, color = rule.color, stacks = 0, remaining = remaining,
				_expires = remaining > 0 and GetTime() + remaining or nil } }, saved, function() return key end)
		end
		show(0)
		expect(p5.BOTTOM_1:IsShown() and badge.key:GetText() == "[4]" and badge.key._fontObj == badge.timer._fontObj and not badge.timerBg:IsShown(),
			"no countdown: the key is as big as one, in brackets where the client has no picture of a key")
		key = ""
		show(0)
		expect(not badge:IsShown() and not badge.timerBg:IsShown(), "no key, no countdown: nothing is left of them")

		-- with the game's picture of a key
		local was = C_Texture
		C_Texture = { GetAtlasInfo = atlasInfo }
		n5, _, p5 = login(saved, true)
		badge, key, rule = p5.BOTTOM_1.badge, "4", n5.RULE_BY_ID.pal_exorcism_target
		badge.key.GetStringWidth = function() return 13 end
		badge.key.ClearAllPoints = function(self) self._pt = nil end -- (as the game does: without a place it is not drawn)
		show(0)
		local big = badge.cap._w
		expect(badge.cap:IsShown() and badge.key:GetText() == "4" and badge.cap._pt[1] == "CENTER" and badge.key._pt and badge.key._pt[2] == badge.cap,
			"the key stands on a small copy of its button")
		expect(badge.capIcon:IsShown() and badge.key._fontObj == badge.timer._fontObj, "with the spell in it, as big as a countdown")
		n5.Overlay.applySettings(saved)
		expect(badge.cap:IsShown() and badge.cap._w == big, "it stays so when the places are set anew")
		show(8)
		expect(badge.cap:IsShown() and badge.cap._w < big and badge.cap._pt[1] == "LEFT" and badge.cap._pt[2] == badge.timer and badge.timer:GetText() ~= "",
			"beside a countdown it is a small one")
		badge.key.GetStringWidth = function() return 60 end
		show(0)
		expect(badge.cap._w == big and badge.key._fontObj == badge.stack._fontObj, "a long name of a key: smaller letters")
		-- too far from the target
		local act = { id = rule.id, rule = rule, showOverlay = true, position = "BOTTOM", art = rule.art, color = rule.color, stacks = 0, remaining = 0 }
		local pic, green, capGreen = p5.BOTTOM_1, nil, nil
		pic.tex.SetVertexColor = function(_, _, g) green = g end
		badge.capIcon.SetVertexColor = function(_, _, g) capGreen = g end
		n5.Overlay.render({ act }, saved, function() return "4" end)
		local top = pic
		while top and not rawget(top, "_OnUpdate") do top = rawget(top, "_parent") end
		local function draw() for _ = 1, 30 do top._OnUpdate(top, 0.02) end end
		draw()
		expect(green == 1 and capGreen == 1, "in range: the picture has its own colours")
		act.far = true
		draw()
		expect(green < 0.4 and capGreen < 0.5, "too far away: the picture and its key turn red")
		act.far = false
		draw()
		expect(green == 1 and capGreen == 1, "in range again: they are as before")
		-- the spell cools down
		badge.key.GetStringWidth = function() return 13 end
		local alpha, asked, given
		pic.tex.SetVertexColor = function(_, _, _, _, a) alpha = a end
		badge.capWait.SetCooldownFromDurationObject = function(_, left) given = left end
		local spellsWere = C_Spell
		C_Spell = { GetSpellCooldownDuration = function(id, noGlobal) asked = noGlobal and id return "left" end }
		n5.Overlay.render({ act }, saved, function() return "4" end)
		draw()
		local bright = alpha
		expect(not badge.capWait:IsShown() and bright > 0, "ready: no countdown on the little button")
		act.wait = 879
		draw()
		expect(badge.capWait:IsShown() and asked == 879 and given == "left" and badge.key:IsShown() and badge.key._pt[1] == "TOPRIGHT",
			"it cools down: the game's countdown is on the little button, its key in the corner")
		expect(alpha < bright * 0.3, "and the picture steps back")
		n5.Overlay.render({ act }, saved, function() return "4" end)
		expect(badge.capWait:IsShown() and badge.key._pt[1] == "TOPRIGHT", "drawn anew: the same")
		act.wait = nil
		draw()
		expect(not badge.capWait:IsShown() and badge.key._pt[1] == "CENTER" and alpha > bright * 0.8, "ready again: all as before")
		C_Spell = spellsWere
		key = ""
		show(0)
		expect(not badge:IsShown() and not badge.cap:IsShown() and not badge.capIcon:IsShown(), "no key: no button")
		C_Texture = was
	end

	for f, fn in pairs({ [group] = oldCenter[group] or false, [strip] = oldCenter[strip] or false, [UIParent] = oldCenter[UIParent] or false }) do
		for _, k in ipairs({ "GetRect", "GetLeft", "GetBottom", "GetRight", "GetTop" }) do rawset(f, k, nil) end
		rawset(f, "GetCenter", fn or nil)
	end
	expectNoCombatViolations("Edit Mode: ZERO combat violations")
end

-- Scenario 10: Forensic proc lifecycle (AuraEngine noTimer & lazy mid-combat slot, server glow HIDE(nil) isolation,
-- CDM Cooldown refresh & early-login retry, castTimeRatio Brain Freeze/PoM edge cases, multi-clause macro extraction)
do
	-- 10a. AuraEngine: noTimer detaches durationMask, and fresh lazy mid-combat slot keeps mask detached + reveals appBar
	local origCF = CreateFrame
	local containers10 = {}
	C_Secrets = { GetSpellAuraSecrecy = function() return 1 end }
	C_AddOns = { LoadAddOn = function(name) return name == "Blizzard_AuraContainer", nil end }
	Enum = {
		StatusBarFillStyle = { Standard = 0, Center = 1, StandardNoRangeFill = 2 },
		StatusBarTimerDirection = { RemainingTime = 1 },
		NumericRuleFormatRounding = { Up = 1 },
	}
	AuraContainerSortMethod = { ExpirationOnly = 1 }
	AuraContainerSortDirection = { Reverse = 1 }
	C_StringUtil = { CreateNumericRuleFormatter = function() return { AddBreakpoint = function() end } end }
	CreateFrame = function(ftype, name, parent, template)
		if ftype == "AuraContainer" then
			local c = frameStub(name, parent)
			c._slots = {}
			c._enabled = {}
			c.SetUnit = function(self, u) self._unit = u end
			c.SetEnabled = function(self, v) self._on = v end
			c.SetEditModePreviewEnabled = function() end
			c.UpdateAllAuras = function() end
			c.SetAuraSlotEnabled = function(self, key, en) self._enabled[key] = en end
			c.AddAuraSlot = function(self, key, filter, opts)
				local btn = frameStub(key, self)
				local appBar = frameStub()
				appBar.durationBar = frameStub()
				appBar.durationBar.GetStatusBarTexture = function() return frameStub() end
				appBar.customTexture = frameStub()
				appBar.customTexture.pulse = frameStub()
				appBar.customTexture._masks = 0
				appBar.customTexture.AddMaskTexture = function(t) t._masks = t._masks + 1 end
				appBar.customTexture.RemoveMaskTexture = function(t) t._masks = math.max(0, t._masks - 1) end
				appBar.ghostTexture = frameStub()
				appBar.buffIcon = frameStub(); appBar.buffIcon:Hide()
				appBar.durationMask = frameStub()
				appBar.durationText = frameStub()
				appBar.durationBg = frameStub()
				btn.pulsableItem = { applicationBar = appBar, spentGhost = frameStub() }
				btn.pulsableItem.spentGhost:Hide()
				btn.SetApplicationBar = function(b, _, cfg) b._appCfg = cfg end
				btn.SetDurationBar = function(b, _, cfg) b._durCfg = cfg end
				btn.SetDurationText = function(b) b._hasDurText = true end
				self._slots[key] = { filter = filter, opts = opts, btn = btn }
				if opts and opts.initializeFrame then opts.initializeFrame(btn) end
				return btn
			end
			containers10[#containers10 + 1] = c
			return c
		end
		return origCF(ftype, name, parent, template)
	end
	local aeChunk = assert(loadfile(dir .. "/AuraEngine.lua"))
	local aeNs = {
		Camera = ns.Camera, Parser = ns.Parser, Glow = ns.Glow, RULES = ns.RULES, TEX = ns.TEX,
		CROWN_FOR_ART = ns.CROWN_FOR_ART, SIDE_FOR_CROWN = ns.SIDE_FOR_CROWN,
		ART_BY_ID = ns.ART_BY_ID, hasNativeBlizzOverlays = ns.hasNativeBlizzOverlays,
		resolveArtTexture = ns.resolveArtTexture, isIconFrame = ns.isIconFrame,
		ICON_FRAME_STRATA = ns.ICON_FRAME_STRATA, placeBuffIcon = ns.placeBuffIcon, iconTimeSize = ns.iconTimeSize, newIconSwipe = ns.newIconSwipe, placeIconSwipe = ns.placeIconSwipe, drawEnd = ns.drawEnd, clearEnd = ns.clearEnd, Core = ns.Core, isSecret = ns.isSecret,
		Glow = ns.Glow, GLOW_ASSETS = ns.GLOW_ASSETS,
	}
	aeChunk(ADDON, aeNs)
	expect(aeNs.AuraEngine.init() == true, "Scenario 10 AuraEngine initialized")
	aeNs.AuraEngine.registerClassRules("MAGE", {}, ns.Core.db())
	local pomSlot = containers10[1]._slots["sf_mage_presence_of_mind_A"]
	expect(pomSlot ~= nil, "Presence of Mind (noTimer=true) slot registered")
	local pomBar = pomSlot.btn.pulsableItem.applicationBar
	expect(pomBar.customTexture._masks == 0 and not pomBar.durationMask:IsShown(), "noTimer buff detaches & hides durationMask so untimed buff stays 100% visible")
	expect(not pomBar.durationBg:IsShown(), "noTimer buff keeps durationBg pill hidden")

	-- Simulate a brand-new lazy pooled slot instantiated mid-combat (hidden="true" applicationBar, unbound durationBar!)
	local fofSlot = containers10[1]._slots["sf_mage_fingers_of_frost_A"]
	local freshBtn = frameStub("sf_lazy_combat_btn", containers10[1])
	local freshApp = frameStub()
	freshApp:Hide() -- matches Templates.xml hidden="true"
	freshApp.durationBar = frameStub()
	freshApp.durationBar.GetStatusBarTexture = function() return frameStub() end
	freshApp.customTexture = frameStub()
	freshApp.customTexture.pulse = frameStub()
	freshApp.customTexture._masks = 0
	freshApp.customTexture.AddMaskTexture = function(t) t._masks = t._masks + 1 end
	freshApp.customTexture.RemoveMaskTexture = function(t) t._masks = math.max(0, t._masks - 1) end
	freshApp.ghostTexture = frameStub()
	freshApp.buffIcon = frameStub(); freshApp.buffIcon:Hide()
	freshApp.durationMask = frameStub()
	freshApp.durationText = frameStub()
	freshApp.durationBg = frameStub()
	freshBtn.pulsableItem = { applicationBar = freshApp, spentGhost = frameStub() }
	freshBtn.SetApplicationBar = function(b, _, cfg) b._appCfg = cfg end
	freshBtn.SetDurationBar = function(b, _, cfg) b._durCfg = cfg end
	freshBtn.SetDurationText = function(b) b._hasDurText = true end
	inCombat = true
	fofSlot.opts.initializeFrame(freshBtn)
	expect(freshApp:IsShown() == true, "Fresh lazy mid-combat slot reveals non-secure appBar for apps==0 rules")
	expect(freshApp.customTexture._masks == 0 and not freshApp.durationMask:IsShown(), "Fresh lazy mid-combat slot keeps durationMask detached until durationBar is bound out of combat")
	expectNoCombatViolations("Lazy mid-combat slot init causes ZERO combat violations")
	inCombat = false
	CreateFrame = origCF
	C_Secrets = nil; C_AddOns = nil; Enum = nil; AuraContainerSortMethod = nil; AuraContainerSortDirection = nil; C_StringUtil = nil

	-- 10b. SPELL_ACTIVATION_OVERLAY_HIDE(nil) wipes ONLY overlays, keeping active serverGlowSpells (Frostfire Bolt -> FoF) alive!
	fakeBuffs, fakeDebuffs, fakeTargetDebuffs = {}, {}, {}
	fire("UNIT_AURA", "player")
	local origGetSpellName = C_Spell and C_Spell.GetSpellName
	if C_Spell then
		C_Spell.GetSpellName = function(id)
			if id == 44614 then return "Frostfire Bolt" end
			if id == 44544 then return "Fingers of Frost" end
			return origGetSpellName and origGetSpellName(id)
		end
	end
	fire("SPELL_ACTIVATION_OVERLAY_SHOW", 44544)
	fire("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 44614)
	fire("SPELL_ACTIVATION_OVERLAY_HIDE", nil)
	local acts10b = ns.Core.activeActivations()
	expect(#acts10b == 1 and acts10b[1].id == "mage_fingers_of_frost",
		"SPELL_ACTIVATION_OVERLAY_HIDE(nil) preserves active serverGlowSpells (Frostfire Bolt keeps FoF alive without triggering target_debuff)")
	fire("SPELL_ACTIVATION_OVERLAY_GLOW_HIDE", 44614)
	expect(#ns.Core.activeActivations() == 0, "SPELL_ACTIVATION_OVERLAY_GLOW_HIDE cleanly clears serverGlowSpells")
	if C_Spell then C_Spell.GetSpellName = origGetSpellName end

	-- 10c. CDM Cooldown:GetCooldownTimes() refresh + past-estDuration non-collapse + early-login nil retry
	local origCdmApi, origGetCVarBool = C_CooldownViewer, GetCVarBool
	local origBuffIconViewer = _G.BuffIconCooldownViewer
	local cdmReady = false
	local cdStartMs, cdDurMs = clock * 1000, 15000
	local cdmItem = frameStub("SimCdmFofItem", UIParent)
	cdmItem.cooldownID = 77701
	cdmItem.isActive = true
	cdmItem.Cooldown = { GetCooldownTimes = function() return cdStartMs, cdDurMs end }
	local fakeViewer = frameStub("BuffIconCooldownViewer", UIParent)
	fakeViewer.itemFramePool = {
		EnumerateActive = function()
			local done = false
			return function()
				if not done then done = true; return cdmItem end
			end
		end,
	}
	_G.BuffIconCooldownViewer = fakeViewer
	GetCVarBool = function(k) if k == "cooldownViewerEnabled" then return true end return origGetCVarBool and origGetCVarBool(k) end
	C_CooldownViewer = {
		GetCooldownViewerCooldownInfo = function(cid)
			if cid == 77701 and cdmReady then return { spellID = 44544 } end
			return nil
		end,
	}
	ns.Core.evaluate()
	expect(#ns.Core.activeActivations() == 0, "Early-login nil CDM cooldown info produces 0 activations without poisoning cache")
	cdmReady = true
	ns.Core.evaluate()
	expect(#ns.Core.activeActivations() == 1 and ns.Core.activeActivations()[1].id == "mage_fingers_of_frost",
		"CDM cooldown info resolves cleanly once ready (not permanently cached as false)")
	advance(11)
	ns.Core.evaluate()
	expect(math.abs(ns.Core.activeActivations()[1].remaining - 4) < 0.1, "CDM Cooldown timer counts down accurately (4s left)")
	cdStartMs, cdDurMs = clock * 1000, 15000 -- Buff refreshed!
	ns.Core.evaluate()
	expect(math.abs(ns.Core.activeActivations()[1].remaining - 15) < 0.1, "CDM Cooldown refresh resets remaining time cleanly to 15s")
	-- Secret/unreadable CDM cooldown past estDuration stays active with duration=0 (no Mask_V collapse!)
	cdStartMs, cdDurMs = SECRET_TOKEN, SECRET_TOKEN
	advance(20)
	ns.Core.evaluate()
	local pastEst = ns.Core.activeActivations()[1]
	expect(pastEst ~= nil and pastEst.duration == 0 and pastEst.remaining == 0,
		"CDM item still visible past estDuration keeps duration=0/remaining=0 instead of collapsing")
	_G.BuffIconCooldownViewer = origBuffIconViewer
	C_CooldownViewer = origCdmApi
	GetCVarBool = origGetCVarBool
	ns.Core.evaluate()

	-- 10d. collectCastTimeRules: Hot Streak fires when Fireball is ALSO instant (Brain Freeze rt==0), and does NOT false-fire under PoM!
	local origCSpell = C_Spell
	local origKnown = IsSpellKnown
	IsSpellKnown = function(id) return id == 11366 or id == 133 or (origKnown and origKnown(id)) end
	C_Spell = {
		GetSpellName = function(id)
			if id == 11366 then return "Pyroblast" end
			if id == 133 then return "Fireball" end
			return GetSpellInfo(id)
		end,
		GetSpellInfo = function(q)
			if q == 11366 or q == "Pyroblast" then return { castTime = 0, spellID = 11366 } end
			if q == 133 or q == "Fireball" then return { castTime = 0, spellID = 133 } end
			return nil
		end,
	}
	ns.Core.evaluate()
	local hasHsWithBf = false
	for _, a in ipairs(ns.Core.activeActivations()) do if a.id == "mage_hot_streak" then hasHsWithBf = true end end
	expect(hasHsWithBf == true, "Hot Streak still fires via castTime==0 even when Brain Freeze drops Fireball castTime to 0")
	fakeBuffs = { { name = "Presence of Mind", spellId = 12043, icon = 1, applications = 0, duration = 0, expirationTime = 0 } }
	fire("UNIT_AURA", "player")
	local hasHsWithPom = false
	for _, a in ipairs(ns.Core.activeActivations()) do if a.id == "mage_hot_streak" then hasHsWithPom = true end end
	expect(hasHsWithPom == false, "Hot Streak cast-time fallback does NOT false-fire while Presence of Mind (12043) is active")
	fakeBuffs = {}
	fire("UNIT_AURA", "player")
	C_Spell = origCSpell
	IsSpellKnown = origKnown
	ns.Core.evaluate()

	-- 10e. Multi-clause conditional macro in Glow.lua glows BOTH spells under both Classic ("macro", idx) AND Forever 1.60 ("macro", spellId, "spell")!
	local origGAI, origGMS, origGMB, origGAT, origGMIBN = GetActionInfo, GetMacroSpell, GetMacroBody, GetActionText, GetMacroIndexByName
	local origBtn2Action = btn2.action
	btn2.action = 99
	GetActionInfo = function(slot)
		if slot == 99 then return "macro", 99 end
		return origGAI(slot)
	end
	GetMacroSpell = function(idx)
		if idx == 99 then return "Ice Lance", nil, 30455 end
		return origGMS and origGMS(idx)
	end
	GetMacroBody = function(idx)
		if idx == 99 then return "#showtooltip\n/cast [mod:alt] Pyroblast; Ice Lance" end
		return origGMB and origGMB(idx)
	end
	ns.Glow.scanButtons()
	local hsMacroRects = ns.Glow.getMatchingButtonRects(ns.RULE_BY_ID["mage_hot_streak"], {})
	local fofMacroRects = ns.Glow.getMatchingButtonRects(ns.RULE_BY_ID["mage_fingers_of_frost"], {})
	local sawHsOnBtn2, sawFofOnBtn2 = false, false
	for _, r in ipairs(hsMacroRects) do if r.btn == btn2 then sawHsOnBtn2 = true end end
	for _, r in ipairs(fofMacroRects) do if r.btn == btn2 then sawFofOnBtn2 = true end end
	expect(sawHsOnBtn2 and sawFofOnBtn2, "Multi-clause macro (/cast [mod:alt] Pyroblast; Ice Lance) glows for BOTH Hot Streak and Fingers of Frost!")

	-- Also test Forever 1.60 ("macro", 30455, "spell") + GetActionText -> GetMacroIndexByName -> GetMacroBody
	GetActionInfo = function(slot)
		if slot == 99 then return "macro", 30455, "spell" end
		return origGAI(slot)
	end
	GetActionText = function(slot) if slot == 99 then return "PyroLance" end return origGAT and origGAT(slot) end
	GetMacroIndexByName = function(nm) if nm == "PyroLance" then return 99 end return origGMIBN and origGMIBN(nm) end
	ns.Glow.scanButtons()
	local hsMacro160 = ns.Glow.getMatchingButtonRects(ns.RULE_BY_ID["mage_hot_streak"], {})
	local fofMacro160 = ns.Glow.getMatchingButtonRects(ns.RULE_BY_ID["mage_fingers_of_frost"], {})
	local sawHs160, sawFof160 = false, false
	for _, r in ipairs(hsMacro160) do if r.btn == btn2 then sawHs160 = true end end
	for _, r in ipairs(fofMacro160) do if r.btn == btn2 then sawFof160 = true end end
	expect(sawHs160 and sawFof160, "Forever 1.60 spell-macro (\"macro\", 30455, \"spell\") still parses GetMacroBody for BOTH Hot Streak and Fingers of Frost!")

	btn2.action = origBtn2Action
	GetActionInfo, GetMacroSpell, GetMacroBody, GetMacroIndexByName, GetActionText = origGAI, origGMS, origGMB, origGMIBN, origGAT
	ns.Glow.scanButtons()

	-- 10f. Native WoW in-game multi-proc glows (flush bw x bh, priority FrameLevels, per-build 3-color palettes + glowStyle, Indicator-Gray orbs!)
	do
		local db = ns.Core.db()
		-- Verify cleanGlowV8 migration ran at login and cleared any stale db.trace
		expect(db.cleanGlowV8 == true and db.glowStyle == "ants" and db.glowPips == true and db.trace == nil,
			"cleanGlowV8 defaults to native WoW Proc Glow + multi-proc orbs and clears db.trace")

		-- Verify per-build Spec Sets apply BOTH build glowStyle AND distinct 3-color multi-proc palettes!
		ns.Core.applySpecSet("MAGE", "arcane")
		expect(db.glowStyle == "sparkle", "Mage Arcane Build Set applies WoW Autocast (sparkle) glow style")
		ns.Core.applySpecSet("MAGE", "frost")
		expect(db.glowStyle == "ants", "Mage Frost Build Set applies WoW Proc Glow (ants) glow style")
		local fofCol = db.rules["mage_fingers_of_frost"] and db.rules["mage_fingers_of_frost"].color
		local shatCol = db.rules["mage_shatter_frozen"] and db.rules["mage_shatter_frozen"].color
		local ccCol = db.rules["mage_clearcasting"] and db.rules["mage_clearcasting"].color
		expect(fofCol and shatCol and ccCol
			and (fofCol[1] ~= shatCol[1] or fofCol[2] ~= shatCol[2])
			and (shatCol[1] ~= ccCol[1] or shatCol[3] ~= ccCol[3]),
			"Mage Frost Build Set assigns distinct harmonious colors to FoF, Shatter Frozen, and Clearcasting")
		ns.Core.applySpecSet("WARRIOR", "arms")
		expect(db.glowStyle == "brackets", "Warrior Arms Build Set applies WoW Alt Proc (brackets) glow style")
		ns.Core.applySpecSet("MAGE", "frost")

		-- Verify Lua Glow.apply uses STRICT flush size (bw x bh, zero +12px overspill!) and renders 3 distinct native Blizzard orbs on 3 overlapping procs
		local sameCyan = { 0.36, 0.88, 1.00 }
		local multiActs = {
			{ id = "mage_fingers_of_frost", rule = ns.RULE_BY_ID["mage_fingers_of_frost"], color = sameCyan, showGlow = true, urgent = false },
			{ id = "mage_shatter_frozen",   rule = ns.RULE_BY_ID["mage_shatter_frozen"],   color = sameCyan, showGlow = true, urgent = false },
			{ id = "mage_clearcasting",     rule = ns.RULE_BY_ID["mage_clearcasting"],     color = sameCyan, showGlow = true, urgent = false },
		}
		-- Point btn2 to Frostfire Bolt (44614) which matches ALL THREE rules (FoF + Shatter Frozen + Clearcasting)!
		local origBtn2Act = btn2.action
		local origGai2 = GetActionInfo
		btn2.action = 88
		GetActionInfo = function(slot)
			if slot == 88 then return "spell", 44614 end
			return origGai2(slot)
		end
		ns.Glow.scanButtons()

		local stylesToTest = { "ants", "pulse", "sparkle", "brackets", "pixel", "bar", "slim" }
		for _, stId in ipairs(stylesToTest) do
			ns.Glow.apply(multiActs, { glowEnabled = true, glowStyle = stId, glowPips = true }, {})
		end
		ns.Glow.apply(multiActs, { glowEnabled = true, glowStyle = "ants", glowPips = true }, {})
		local gfFound = nil
		for _, f in ipairs(frames) do
			if f:IsShown() and f.pips and f.pips[1] and f.pips[1]:IsShown() and f.pips[3] and f.pips[3]:IsShown() then
				gfFound = f
				break
			end
		end
		expect(gfFound ~= nil, "Lua Glow renders flush native WoW glow with visible multi-proc orbs for 3 overlapping procs (active=" .. tostring(ns.Glow.getActiveCount()) .. ", scanned=" .. tostring(ns.Glow.getScannedCount()) .. ")")
		expect(gfFound and gfFound:GetWidth() == 36 and gfFound:GetHeight() == 36,
			"Lua Glow frame is strictly flush 36x36 (zero +12px neighbor overspill!)")
		expect(gfFound and gfFound.pips[1]:IsShown() and gfFound.pips[2]:IsShown() and gfFound.pips[3]:IsShown() and (not gfFound.pips[4]:IsShown()),
			"3 overlapping procs show exactly 3 native Blizzard Indicator-Gray orbs side-by-side")
		ns.Glow.apply(multiActs, { glowEnabled = true, glowStyle = "ants", glowPips = false }, {})
		expect(gfFound and (not gfFound.pips[1]:IsShown()) and (not gfFound.pips[2]:IsShown()),
			"glowPips=false cleanly hides all multi-proc orbs")
		ns.Glow.clearAll()

		-- Verify native AuraEngine multi-proc priority FrameLevels + flush size + distinct orbs on shared button!
		-- Test on our active Scenario 10 AuraEngine instance (aeNs.AuraEngine) with both FoF & Shatter Frozen forced to identical cyan!
		local origCTex = _G.C_Texture
		_G.C_Texture = { GetAtlasInfo = atlasInfo }
		ns.Core.setRuleOverride("mage_fingers_of_frost", "color", { 0.36, 0.88, 1.00 }, true)
		ns.Core.setRuleOverride("mage_shatter_frozen", "color", { 0.36, 0.88, 1.00 }, true)
		db.glowStyle = "ants"
		db.glowPips = true
		aeNs.AuraEngine.syncButtonGlows(db, {})
		local shatSlot10 = containers10[2] and containers10[2]._slots["sf_mage_shatter_frozen_A"]
		if freshApp and shatSlot10 and shatSlot10.btn then
			local fofApp = freshApp
			local shatApp = shatSlot10.btn.pulsableItem.applicationBar
			local fofGf, shatGf
			for _, f in ipairs(frames) do
				if (not fofGf) and f:GetParent() == fofApp and f:IsShown() and f.pipFrame then fofGf = f end
				if (not shatGf) and f:GetParent() == shatApp and f:IsShown() and f.pipFrame then shatGf = f end
			end
			expect(fofGf ~= nil and shatGf ~= nil, "AuraEngine binds native WoW FlipBook glow frames for both FoF and Shatter Frozen")
			if fofGf and shatGf then
				expect(fofGf:GetWidth() == 36 and fofGf:GetHeight() == 36 and shatGf:GetWidth() == 36 and shatGf:GetHeight() == 36,
					"Native AuraEngine glow frames are strictly flush 36x36 (zero neighbor overspill!)")
				expect(fofGf:GetFrameLevel() > shatGf:GetFrameLevel(),
					"Higher-priority FoF border FrameLevel sits cleanly above Shatter Frozen (zero double-border whiteout!)")
				expect(fofGf.pipFrame:IsShown() and shatGf.pipFrame:IsShown()
					and fofGf.pipFrame:GetFrameLevel() > fofGf:GetFrameLevel()
					and shatGf.pipFrame:GetFrameLevel() > fofGf:GetFrameLevel(),
					"Both multi-proc native Blizzard Indicator-Gray pipFrames float cleanly above ALL borders!")
			end
		end

		-- Restore clean state
		_G.C_Texture = origCTex
		ns.Core.clearRuleOverride("mage_fingers_of_frost", "color", true)
		ns.Core.clearRuleOverride("mage_shatter_frozen", "color", true)
		btn2.action = origBtn2Act
		GetActionInfo = origGai2
		ns.Glow.scanButtons()
		aeNs.AuraEngine.syncButtonGlows(db, {})
	end
end

-- Scenario 11: the minimap button, from a new install on each client of the TOC
do
	local GLOBALS = { "SpellForeverDB", "EditModeManagerFrame", "Enum", "GetMinimapShape", "IsShiftKeyDown", "GetCursorPosition",
		"SpellForeverMain", "SpellForeverMinimapButton", "SpellForeverPreviewBar", "SpellForeverOverlayGroup", "SpellForeverOverlayRoot",
		"SpellForeverProcStrip" }
	local keep, keepSlash, keepChat, keepTip = {}, SlashCmdList["SPELLFOREVER"], DEFAULT_CHAT_FRAME.AddMessage, {}
	for _, k in ipairs(GLOBALS) do keep[k] = _G[k] end
	local chat, tip, shift, cursor = {}, nil, false, { 500, 500 }
	DEFAULT_CHAT_FRAME.AddMessage = function(self, m) chat[#chat + 1] = m keepChat(self, m) end
	IsShiftKeyDown = function() return shift end
	GetCursorPosition = function() return cursor[1], cursor[2] end
	for k, fn in pairs({
		SetOwner = function() tip = {} end,
		AddLine = function(_, s) tip[#tip + 1] = s end,
		Hide = function() tip = nil end,
	}) do
		keepTip[k] = rawget(GameTooltip, k) or false
		GameTooltip[k] = fn
	end
	Minimap:SetSize(140, 140)
	inCombat = false

	-- A login with what is saved. Classic Era has no Edit Mode here.
	local function login(saved, edit)
		local from, other = #frames, {}
		SpellForeverDB = saved
		EditModeManagerFrame = edit and keep.EditModeManagerFrame or nil
		Enum = { EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 } }
		for _, f in ipairs(files) do
			if edit or not f:find("LibEditMode/", 1, true) or f:find("namespaced") then
				assert(loadfile(dir .. "/" .. f))(ADDON, other)
			end
		end
		for i = from + 1, #frames do
			local f = frames[i]
			if f._events and f._events.PLAYER_LOGIN and f._OnEvent then f._OnEvent(f, "PLAYER_LOGIN") end
		end
		runTimers()
		local box -- the settings box: the check button made right before its text
		for i = from + 1, #frames do
			local f = frames[i]
			if f._events then f._events = {} end
			if rawget(f, "_text") == "Show Minimap Button" then box = frames[i - 1] end
		end
		return other, SpellForeverMinimapButton, SpellForeverMain, box
	end
	local function near(a, b) return math.abs(a - b) < 0.01 end

	for _, client in ipairs({ { "Forever", true }, { "Classic Era", false } }) do
		local name, edit = client[1] .. ": ", client[2]
		local db = { lang = "en" }
		local n, b, main, box = login(db, edit)
		local function click(mouse, withShift)
			shift, chat = withShift or false, {}
			b._OnClick(b, mouse)
			shift = false
		end
		local function slash(s) chat = {} SlashCmdList["SPELLFOREVER"](s) end
		local function at(x, y) local _, _, _, bx, by = b:GetPoint() return near(bx, x) and near(by, y) end

		expect(b:GetParent() == Minimap and b:IsShown() and db.minimapShown == true, name .. "a new install has the minimap button")
		click("LeftButton")
		expect(main:IsShown(), name .. "a left click opens the window")
		click("LeftButton")
		expect(not main:IsShown(), name .. "and closes it")
		click("RightButton")
		expect(n.Core.isPreviewActive() and not main:IsShown(), name .. "a right click starts the preview")
		click("RightButton", true)
		expect(not n.Core.isPreviewActive() and b:IsShown(), name .. "and stops it, with Shift too")

		b._OnEnter(b)
		local lines = table.concat(tip, "\n")
		for _, s in ipairs({ "Left-click: Open / close window", "Right-click: Toggle live preview",
			"Shift + left-click: Hide this button", "Drag: Move it" }) do
			expect(lines:find(s, 1, true) ~= nil, name .. "the tooltip says: " .. s)
		end

		local a = math.rad(142)
		expect(db.minimapAngle == 142 and at(78 * math.cos(a), 78 * math.sin(a)), name .. "it starts at 142 degrees, clear of our other addons")
		cursor = { 500, 900 }
		b._OnDragStart(b)
		expect(tip == nil, name .. "dragging closes the tooltip")
		b._OnUpdate(b)
		b._OnDragStop(b)
		expect(near(db.minimapAngle, 90) and at(0, 78) and b._OnUpdate == nil, name .. "dragged, it stays there")
		GetMinimapShape = function() return "SQUARE" end
		cursor = { 900, 900 }
		b._OnDragStart(b) b._OnUpdate(b)
		expect(near(db.minimapAngle, 45) and at(78 - 10 * math.sqrt(0.5), 78 - 10 * math.sqrt(0.5)), name .. "a square minimap: it goes into the corner")
		Minimap:SetSize(200, 200)
		Minimap._OnSizeChanged(Minimap)
		expect(at(108 - 10 * math.sqrt(0.5), 108 - 10 * math.sqrt(0.5)), name .. "another addon makes the minimap bigger: it follows")
		GetMinimapShape = nil
		Minimap:SetSize(140, 140)
		Minimap._OnSizeChanged(Minimap)

		b._OnEnter(b)
		click("LeftButton", true)
		expect(not b:IsShown() and not main:IsShown() and db.minimapShown == false, name .. "Shift + left click hides it and opens nothing")
		expect(b._OnUpdate == nil and tip == nil, name .. "hidden, it does no work and leaves no tooltip")
		expect(#chat == 1 and chat[1]:find("/sf minimap", 1, true) and chat[1]:find("Settings", 1, true), name .. "one chat line says how to bring it back")

		n.UI.openTab(7)
		expect(main:IsShown() and box:GetChecked() == false, name .. "the box in the settings is off")
		slash("minimap")
		expect(b:IsShown() and db.minimapShown == true and box:GetChecked() and #chat == 1, name .. "/sf minimap brings it back, and the box follows")
		click("LeftButton", true)
		expect(main:IsShown() and not box:GetChecked(), name .. "hidden with the window open: the window stays, the box follows")
		box:SetChecked(true)
		box._OnClick(box)
		expect(b:IsShown() and db.minimapShown == true, name .. "the box brings it back")
		slash("minimap")
		expect(not b:IsShown() and db.minimapShown == false and #chat == 1 and chat[1]:find("/sf minimap", 1, true), name .. "/sf minimap hides it too")
		slash("help")
		expect(#chat == 1 and chat[1]:find("/sf minimap", 1, true), name .. "the help names the command")

		db.lang, db.minimapAngle = "tr", 215 -- where it started up to 0.1.7
		n, b, main = login(db, edit)
		expect(not b:IsShown() and db.minimapAngle == 215 and at(78 * math.cos(math.rad(215)), 78 * math.sin(math.rad(215))),
			name .. "after /reload it is still hidden, and a saved place is kept")
		slash("minimap")
		expect(b:IsShown(), name .. "and still comes back")
		b._OnEnter(b)
		lines = table.concat(tip, "\n")
		expect(lines:find("Shift + sol tik: Bu butonu gizle", 1, true) and lines:find("Sürükle: Yerini degistir", 1, true), name .. "the tooltip in Turkish")
		click("LeftButton", true)
		expect(#chat == 1 and chat[1]:find("Geri getirmek için: /sf minimap", 1, true), name .. "the chat line in Turkish")
	end

	for _, k in ipairs(GLOBALS) do _G[k] = keep[k] end
	SlashCmdList["SPELLFOREVER"], DEFAULT_CHAT_FRAME.AddMessage = keepSlash, keepChat
	for k, fn in pairs(keepTip) do GameTooltip[k] = fn or nil end
	Minimap._OnSizeChanged = nil
end

-- Scenario 12: what the audit of December 2026 found. Each part is a fresh login with a class, its bars and its saved settings.
do
	local GLOBALS = { "SpellForeverDB", "Enum", "C_Secrets", "C_AddOns", "C_StringUtil", "C_Spell", "C_SpellActivationOverlay",
		"AuraContainerSortMethod", "AuraContainerSortDirection", "CreateFrame", "GetSpellInfo", "GetActionInfo", "LibStub", "UnitHealth", "GetComboPoints", "EnumerateFrames",
		"C_CooldownViewer", "GetCVarBool", "BuffIconCooldownViewer", "SpellForeverArtPicker",
		"GetBindingKey", "SetOverrideBindingClick", "ClearOverrideBindings", "SecureHandlerSetFrameRef", "SecureHandlerWrapScript", "GetBuildInfo", "RegisterAutoHide", "QueryCastSequence", "UIErrorsFrame", "IsAltKeyDown", "IsShiftKeyDown", "IsControlKeyDown",
		"RegisterStateDriver", "UnregisterStateDriver", "SecureCmdOptionParse", "MultiBarBottomLeftButton1", "MultiBarBottomLeftButton2",
		"SpellForeverMain", "SpellForeverMinimapButton", "SpellForeverPreviewBar", "SpellForeverOverlayGroup", "SpellForeverOverlayRoot",
		"SpellForeverView", "SpellForeverMiddle", "SpellForeverAuraRoot", "SpellForeverProcStrip", "SpellForeverShield", "SpellForeverBars", "UnitGetTotalAbsorbs", "UnitName", "EditModeManagerFrame", "GetBuildInfo" }
	local keep, keepSlash, keepChat = {}, SlashCmdList["SPELLFOREVER"], DEFAULT_CHAT_FRAME.AddMessage
	for _, k in ipairs(GLOBALS) do keep[k] = _G[k] end
	local keepClass, keepToken, keepStance, keepKnown = playerClassName, playerClassToken, playerStance, knownSpells
	local keepAction = { btn1.action, btn2.action, btn3.action }
	local chat = {}
	DEFAULT_CHAT_FRAME.AddMessage = function(self, m) chat[#chat + 1] = m keepChat(self, m) end

	-- The game's aura containers on Forever: a slot is a button with our template's parts
	local function auraContainers(list)
		C_Secrets = { GetSpellAuraSecrecy = function() return 1 end }
		C_AddOns = { LoadAddOn = function(name) return name == "Blizzard_AuraContainer", nil end }
		Enum = {
			EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 },
			StatusBarFillStyle = { Standard = 0, Center = 1, StandardNoRangeFill = 2 },
			StatusBarTimerDirection = { RemainingTime = 1 }, NumericRuleFormatRounding = { Up = 1 },
		}
		AuraContainerSortMethod, AuraContainerSortDirection = { ExpirationOnly = 1 }, { Reverse = 1 }
		C_StringUtil = { CreateNumericRuleFormatter = function() return { AddBreakpoint = function(self, b) self.format = b.format end } end }
		CreateFrame = function(ftype, name, parent, template)
			if ftype ~= "AuraContainer" then return keep.CreateFrame(ftype, name, parent, template) end
			local c = frameStub(name, parent)
			c._slots, c._enabled, c._switched = {}, {}, 0
			c.SetUnit, c.SetEnabled, c.SetEditModePreviewEnabled = function() end, function() end, function() end
			c.UpdateAllAuras = function() end
			c.SetAuraSlotEnabled = function(self, key, on) self._enabled[key], self._switched = on, self._switched + (inCombat and 1 or 0) end
			local function newButton(self, key, opts)
				local b, bar = frameStub(key, self), frameStub()
				for _, k in ipairs({ "durationBar", "customTexture", "ghostTexture", "buffIcon", "durationMask", "durationText", "durationBg" }) do bar[k] = frameStub() end
				bar.durationBar.GetStatusBarTexture = function() return frameStub() end
				bar._parent = b
				b.pulsableItem = { applicationBar = bar, spentGhost = frameStub() }
				for k, as in pairs({ SetApplicationBar = "_charges", SetApplicationCount = "_count", SetDurationBar = "_time", SetDurationText = "_timeText", SetDurationCooldown = "_swipe", SetIcon = "_icon" }) do
					b[k] = function(self, region, o) self[as] = { region, o } end
				end
				b._ids = opts.candidateFilters.includeSpellIDs
				b:Hide() -- (the game shows a slot while its aura is there)
				return b
			end
			c.AddAuraSlot = function(self, key, _, opts)
				local b = newButton(self, key, opts)
				self._slots[key] = b
				opts.initializeFrame(b)
				return b
			end
			-- A group: ten buttons are made at once, and the game puts those with an aura in a row
			c.AddAuraGroup = function(self, key, filter, opts)
				self._group = { key = key, filter = filter, opts = opts, buttons = {} }
				for i = 1, 10 do
					self._group.buttons[i] = newButton(self, key, opts)
					opts.initializeFrame(self._group.buttons[i])
				end
			end
			c.SetAuraGroupEnabled = function(self, key, on) assert(self._group and self._group.key == key) self._enabled[key] = on end
			c.SetAuraGroupLayout = function(self, key, o) assert(self._group and self._group.key == key) self._gap = o.elementSpacing end
			list[#list + 1] = c
			return c
		end
	end

	-- o: class, bars = { [action slot] = spell ID }, names = { [spell ID] = name }, db, native (Forever's aura containers), before()
	local function login(o)
		for _, k in ipairs(GLOBALS) do _G[k] = keep[k] end
		local s = { from = #frames, containers = {}, ns = {}, bars = o.bars or {} }
		playerClassName, playerClassToken, playerStance = o.class, o.class, o.stance or 1
		inCombat, fakeBuffs, fakeDebuffs, fakeTargetDebuffs, timers = false, {}, {}, {}, {}
		targetExists, targetHostile, targetDead, targetHp = false, false, false, 100
		btn1.action, btn2.action, btn3.action = 1, 2, 3
		GetActionInfo = function(slot) if s.bars[slot] then return "spell", s.bars[slot] end end
		GetSpellInfo = function(id) return (o.names or {})[id] or ("Spell" .. tostring(id)), nil, 1 end
		Enum = { EditModeSettingDisplayType = { Dropdown = 0, Checkbox = 1, Slider = 2 } }
		if o.native then auraContainers(s.containers) end
		if o.before then o.before(s) end
		SpellForeverDB = o.db or { lang = "en" }
		for _, f in ipairs(files) do if f ~= o.without then assert(loadfile(dir .. "/" .. f))(ADDON, s.ns) end end
		function s.send(event, ...)
			for i = s.from + 1, #frames do
				local f = frames[i]
				if f._events and f._events[event] and f._OnEvent then f._OnEvent(f, event, ...) end
			end
		end
		function s.fight()
			s.send("PLAYER_REGEN_DISABLED")
			inCombat = true
			runTimers(1)
		end
		function s.peace()
			inCombat = false
			s.send("PLAYER_REGEN_ENABLED")
			runTimers()
		end
		-- The player has this buff, and the game shows its slots in the containers
		function s.buff(rule, ...)
			fakeBuffs = { ... }
			for _, c in ipairs(s.containers) do
				local id = fakeBuffs[1] and fakeBuffs[1].spellId
				for key, b in pairs(c._slots) do
					b:SetShown(key:find("sf_" .. rule .. "_", 1, true) == 1 and (not key:find("_again", 1, true) or b._ids[id] == true))
				end
			end
			s.send("UNIT_AURA", "player")
		end
		function s.active(id)
			for _, a in ipairs(s.ns.Core.activeActivations()) do if a.id == id then return a end end
		end
		-- Where a glow is lit on the screen, the native ones and the Lua ones: "100 200"
		function s.lit()
			local at = {}
			for i = s.from + 1, #frames do
				local f = frames[i]
				if rawget(f, "procLoop") and f:IsVisible() and f:GetEffectiveAlpha() > 0.05 and f._pt then at[#at + 1] = ("%d"):format(f._pt[4]) end
			end
			table.sort(at)
			return table.concat(at, " ")
		end
		function s.logout()
			for i = s.from + 1, #frames do frames[i]._events = {} end
			timers = {}
		end
		s.send("PLAYER_LOGIN")
		s.send("PLAYER_ENTERING_WORLD", true, false)
		runTimers()
		return s
	end
	local function aura(id, name, more)
		local a = { name = name, spellId = id, icon = 1, applications = 0, duration = 15, expirationTime = clock + 15, isFromPlayerOrPlayerPet = true }
		for k, v in pairs(more or {}) do a[k] = v end
		return a
	end

	-- 12.1 A glow on a button follows the spell when a form, stance or page change moves it in a fight
	do
		local CENTER = btn1.GetCenter
		btn1.GetCenter = function() return 100, 50 end
		btn2.GetCenter = function() return 200, 50 end
		local OMEN, NAMES = "dru_omen_of_clarity", { [5176] = "Wrath", [8921] = "Moonfire", [1082] = "Claw", [5221] = "Shred", [16870] = "Clearcasting" }
		local function druid(bars, db)
			return login({ class = "DRUID", native = true, names = NAMES, db = db, bars = bars or { [1] = 5176, [2] = 2782, [73] = 768, [74] = 5221 } })
		end
		local function catForm(s)
			btn1.action, btn2.action, playerStance = 73, 74, 3
			s.send("UPDATE_SHAPESHIFT_FORM") s.send("ACTIONBAR_PAGE_CHANGED") s.send("UPDATE_BONUS_ACTIONBAR")
			runTimers(1)
		end
		local function ownGlows(s)
			local l = {}
			for i = s.from + 1, #frames do if rawget(frames[i], "pipFrame") then l[#l + 1] = frames[i] end end
			return l
		end

		local s = druid()
		s.fight()
		s.buff(OMEN, aura(16870, "Clearcasting"))
		expect(s.lit() == "100", "12.1 caster form: the glow is on Wrath")
		catForm(s)
		expect(s.lit() == "200" and s.ns.AuraEngine.handlesGlow(OMEN), "12.1 cat form in the same fight: the glow is on Shred, not on the old button")
		btn1.action, btn2.action = 73, 2
		s.send("ACTIONBAR_PAGE_CHANGED") runTimers(1)
		expect(s.lit() == "" and not s.ns.AuraEngine.handlesGlow(OMEN), "12.1 a page without such a spell: no glow is left behind")
		expect(s.containers[1]._switched == 0 and s.containers[2]._switched == 0, "12.1 no aura slot is switched in a fight")
		s.logout()

		-- The game refuses the move: by a protected frame, by an error, or without a word
		for what, refuse in pairs({
			["protected frames"] = function(gf)
				gf._protected, gf.IsProtected = true, function() return true, false end
				gf.SetAlpha = function(self, a) self._alpha = a end -- (not a protected function in the game)
			end,
			["an error"] = function(gf) gf.SetPoint = function() if inCombat then error("blocked") end end end,
			["silence"] = function(gf) for _, k in ipairs({ "ClearAllPoints", "SetPoint", "Show", "Hide" }) do gf[k] = function() end end end,
		}) do
			s = druid()
			for _, gf in ipairs(ownGlows(s)) do refuse(gf) end
			s.fight()
			s.buff(OMEN, aura(16870, "Clearcasting"))
			expect(s.lit() == "100", "12.1 refused by " .. what .. ": before the form change the glow is on Wrath")
			catForm(s)
			expect(not s.ns.AuraEngine.handlesGlow(OMEN), "12.1 refused by " .. what .. ": the game's half gives the glow up")
			expect(s.lit() == "200", "12.1 refused by " .. what .. ": the stale glow is dark and the Lua glow is on Shred")
			expectNoCombatViolations("12.1 refused by " .. what .. ": no blocked action")
			s.logout()
		end

		-- A drawer of another addon: closing it, the game marks it "statehidden", as it does a bar that comes with the fight
		local drawer = frameStub("SomeDrawer", UIParent)
		drawer._shown = false
		drawer:SetAttribute("statehidden", true)
		local inDrawer = frameStub(nil, drawer)
		inDrawer.GetSpellId = function() return 5176 end
		inDrawer.GetCenter = function() return 600, 50 end
		local drawerLib = { GetAllButtons = function() return { [inDrawer] = true } end, RegisterCallback = function() end }
		s = login({ class = "DRUID", native = true, names = NAMES, bars = { [1] = 5176 }, before = function()
			LibStub = setmetatable({ IterateLibraries = function() return pairs({ ["LibActionButton-1.0"] = drawerLib }) end }, { __call = function() return nil end })
		end })
		local function look()
			for i = s.from + 1, #frames do
				local f = frames[i]
				if rawget(f, "_watchesButtons") and f._OnUpdate then f._OnUpdate(f, 0.2) end
			end
		end
		s.buff(OMEN, aura(16870, "Clearcasting")) look()
		expect(s.lit() == "100", "12.1 a closed drawer: no frame in the empty place of its button (lit: " .. s.lit() .. ")")
		s.fight()
		drawer:Show() look()
		expect(s.lit() == "100 600", "12.1 the drawer opened in the fight: its button is lit (lit: " .. s.lit() .. ")")
		drawer:Hide() look()
		expect(s.lit() == "100", "12.1 the drawer closed in the fight: its frame goes with it (lit: " .. s.lit() .. ")")
		expectNoCombatViolations("12.1 the drawer: no blocked action")
		s.peace()
		drawer:Show() look()
		expect(s.lit() == "100 600", "12.1 the drawer opened after the fight: its button is lit (lit: " .. s.lit() .. ")")
		drawer:Hide() look()
		expect(s.lit() == "100", "12.1 and closed: dark again (lit: " .. s.lit() .. ")")
		s.logout()

		-- Glow Only, and no button for it when the fight starts: the slot has to be on already
		s = druid({ [1] = 2782, [2] = 768, [73] = 768, [74] = 5221 }, { lang = "en", overlayEnabled = false })
		expect(s.containers[1]._enabled["sf_" .. OMEN .. "_A"] == true, "12.1 Glow Only: the aura slot is on before a button shows up")
		s.fight()
		s.buff(OMEN, aura(16870, "Clearcasting"))
		catForm(s)
		expect(s.lit() == "200", "12.1 Glow Only: Shred lights up after the form change")
		s.logout()

		-- A LibActionButton bar with paging of its own: the game sends no event for it, only the library does
		local cb, spell = {}, 5176
		local lab = frameStub("SomeLabButton")
		lab.GetSpellId = function() return spell end
		lab.GetCenter = function() return 300, 50 end
		lab.IsVisible = function() return true end
		local lab2 = frameStub("SomeLabButton2")
		lab2.GetSpellId = function() return spell == 5176 and 768 or 5221 end
		lab2.GetCenter = function() return 400, 50 end
		local lib = { GetAllButtons = function() return { [lab] = true, [lab2] = true } end, RegisterCallback = function(_, ev, fn) cb[ev] = fn end }
		s = login({ class = "DRUID", native = true, names = NAMES, bars = {}, before = function()
			LibStub = setmetatable({ IterateLibraries = function() return pairs({ ["LibActionButton-1.0"] = lib }) end }, { __call = function() return nil end })
		end })
		s.fight()
		s.buff(OMEN, aura(16870, "Clearcasting"))
		expect(s.lit() == "300", "12.1 LibActionButton: the glow is on Wrath")
		spell = 768
		cb.OnButtonUpdate("OnButtonUpdate", lab) cb.OnButtonUpdate("OnButtonUpdate", lab2)
		runTimers(2)
		expect(s.lit() == "400", "12.1 LibActionButton pages by itself in a fight: the glow goes with the spell")
		s.logout()
		btn1.GetCenter, btn2.GetCenter = CENTER, nil
	end

	-- 12.1b A proc picture in the game's own button fades out when the game hides the button
	do
		local N = "12.1b "
		local s = login({ class = "MAGE", native = true })
		local fofA
		for _, c in ipairs(s.containers) do fofA = fofA or c._slots.sf_mage_fingers_of_frost_A end
		s.fight()
		s.buff("mage_fingers_of_frost", aura(44544, "Fingers of Frost"))
		local copy = fofA and s.ns.AuraEngine.copies[fofA]
		local bar = fofA and fofA.pulsableItem.applicationBar
		local sensor
		for i = s.from + 1, #frames do if rawget(frames[i], "_parent") == bar and frames[i]._OnHide then sensor = frames[i] end end
		expect(copy and sensor and fofA:IsShown() and not copy.frame:IsShown() and copy.on and not copy.blind, N .. "the proc is on: only the game's button shows it")
		s.ns.AuraEngine.tickCopies()
		s.buff("none")
		sensor._OnHide(sensor) -- (the game fires it on the frames in the button it hides)
		local first = copy.frame:IsShown() and copy.frame:GetAlpha()
		advance(0.15) s.ns.AuraEngine.tickCopies()
		local half = copy.frame:GetAlpha()
		advance(0.2) s.ns.AuraEngine.tickCopies()
		expect(first == 1 and half > 0.2 and half < 0.8 and not copy.frame:IsShown(), N .. "it is over: a copy of it fades out (" .. tostring(half) .. ")")
		s.buff("mage_fingers_of_frost", aura(44544, "Fingers of Frost"))
		sensor._OnHide(sensor) sensor._OnShow(sensor)
		expect(not copy.frame:IsShown(), N .. "the proc is back at once: no copy over it")
		expectNoCombatViolations(N .. "no protected call")
		s.logout()
	end

	-- 12.1d A paladin's Seals: one rule, the frame has the icon of the one that is on
	do
		local N = "12.1d "
		local s = login({ class = "PALADIN", native = true, db = { lang = "en", rules = { pal_seal = { enabled = true } } } })
		local btn
		for _, c in ipairs(s.containers) do btn = btn or c._slots.sf_pal_seal_A end
		local icon = btn and btn.pulsableItem.applicationBar.buffIcon
		expect(btn and btn._icon and btn._icon[1] == icon, N .. "the game writes the icon")
		local all = true
		for _, id in ipairs({ 20375, 20287, 21082, 1311656, 20164, 20165, 20166, 407798 }) do all = all and btn._ids[id] == true end
		expect(all, N .. "every Seal is in it")
		expect(btn._sfShine and btn._sfShine.flare:IsShown() and not btn._sfShine.light:IsShown(), N .. "its frame stands still, and flares up only as it comes")
		local dText = btn.pulsableItem.applicationBar.durationText
		expect(btn._timeText[1] == dText and btn._timeText[2].textFormatter.format:sub(1, 4) == "%.0f" and dText._pt[1] == "CENTER" and dText._pt[2] == btn
			and not btn.pulsableItem.applicationBar.durationBg:IsShown(), N .. "the seconds are in the icon, not below the frame")
		expect(btn._swipe and btn._swipe[1]:GetAlpha() == 1, N .. "with the game's cooldown shadow")
		expect(btn._strata == "BACKGROUND" and s.ns.AuraEngine.copies[btn].frame._strata == "BACKGROUND", N .. "its frame is behind the game's own icons")
		local written, given = "crusader", {}
		icon.GetTexture = function() return written end
		icon.SetTexture = function(_, t) given[#given + 1] = t end
		s.ns.Core.applySpecSet("PALADIN", "ret")
		local eff = s.ns.Core.db().rules.pal_seal
		expect(eff.enabled == true and eff.art == nil and eff.color == nil, N .. "a set leaves it alone")
		expect(#given == 0, N .. "we do not write over the game's icon")
		do -- the last 5 seconds: the game's own time bar uncovers the light
			local call, h = btn._sfCall, btn._h
			local function covered(rem) -- how much of the frame the light has left to go, from the bottom: 0 to 1
				local fillTop = call.bar._pt[5] + call.bar._h * rem / 30
				return math.max(0, math.min(1, fillTop / h))
			end
			expect(call and call:IsShown() and btn._time[1] == call.bar and call.mask._pt[1] == "BOTTOM", N .. "the game measures the time for the light")
			expect(covered(30) == 1 and covered(6) == 1 and covered(5.31) == 1 and math.abs(covered(5) - 0.5) < 0.02 and covered(4.69) == 0 and covered(0) == 0,
				N .. "dark until 5 seconds are left, then lit to the end")
			expect(call.mask._h >= h - call.bar._pt[5], N .. "and all of the frame, to the last moment")
			expect(not btn._sfShine.light:IsShown() and btn._timeText[2].textFormatter.format == "%.0fm", N .. "calm until then, and the number has a colour for it")
			local before = btn._time
			s.ns.Core.setRuleOverride("pal_seal", "position", "LEFT")
			expect(btn._time[1] == btn.pulsableItem.applicationBar.durationBar and not call:IsShown(), N .. "as a picture at the side it drains, without the light")
			s.ns.Core.setRuleOverride("pal_seal", "position", nil)
			expect(btn._time[1] == before[1] and call:IsShown(), N .. "and back")
			written, given = "crusader", {}
		end
		local wrap = SpellForeverKeptAuraWrap
		expect(btn._parent._parent == wrap and wrap:GetAlpha() == 1, N .. "it is shown outside a fight too")
		s.ns.Core.db().keptInFight = true s.ns.Core.changed()
		wrap._OnUpdate(wrap, 1)
		expect(wrap:GetAlpha() == 0, N .. "in a fight only, if the player wants that")
		s.fight()
		expect(wrap:GetAlpha() == 1, N .. "a fight starts: it is there at once")
		local camera, indoorsWas = GetCameraZoom, IsIndoors
		GetCameraZoom, IsIndoors = function() return 20 end, function() return true end
		for _ = 1, 100 do SpellForeverView._OnUpdate(SpellForeverView, 0.02) end
		local still = true
		do
			local p = btn
			while p do
				still = still and (rawget(p, "_scale") or 1) == 1
				p = rawget(p, "_parent")
			end
		end
		expect(math.abs(SpellForeverAuraRoot._scale - 1.3) < 0.01 and still and wrap._pt[2] == UIParent and wrap._pt[4] == 0, N .. "under a roof the procs go further out, this one stands still")
		GetCameraZoom, IsIndoors = camera, indoorsWas
		for _ = 1, 100 do SpellForeverView._OnUpdate(SpellForeverView, 0.02) end
		s.buff("pal_seal", aura(20375, "Seal of Command", { icon = 132347 }))
		local copy = s.ns.AuraEngine.copies[btn]
		local copied
		copy.icon.SetTexture = function(_, t) copied = t end
		s.ns.AuraEngine.tickCopies()
		written = "command" s.ns.AuraEngine.tickCopies()
		expect(copied == "command", N .. "another Seal: the fading copy has its icon too")
		local db, bar, sensor = s.ns.Core.db(), btn.pulsableItem.applicationBar, nil
		for i = s.from + 1, #frames do if rawget(frames[i], "_parent") == bar and frames[i]._OnHide then sensor = frames[i] end end
		for _, e in ipairs(s.ns.END_EFFECTS) do
			db.endEffect = e.id
			local w = copy.w
			sensor._OnHide(sensor)
			advance(e.time * 0.5) s.ns.AuraEngine.tickCopies()
			local half = copy.frame:IsShown() and copy.frame:GetAlpha()
			advance(e.time * 0.6) s.ns.AuraEngine.tickCopies()
			expect(half and half > 0 and half < 1 and not copy.frame:IsShown() and copy.frame:GetAlpha() == 1 and math.abs(copy.icon._w - w * 49 / 256) < 0.01
				and not (copy.fx and copy.fx:IsShown()), N .. "it is over: the effect " .. e.id .. ", then nothing is left of it")
			sensor._OnShow(sensor)
		end
		s.peace()
		wrap._OnUpdate(wrap, 0.2)
		local half = wrap:GetAlpha()
		wrap._OnUpdate(wrap, 0.3)
		expect(half > 0.2 and half < 0.8 and wrap:GetAlpha() == 0, N .. "the fight is over: it fades away")
		db.keptInFight = false s.ns.Core.changed()
		expect(wrap:GetAlpha() == 1, N .. "switched off: it shows outside a fight too")
		db.keptInFight = true s.ns.Core.changed()
		s.fight()
		expectNoCombatViolations(N .. "no protected call")
		s.logout()

		s = login({ class = "PALADIN", db = { lang = "en", rules = { pal_seal = { enabled = true } } } })
		s.buff("pal_seal", aura(20375, "Seal of Command", { icon = 132347 }))
		expect(s.active("pal_seal"), N .. "Classic Era: it is shown outside a fight too")
		do
			local f
			for i = s.from + 1, #frames do if rawget(frames[i], "own") == "pal_seal" then f = frames[i] end end
			local function lit(left)
				s.buff("pal_seal", aura(20375, "Seal of Command", { icon = 132347, duration = 30, expirationTime = clock + left }))
				SpellForeverOverlayRoot._OnUpdate(SpellForeverOverlayRoot, 0.01)
				return f:IsShown() and f.call:IsShown()
			end
			expect(lit(17) == false and lit(5.5) == false, N .. "Classic Era: calm with 17 seconds left")
			expect(lit(4.9) == true, N .. "Classic Era: lit for the last 5")
			expect(lit(30) == false, N .. "Classic Era: pressed again, calm again")
			s.buff("pal_seal", aura(20375, "Seal of Command", { icon = 132347 }))
		end
		s.ns.Core.db().keptInFight = true s.ns.Core.changed()
		expect(not s.active("pal_seal"), N .. "Classic Era: in a fight only, if the player wants that")
		s.fight()
		s.buff("pal_seal", aura(20375, "Seal of Command", { icon = 132347 }))
		local first = s.active("pal_seal")
		s.buff("pal_seal", aura(20287, "Seal of Righteousness", { icon = 132325 }))
		local second = s.active("pal_seal")
		expect(first and first.icon == 132347 and second and second.icon == 132325, N .. "Classic Era: the icon of the Seal that is on")
		local mixed = { { rule = {} }, first, { rule = {} } }
		expect(#s.ns.Parser.procsOf(mixed) == 2 and #s.ns.Parser.procsOf({ first }) == 0, N .. "it is no proc: not in the strip, nor at the cursor")
		s.logout()

		s = login({ class = "PALADIN" })
		s.buff("pal_seal", aura(20375, "Seal of Command"))
		expect(not s.active("pal_seal"), N .. "off until it is ticked")
		s.logout()
	end

	-- 12.1g The button of the Seal that is on, for its last 5 seconds
	do
		local N = "12.1g "
		local C1, C2 = btn1.GetCenter, btn2.GetCenter
		btn1.GetCenter = function() return 100, 50 end
		btn2.GetCenter = function() return 200, 50 end
		local NAMES = { [20375] = "Seal of Command", [20915] = "Seal of Command", [20287] = "Seal of Righteousness", [20154] = "Seal of Righteousness" }
		local function paladin(native, enabled)
			return login({ class = "PALADIN", native = native, names = NAMES, bars = { [1] = 20375, [2] = 20287 },
				db = { lang = "en", rules = { pal_seal = { enabled = enabled } } } })
		end
		local function seal(s, id, left)
			s.buff("pal_seal", aura(id, NAMES[id], { duration = 30, expirationTime = clock + left }))
		end
		-- what the game's time bar uncovers of the lit buttons, `left` seconds before the end: { [x] = 0 to 1 }
		local function uncovered(s, left)
			local at = {}
			for i = s.from + 1, #frames do
				local f = frames[i]
				local bar = rawget(f, "_againBar")
				if bar and f:IsVisible() and f:GetEffectiveAlpha() > 0.05 and f._pt then
					local edge = bar._pt[5] + bar._h * left / 30 + f._againMask._pt[5]
					local low, high = f._pt[5] - f._h * 0.62, f._pt[5] + f._h * 0.62 -- (the light is wider than the button)
					local open = math.max(0, math.min(1, (high - edge) / (high - low)))
					if edge + f._againMask._h < high then open = -1 end -- (the mask is too short)
					at[f._pt[4]] = open
				end
			end
			return at
		end

		local s = paladin(true, true)
		local slots
		for _, c in ipairs(s.containers) do if c._slots.sf_pal_seal_again3_A then slots = c end end
		local command = slots and slots._slots.sf_pal_seal_again3_A
		expect(command and command._ids[20375] and command._ids[20920] and not command._ids[20287] and slots._enabled.sf_pal_seal_again3_A == true,
			N .. "each Seal has a slot of its own")
		expect(command._time[1] == command._sfAgainBar, N .. "the game measures its time")
		for _, fight in ipairs({ false, true }) do
			local when = fight and " in a fight" or " outside a fight"
			if fight then s.fight() end
			seal(s, 20375, 30)
			local function at(left) return uncovered(s, left) end
			expect(at(30)[100] == 0 and at(5.3)[100] == 0, N .. "dark while there is time," .. when)
			expect(at(4.7)[100] == 1 and at(0.01)[100] == 1, N .. "lit for the last 5 seconds," .. when)
			expect(at(3)[200] == nil, N .. "the other Seal's button stays dark," .. when)
			seal(s, 20287, 30)
			expect(at(3)[200] == 1 and at(3)[100] == nil and at(20)[200] == 0, N .. "another Seal: its own button," .. when)
			s.buff("none")
			expect(next(at(3)) == nil, N .. "no Seal: nothing," .. when)
		end
		seal(s, 20375, 30)
		btn1.action, btn2.action = 3, 1
		s.send("ACTIONBAR_PAGE_CHANGED") runTimers(1)
		expect(uncovered(s, 3)[200] == 1 and uncovered(s, 3)[100] == nil and uncovered(s, 6)[200] == 0, N .. "it goes with the Seal to another button in a fight")
		expectNoCombatViolations(N .. "no protected call")
		s.peace()
		s.ns.Core.setRuleOverride("pal_seal", "showGlow", false)
		expect(next(uncovered(s, 3)) == nil, N .. "the rule's button glow switched off: no light")
		s.logout()

		-- Every Seal, in every rank: from one to the next, each lights its own button, whatever rank is on the bars
		for _, native in ipairs({ true, false }) do
			local where = native and "Forever: " or "Classic Era: "
			s = paladin(native, true)
			local seals = s.ns.RULE_BY_ID.pal_seal.againSpells
			for _, one in ipairs(seals) do for k = 2, #one do NAMES[one[k]] = one[1] end end
			s.logout()
			s = paladin(native, true)
			local ranks, wrong = 0, {}
			if native then s.fight() end
			for i, one in ipairs(seals) do
				local other = seals[i % #seals + 1]
				s.bars[1], s.bars[2] = one[#one], other[2]
				s.send("ACTIONBAR_PAGE_CHANGED") runTimers(1)
				local function lit(x, id) -- 5 seconds before its end, and not before
					if native then
						seal(s, id, 30)
						local last, early = uncovered(s, 4.7), uncovered(s, 5.3)
						return last[x] == 1 and early[x] == 0 and last[300 - x] == nil
					end
					seal(s, id, 5.3)
					local early = s.lit()
					seal(s, id, 4.7)
					return early == "" and s.lit() == tostring(x)
				end
				for k = 2, #one do
					ranks = ranks + 1
					if not lit(100, one[k]) then wrong[#wrong + 1] = one[1] .. " " .. one[k] end
				end
				if not lit(200, other[2]) then wrong[#wrong + 1] = one[1] .. " to " .. other[1] end
			end
			expect(#seals == 8 and ranks == #s.ns.RULE_BY_ID.pal_seal.spellIds and #wrong == 0,
				N .. where .. ranks .. " ranks of " .. #seals .. " Seals, each lights its own button, and so does the next one (wrong: " .. table.concat(wrong, ", ") .. ")")
			expectNoCombatViolations(N .. where .. "no protected call")
			s.logout()
		end

		s = paladin(true, nil)
		seal(s, 20375, 3)
		expect(next(uncovered(s, 3)) == nil and s.lit() == "", N .. "off until the rule is ticked")
		s.logout()

		s = paladin(false, true)
		seal(s, 20375, 17)
		expect(s.lit() == "", N .. "Classic Era: dark with 17 seconds left")
		clock = clock + 12.1
		runTimers(1)
		expect(s.lit() == "100", N .. "Classic Era: lit at 5, without any event (lit: " .. s.lit() .. ")")
		seal(s, 20375, 30)
		expect(s.lit() == "", N .. "Classic Era: pressed again, dark")
		seal(s, 20287, 4)
		expect(s.lit() == "200", N .. "Classic Era: only the button of the Seal that is on")
		s.buff("none")
		expect(s.lit() == "", N .. "Classic Era: it is over, dark")
		s.logout()
		btn1.GetCenter, btn2.GetCenter = C1, C2
	end

	-- 12.1h The lock of the Seal's key
	do
		local N = "12.1h "
		local NAMES = { [20375] = "Seal of Command", [20915] = "Seal of Command", [20287] = "Seal of Righteousness", [133] = "Fireball" }
		local KEYS = { ACTIONBUTTON1 = { "2" }, ACTIONBUTTON2 = { "3" }, ACTIONBUTTON3 = { "4" }, MULTIACTIONBAR1BUTTON1 = { "E", "SHIFT-E" } }
		local over, page, wraps, casts, sequences, works, held, refuse, hider, mouse, said, secure, speed

		-- The game's /castsequence, by the rules of its own code (CastSequenceManager.lua)
		local function castSequence(text)
			local reset, list = text:match("^/castsequence reset=(%S+)%s+(.*)$")
			local q = sequences[text] or { at = 1 }
			sequences[text] = q
			if held and reset:find(held, 1, true) then q.at = 1 end
			q.ends = clock + tonumber(reset:match("%d+"))
			local spells = {}
			for one in (list .. ","):gmatch("%s*(.-)%s*,") do spells[#spells + 1] = one end
			local spell = spells[q.at]
			if spell == "null" or not works then return end
			casts[#casts + 1] = spell
			for other, o in pairs(sequences) do -- (each sequence that waits for this spell goes on)
				if o.at == 1 and other:match("reset=%S+%s+([^,]+)") == spell then o.at = 2 end
			end
		end
		local look
		local function wait(seconds)
			local frames60 = speed ~= 0 and math.floor(seconds * 60) or 0
			for _ = 1, frames60 do clock = clock + 1 / 60 mouse = mouse + speed look() end
			clock = clock + seconds - frames60 / 60
			for text, q in pairs(sequences) do if q.ends <= clock then sequences[text] = nil end end
			for _, h in pairs(hider) do if h.left and h.left <= clock then h.over() end end
		end
		local function run(code, args, ...)
			local fight, was = inCombat, secure
			secure = true
			inCombat = false -- (the game's restricted code may set attributes and keys in a fight)
			assert(load("local " .. args .. " = ... " .. code, "snippet", "t",
				{ type = type, IsAltKeyDown = IsAltKeyDown, IsShiftKeyDown = IsShiftKeyDown, IsControlKeyDown = IsControlKeyDown }))(...)
			inCombat, secure = fight, was
		end
		-- The game's RegisterAutoHide (SecureHoverDriver.lua): at each frame of the game it looks where the pointer is, and counts only
		-- from the moment it leaves a place where it has been seen before
		look = function()
			for _, h in pairs(hider) do
				if h.ttl and not h.left then
					local on = math.abs(mouse - h.at) <= h.size / 2
					if on then h.seen = true elseif h.seen then h.left = clock + h.ttl end
				end
			end
		end
		local function move(by)
			mouse = mouse + (by or 200)
			look()
		end
		local function makeHider(f)
			local h = { at = 0, size = f._w }
			hider[f] = h
			local shown = false
			h.over = function()
				h.ttl, h.left, h.seen = nil, nil, nil
				if shown then shown = false run(f:GetAttribute("_onhide"), "self", f) end
			end
			f.Show = function() shown = true end
			f.Hide = function()
				if inCombat and not secure then combatCalls[#combatCalls + 1] = "the clock hidden in a fight" end
				h.over()
			end
			f.SetPoint = function(_, _, to) if to == "$cursor" then h.at = mouse end end
			f.IsUnderMouse = function() return shown and math.abs(mouse - h.at) <= h.size / 2 end
			f.RegisterAutoHide = function(_, ttl) h.ttl, h.left, h.seen = ttl, nil, nil end
		end
		-- true: it went to our button. The game's own button casts what is in its slot.
		local function press(key)
			local b = over[key]
			if not b then return false end
			for _, down in ipairs({ true, false }) do run(wraps[b.name], "self,button,down", _G[b.name], "LeftButton", down) end
			castSequence(_G[b.name]:GetAttribute("macrotext"))
			mouse = mouse + speed look() -- (the game's next frame)
			for _, fn in ipairs(_G[b.name]._post or {}) do fn(_G[b.name], "LeftButton", true) fn(_G[b.name], "LeftButton", false) end
			return true
		end
		local function turnPage(to)
			page = to
			for _, f in ipairs(frames) do
				if rawget(f, "_driver") then
					f["@state-page"] = to
					run(f["@_onstate-page"], "self,stateid,newstate", f, "page", to)
				end
			end
		end
		local era
		local function paladin(db, bars)
			over, page, wraps, casts, sequences, works, held, hider, mouse, said = {}, "1", {}, {}, {}, true, nil, {}, 0, {}
			speed = 0
			db.lang = "en"
			db.rules = db.rules or { pal_seal = { enabled = true } }
			local s = login({ class = "PALADIN", names = NAMES, bars = bars or { [1] = 20375, [2] = 20287, [3] = 133, [61] = 20375 }, db = db, before = function()
				MultiBarBottomLeftButton1 = frameStub("MultiBarBottomLeftButton1")
				MultiBarBottomLeftButton1.action = 61
				C_Spell = {
					GetSpellName = function(id) return NAMES[id] end,
					GetSpellSubtext = function(id) return id == 20915 and "Rank 2" or "Rank 1" end,
					GetSpellIDForSpellIdentifier = function(name) return ({ ["Seal of Command"] = 20915, ["Seal of Command(Rank 1)"] = 20375, ["Seal of Righteousness"] = 20287, Fireball = 133 })[name] end,
				}
				GetBindingKey = function(command) return unpack(KEYS[command] or {}) end
				SecureCmdOptionParse = function() return page end
				GetBuildInfo = function() return "1.60.1", "1", "", era or 16001 end
				RegisterAutoHide = function() end
				QueryCastSequence = function(text)
					local q = sequences["/castsequence " .. text]
					return q and not (held and text:find("/" .. held .. "/", 1, true)) and q.at or 1
				end
				UIErrorsFrame = { AddMessage = function(_, text, r, g, b) said[#said + 1] = text said.red = r == 1 and g < 0.2 and b < 0.2 end }
				IsAltKeyDown = function() return held == "alt" end
				IsShiftKeyDown = function() return held == "shift" end
				IsControlKeyDown = function() return held == "ctrl" end
				local function locked() if inCombat then combatCalls[#combatCalls + 1] = "secure call in a fight" error("blocked") end end
				SetOverrideBindingClick = function(owner, _, key, name)
					locked()
					if refuse then error("refused") end
					over[key] = { owner = owner, name = name }
				end
				ClearOverrideBindings = function(owner) locked() for key, b in pairs(over) do if b.owner == owner then over[key] = nil end end end
				SecureHandlerSetFrameRef = function(f, label, ref) locked()
					if not hider[ref] then makeHider(ref) end
					f.HookScript = function(self, _, fn) self._post = { fn } end
					f._refs = f._refs or {}
					f._refs[label] = ref
					f.GetFrameRef = function(_, l) return f._refs[l] end
				end
				SecureHandlerWrapScript = function(f, _, _, code) locked() wraps[f._name] = code _G[f._name] = f end
				UnregisterStateDriver = function(f) locked() f._driver = nil end
				RegisterStateDriver = function(f, _, _)
					locked()
					f._driver = true
					f.ClearBindings = function(self) for key, b in pairs(over) do if b.owner == self then over[key] = nil end end end
					f.SetBindingClick = function(self, _, key, name) over[key] = { owner = self, name = name } end
				end
			end })
			return s
		end
		local function count() local n = #casts casts = {} return n end

		-- the settings of the first one: kept, but a lock without a key to hold gets one
		local s = paladin({ sealLock = true, sealLockKey = "NONE", sealAgain = 5 })
		expect(over["E"] and s.ns.Core.db().sealLockKey == "ALT", N .. "saved with no key to hold: Alt")
		s.logout()

		-- every Seal in every rank, on a key: locked for its own time
		do
			local tested, wrong = 0, ""
			for _, one in ipairs({ { "Seal of Righteousness", 20154, 21084, 20287, 20293 }, { "Seal of the Crusader", 21082, 20162, 20308 },
				{ "Seal of Command", 20375, 20920 }, { "Seal of Fury", 20163, 20423, 1311649, 1311656 }, { "Seal of Justice", 20164 },
				{ "Seal of Light", 20165, 20349 }, { "Seal of Wisdom", 20166, 20357 } }) do
				for i = 2, #one do
					local id = one[i]
					NAMES[id] = NAMES[id] or one[1]
					s = paladin({ sealLock = true }, { [1] = id })
					C_Spell.GetSpellIDForSpellIdentifier = function() return id end
					s.ns.KeyLock.sync({}) s.ns.KeyLock.sync(s.ns.Core.db())
					s.fight()
					local again
					local had = press("2") move()
					for n = 1, 60 do wait(0.5) press("2") if #casts > 1 and not again then again = n * 0.5 end end
					tested = tested + 1
					if not (had and casts[1] == one[1] and again and again >= 25 and again <= 26) then wrong = wrong .. " " .. one[1] .. " " .. id .. ":" .. tostring(again) end
					s.peace() s.logout()
				end
			end
			expect(wrong == "" and tested == 18, N .. "every Seal is locked by its key until 5 seconds are left (" .. tested .. wrong .. ")")
		end

		s = paladin({ sealLock = true })
		s.ns.Core.setRuleOverride("pal_seal", "enabled", false)
		expect(next(over) == nil, N .. "Active Seal off: no lock either")
		s.ns.Core.setRuleOverride("pal_seal", "enabled", true)
		expect(over["E"] ~= nil, N .. "and on again: it is back")
		s.logout()

		s = paladin({})
		expect(next(over) == nil, N .. "off until it is ticked: no key is touched")
		s.logout()

		s = paladin({ sealLock = true })
		expect(over["2"] and over["3"] and over["E"] and over["SHIFT-E"] and not over["4"], N .. "every key of a Seal has it, and no other spell's")
		expect(s.ns.KeyLock.keys() == "2, 3, E, sE" or s.ns.KeyLock.keys():find("2, 3, E", 1, true) == 1, N .. "the window can name them (" .. s.ns.KeyLock.keys() .. ")")
		s.fight()
		press("E")
		expect(casts[1] == "Seal of Command(Rank 1)" and count() == 1, N .. "the rank that is on the button is cast")
		-- the player's report: pressed without a break, the key never came back
		local opened
		for i = 1, 70 do
			wait(0.5) move() press(i % 2 == 0 and "E" or "2")
			if #casts > 0 and not opened then opened = i * 0.5 end
		end
		expect(opened and opened >= 25 and opened <= 26 and count() == 1, N .. "pressed all the time: nothing until 5 seconds are left, then it casts (" .. tostring(opened) .. ")")
		-- The user's screenshot, "The lock is late": the pointer is on the move at the press
		for _, by in ipairs({ 1, 5, 11, 40, 59 }) do
			wait(40) casts, speed = {}, by
			press("E")
			opened = nil
			for i = 1, 60 do wait(0.5) press("E") if #casts > 1 and not opened then opened = i * 0.5 end end
			expect(opened and opened >= 25 and opened <= 26, N .. "the mouse moves " .. by .. " points a frame at the press: open in time all the same (" .. tostring(opened) .. ")")
		end
		speed = 0 casts = {}
		expect(said.red and #said > 5 and #said < 150 and said[1]:find("Your Seal is on: press in 2%d s %(now: hold Alt%)"), N .. "a press that did nothing says why, not at every press (" .. #said .. ")")
		wait(40) casts = {} press("E") move() wait(24) press("E")
		expect(count() == 1, N .. "one press late in its time: still locked")
		wait(1.1) press("E")
		expect(count() == 1, N .. "and open right after, whatever that press did")
		move()
		held = "alt" press("E") held = nil
		expect(count() == 1, N .. "locked, but with Alt held it casts")
		wait(40) works = false press("E") move() press("E") works = true
		press("E")
		expect(count() == 1, N .. "a cast that failed locks nothing")
		wait(40) press("E")
		for _ = 1, 6 do wait(1) press("E") end
		expect(count() == 1, N .. "the mouse stands still: locked at first")
		wait(1) press("E")
		expect(count() == 1, N .. "but it is never dead: a few presses more and it casts")
		move()
		press("3")
		expect(casts[1] == "Seal of Righteousness" and count() == 1, N .. "another Seal is free at once")
		press("3") move() press("E")
		expect(casts[1] == "Seal of Command(Rank 1)" and count() == 1, N .. "and the first one after it")
		for i = 1, 40 do wait(1.5) move() press(i % 2 == 0 and "E" or "3") end
		expect(count() == 40, N .. "to and fro between two Seals: each press casts")
		wait(40) casts = {}
		turnPage("2")
		expect(not press("2") and not press("3") and press("E"), N .. "another page in a fight: the keys of that bar are the game's again")
		turnPage("1")
		expect(over["2"] ~= nil and over["3"] ~= nil, N .. "and the page is back: ours")
		s.ns.Core.db().sealLock = false s.ns.Core.changed()
		expect(over["E"] ~= nil, N .. "switched off in a fight: nothing is done yet")
		s.peace()
		expect(next(over) == nil, N .. "but right after it")
		expectNoCombatViolations(N .. "no protected call")

		local db = s.ns.Core.db()
		db.sealLock, db.sealAgain, db.sealLockKey, db.sealLockWarn = true, 10, "SHIFT", false s.ns.Core.changed()
		expect(over["E"] and not over["SHIFT-E"], N .. "a key with the held one in it stays the game's")
		expect(s.ns.RULE_BY_ID.pal_seal.pressAgain == 10 and s.ns.RULE_BY_ID.pal_seal.againRules[1].pressAgain == 10, N .. "the light comes at the same moment as the key")
		sequences, casts, said = {}, {}, {}
		s.fight()
		press("E") move()
		opened = nil
		for i = 1, 60 do wait(0.5) press("E") if #casts > 1 and not opened then opened = i * 0.5 end end
		expect(opened and opened >= 20 and opened <= 21, N .. "10 seconds before the end, if chosen (" .. tostring(opened) .. ")")
		expect(#said == 0, N .. "no word, if not wanted")
		wait(40) casts = {}
		press("E") move() held = "alt" press("E") held = "shift" press("E") held = nil
		expect(count() == 2, N .. "and the key to hold")
		s.peace()
		wait(2) s.buff("none")
		press("E")
		expect(count() == 1, N .. "out of a fight the Seal is gone: open at once")
		s.bars[61] = 133
		s.send("ACTIONBAR_SLOT_CHANGED") runTimers()
		expect(not over["E"] and over["2"], N .. "the Seal is taken from the button: its key is the game's")

		-- the rows under the Active Seal
		s.ns.UI.openTab(1)
		local row, count
		for i = s.from + 1, #frames do
			if rawget(frames[i], "lock") then row = frames[i] end
			if rawget(frames[i], "seal") then count = frames[i] end
		end
		expect(row and count and row:IsShown() and row.title._text == "Lock the key while the Seal is on" and row._pt[5] < count._pt[5], N .. "its settings are under the countdown's")
		expect(row.artBtn._text == "Opens: last 10 s" and row.posBtn._text == "Shift" and row.sndBtn._text == "Warn: off", N .. "with the time, the key and the warning")
		row.artBtn._OnClick(row.artBtn) row.posBtn._OnClick(row.posBtn) row.sndBtn._OnClick(row.sndBtn)
		expect(db.sealAgain == 3 and db.sealLockKey == "CTRL" and db.sealLockWarn == true, N .. "a click changes them")
		row.chk.GetChecked = function() return false end
		row.chk._OnClick(row.chk)
		expect(db.sealLock == false and next(over) == nil, N .. "unticked: the keys are the game's")

		s.logout()

		refuse = true
		s = paladin({ sealLock = true })
		expect(next(over) == nil and s.ns.KeyLock.error ~= nil and s.ns.KeyLock.keys() == "", N .. "it cannot be set up: every key casts as before")
		refuse = nil
		s.logout()

		-- something is wrong with it on this client: the game never tries to cast
		s = paladin({ sealLock = true })
		works = false
		C_LossOfControl = { GetActiveLossOfControlDataCount = function() return 1 end }
		for _ = 1, 20 do wait(0.5) move() press("E") end
		expect(not s.ns.KeyLock.broken and over["E"], N .. "a long stun, and the key pressed all the time: the lock stays")
		C_LossOfControl = nil
		HasFullControl = function() return false end
		for _ = 1, 20 do wait(0.5) move() press("E") end
		expect(not s.ns.KeyLock.broken and over["E"], N .. "feared: the same")
		HasFullControl = nil
		C_Spell.IsSpellUsable = function() return false, true end
		for _ = 1, 20 do wait(0.5) move() press("E") end
		expect(not s.ns.KeyLock.broken and over["E"], N .. "no mana: the same")
		C_Spell.IsSpellUsable = nil
		for _ = 1, 12 do wait(1) move() press("E") end
		expect(s.ns.KeyLock.broken and next(over) == nil and said[#said]:find("it is off"), N .. "it never casts: the lock takes itself away and says so")
		s.logout()

		era = 11509
		s = paladin({ sealLock = true })
		expect(next(over) == nil and not s.ns.KeyLock.supported(), N .. "Classic Era: a Judgement uses the Seal up, no lock there")
		era = nil
		s.logout()

		NAMES[20375] = nil
		s = paladin({ sealLock = true })
		expect(not over["E"] and select(2, s.ns.KeyLock.keys()) == 3 and over["3"], N .. "a Seal the game does not know by name: its keys are left alone")
		s.logout()
	end

	-- 12.1i The countdown on the button of the Seal that is on
	do
		local N = "12.1i "
		local C1, C2 = btn1.GetCenter, btn2.GetCenter
		btn1.GetCenter = function() return 100, 50 end
		btn2.GetCenter = function() return 200, 50 end
		local NAMES = { [20375] = "Seal of Command", [20915] = "Seal of Command", [20287] = "Seal of Righteousness", [133] = "Fireball" }
		local numbers
		local function paladin(native, db, class)
			db.lang = "en"
			return login({ class = class or "PALADIN", native = native, names = NAMES, bars = { [1] = 20375, [2] = 20287, [3] = 133 }, db = db, before = function()
				GetCVarBool = function(name) return name == "countdownForCooldowns" and numbers end
				local make = CreateFrame
				CreateFrame = function(kind, ...)
					local f = make(kind, ...)
					if kind == "Cooldown" then
						f.SetCooldown = function(self, start, length) self._cd = { start, length } end
						f.SetHideCountdownNumbers = function(self, hide) self._noNumber = hide end
					end
					return f
				end
			end })
		end
		local s
		local function pass(seconds) -- (the frames' OnUpdate runs too)
			clock = clock + seconds
			for i = s.from + 1, #frames do
				local f = frames[i]
				if rawget(f, "_OnUpdate") and f._OnUpdate and f:IsShown() then f._OnUpdate(f, 0.2) end
			end
		end
		-- "x:seconds left" of each number that shows
		local function shown()
			local out = {}
			for _, cd in ipairs(s.ns.Glow.countdowns()) do
				local left = cd._cd[1] + cd._cd[2] - clock
				if cd:IsShown() and left > 0 then out[#out + 1] = string.format("%d:%.0f", cd._pt[4], left) end
			end
			table.sort(out)
			return table.concat(out, " ")
		end
		local function cast(id) s.send("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id) end
		local function ON() return { pal_seal = { enabled = true } } end

		numbers = true
		s = paladin(true, { rules = ON() })
		expect(shown() == "", N .. "no Seal: no number")
		s.fight()
		cast(133)
		expect(shown() == "", N .. "another spell: none")
		cast(20375)
		expect(shown() == "100:25", N .. "cast in a fight: 25 seconds to the moment to press again (" .. shown() .. ")")
		expect(s.ns.Glow.countdowns()[1]._noNumber == false, N .. "with the game's number")
		pass(10)
		expect(shown() == "100:15", N .. "it runs")
		s.send("UNIT_SPELLCAST_FAILED", "player", "guid", 20375)
		expect(shown() == "100:15", N .. "a cast that fails changes nothing")
		cast(20375)
		expect(shown() == "100:25", N .. "cast again: from the start")
		cast(20287)
		expect(shown() == "200:25", N .. "another Seal: its button, and only that")
		btn1.action, btn2.action = 2, 3
		s.send("ACTIONBAR_PAGE_CHANGED") runTimers(1) pass(1)
		expect(shown():find("^100:2%d$"), N .. "the bar has another page: it goes with the Seal (" .. shown() .. ")")
		btn2.action = 2
		s.send("ACTIONBAR_PAGE_CHANGED") runTimers(1) pass(1)
		expect(shown():find("^100:2%d 200:2%d$"), N .. "on two buttons: on both (" .. shown() .. ")")
		pass(26)
		expect(shown() == "" and #s.ns.Glow.countdowns() == 0, N .. "time to press: the number is gone")
		cast(20287)
		s.send("PLAYER_DEAD")
		expect(shown() == "", N .. "dead: none")
		expectNoCombatViolations(N .. "no protected call")
		s.peace()

		-- outside a fight the buff itself is read
		s.buff("pal_seal", aura(20287, NAMES[20287], { duration = 30, expirationTime = clock + 12 }))
		expect(shown() == "100:7 200:7", N .. "a Seal that was on before: what is left of it (" .. shown() .. ")")
		s.buff("none")
		expect(shown() == "", N .. "taken off: none")

		-- the row under the Active Seal
		local db = s.ns.Core.db()
		cast(20287)
		s.ns.UI.openTab(1)
		local row, seal
		for i = s.from + 1, #frames do
			local f = frames[i]
			if rawget(f, "seal") then row = f end
			if rawget(f, "ruleId") == "pal_seal" and rawget(f, "artBtn") and f:IsShown() then seal = f end
		end
		expect(row and seal and row:IsShown() and row.title._text == "Countdown on the Seal's button" and row._pt[5] < seal._pt[5], N .. "its settings are right under the Active Seal")
		expect(row.artBtn._text == "5 s before the end" and not row.posBtn:IsShown() and not row.sndBtn:IsShown() and seal.posBtn:IsShown(), N .. "with the time")
		row.artBtn._OnClick(row.artBtn)
		expect(db.sealAgain == 10 and shown() == "100:20 200:20" and s.ns.RULE_BY_ID.pal_seal.pressAgain == 10, N .. "10 seconds before the end: number and light (" .. shown() .. ")")
		local lock
		for i = s.from + 1, #frames do if rawget(frames[i], "lock") then lock = frames[i] end end
		expect(lock == nil, N .. "a client that cannot lock the key is not offered it")
		row.artBtn._OnClick(row.artBtn)
		expect(db.sealAgain == 3 and shown() == "100:27 200:27", N .. "then 3")
		row.chk.GetChecked = function() return false end
		row.chk._OnClick(row.chk)
		expect(db.sealCountdown == false and shown() == "", N .. "unticked: no number")
		row.chk.GetChecked = function() return true end
		row.chk._OnClick(row.chk)
		s.ns.Core.setRuleOverride("pal_seal", "enabled", false)
		expect(shown() == "", N .. "Active Seal off: none either")
		s.logout()

		numbers = false
		s = paladin(false, { rules = ON() })
		cast(20375)
		expect(shown() == "100:25" and s.ns.Glow.countdowns()[1]._noNumber == true, N .. "Classic Era; the game's option for numbers off: only the shadow")
		s.buff("none")
		expect(shown() == "100:25", N .. "the buff comes a moment after the cast: the number waits for it")
		s.buff("pal_seal", aura(20375, NAMES[20375], { duration = 30, expirationTime = clock + 30 }))
		clock = clock + 0.4
		s.buff("none")
		expect(shown() == "", N .. "Classic Era: a Judgement right after it uses the Seal up, and the number is gone at once")
		s.logout()
		s.logout()

		-- a Judgement and the Seal
		numbers = true
		local function on(id) s.buff("pal_seal", aura(id, NAMES[id], { duration = 30, expirationTime = clock + 30 })) end
		for _, build in ipairs({ 11509, 16001 }) do
			local era = build == 11509
			local where = era and "Classic Era: " or "WoW Forever: "
			s = paladin(false, { rules = ON() })
			GetBuildInfo = function() return "", "", "", build end
			s.fight()
			cast(20375) on(20375)
			clock = clock + 0.3
			s.send("UNIT_SPELLCAST_FAILED", "player", "guid", 20271)
			expect(shown() == "100:25" and s.lit() == "", N .. where .. "a Judgement that fails changes nothing")
			cast(20271)
			if era then
				expect(shown() == "" and s.lit() == "100", N .. where .. "right after the Seal: no number, its button lights up (" .. s.lit() .. ")")
				s.send("UNIT_AURA", "player")
				expect(shown() == "" and s.lit() == "100", N .. where .. "also while the used buff is still in the list")
				s.buff("none")
				clock = clock + 20 s.ns.Core.evaluate()
				expect(s.lit() == "100", N .. where .. "it stays lit while no Seal is on")
				cast(20287) on(20287)
				expect(s.lit() == "" and shown() == "200:25", N .. where .. "another Seal puts it out")
				clock = clock + 5 s.buff("none") cast(20271)
				expect(s.lit() == "200", N .. where .. "the buff goes a moment before the cast is told")
				s.send("PLAYER_DEAD")
				expect(s.lit() == "", N .. where .. "dead: out")
				cast(20375) on(20375) cast(20271) s.buff("none")
				expect(s.lit() == "100", N .. where .. "and again")
				s.ns.Core.setRuleOverride("pal_seal", "enabled", false)
				expect(s.lit() == "", N .. where .. "Active Seal off: no light")
				s.ns.Core.setRuleOverride("pal_seal", "enabled", true)
				s.peace()
				expect(s.lit() == "", N .. where .. "the end of the fight: out")
				cast(20271) s.fight()
				expect(s.lit() == "", N .. where .. "a Judgement without a Seal: nothing")
				s.buff("none") clock = clock + 9
				cast(20375) on(20375) clock = clock + 3 s.buff("none")
				expect(s.lit() == "", N .. where .. "a Seal that is taken off without a Judgement: nothing")
			else
				expect(shown() == "100:25" and s.lit() == "", N .. where .. "the Seal stays, and so does the number")
			end
			expectNoCombatViolations(N .. where .. "no protected call")
			s.peace() fakeBuffs = {}
			s.logout()
		end

		s = paladin(false, { rules = ON() }, "WARRIOR")
		cast(20375)
		expect(shown() == "", N .. "no paladin: nothing")
		s.logout()
		btn1.GetCenter, btn2.GetCenter = C1, C2
	end

	-- 12.1j The countdown on a warrior's shout, a rogue's Slice and Dice and a shaman's totems
	do
		local N = "12.1j "
		local was = { C1 = btn1.GetCenter, C2 = btn2.GetCenter, C3 = btn3.GetCenter }
		local WAS = { "GetTotemInfo", "IsPlayerSpell", "GetBuildInfo", "GetComboPoints", "GetCVarBool", "CreateFrame", "C_Secrets", "issecretvalue", "C_Traits", "C_ClassTalents" }
		for _, k in ipairs(WAS) do was[k] = _G[k] end
		btn1.GetCenter = function() return 100, 50 end
		btn2.GetCenter = function() return 200, 50 end
		btn3.GetCenter = function() return 300, 50 end
		local NAMES = { [11551] = "Battle Shout", [6673] = "Battle Shout", [6774] = "Slice and Dice", [2098] = "Eviscerate", [8075] = "Strength of Earth Totem",
			[8071] = "Stoneskin Totem", [10438] = "Searing Totem", [2484] = "Earthbind Totem", [133] = "Fireball" }
		local totems, points, talent, build, hidden
		local traits = {} -- [talent] = rank; nil: the client has no such list
		local s
		local function player(class, bars, db)
			totems, points, talent = {}, 0, false
			traits = {}
			db = db or {}
			db.lang = "en"
			s = login({ class = class, names = NAMES, bars = bars, db = db, before = function()
				GetBuildInfo = function() return "", "", "", build end
				GetCVarBool = function() return true end
				C_Secrets = { ShouldAurasBeSecret = function() return hidden and inCombat end }
				GetComboPoints = function() return points end
				IsPlayerSpell = function(id) return id == 14165 and talent end
				C_ClassTalents = { GetActiveConfigID = function() return 7 end }
				C_Traits = {
					GetConfigInfo = function() return traits and { treeIDs = { 1 } } end,
					GetTreeNodes = function() return { 14165, 16086 } end,
					GetNodeInfo = function(_, node) local r = traits[node] or 0 return { activeRank = r, activeEntry = r > 0 and { entryID = node, rank = r } or nil } end,
					GetEntryInfo = function(_, entry) return { definitionID = entry } end,
					GetDefinitionInfo = function(def) return { spellID = def } end,
				}
				GetTotemInfo = function(slot)
					if hidden and inCombat then return SECRET_TOKEN, SECRET_STR, SECRET_NUM, SECRET_NUM, SECRET_NUM, SECRET_NUM, SECRET_NUM end
					local t = totems[slot]
					if t then return true, t.name, t.start, t.long, t.icon, 1, t.id end
					return true, "", 0, 0, 0
				end
				local make = CreateFrame
				CreateFrame = function(kind, ...)
					local f = make(kind, ...)
					if kind == "Cooldown" then f.SetCooldown = function(self, start, length) self._cd = { start, length } end end
					return f
				end
			end })
		end
		local function shown()
			local out = {}
			for _, cd in ipairs(s.ns.Glow.countdowns()) do
				local left = cd._cd[1] + cd._cd[2] - clock
				if cd:IsShown() and left > 0 then out[#out + 1] = string.format("%d:%.0f", cd._pt[4], left) end
			end
			table.sort(out)
			return table.concat(out, " ")
		end
		local function pass(seconds)
			clock = clock + seconds
			for i = s.from + 1, #frames do
				local f = frames[i]
				if rawget(f, "_OnUpdate") and f._OnUpdate and f:IsShown() then f._OnUpdate(f, 0.2) end
			end
			s.ns.Core.evaluate()
		end
		local function cast(id)
			s.send("UNIT_SPELLCAST_SENT", "player", "", "guid", id)
			points = 0
			s.send("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id)
		end
		local function has(id, long, left) s.buff("none", aura(id, NAMES[id], { duration = long, expirationTime = clock + left })) end

		-- a warrior, WoW Forever: buffs are hidden in a fight
		build, hidden = 16001, true
		player("WARRIOR", { [1] = 11551, [2] = 133 })
		s.fight()
		expect(shown() == "" and s.lit() == "", N .. "no shout: nothing")
		cast(11551)
		expect(shown() == "100:170" and s.lit() == "", N .. "Battle Shout in a fight: to 10 seconds before its end (" .. shown() .. ")")
		pass(169)
		expect(shown() == "100:1" and s.lit() == "", N .. "it runs")
		pass(2)
		expect(shown() == "" and s.lit() == "100", N .. "time to press: the number is gone, the button lights up (" .. s.lit() .. ")")
		cast(11551)
		expect(shown() == "100:170" and s.lit() == "", N .. "cast again: from the start, and dark")
		pass(181)
		expect(shown() == "" and s.lit() == "", N .. "it has run out: dark")
		cast(11551)
		s.send("PLAYER_DEAD")
		expect(shown() == "", N .. "dead: none")
		cast(11551)
		pass(30)
		expect(shown() == "100:140", N .. "hidden buffs do not stop it")
		expectNoCombatViolations(N .. "no protected call")
		s.peace()
		has(11551, 180, 60)
		expect(shown() == "100:50", N .. "after the fight the buff has the last word (" .. shown() .. ")")
		s.buff("none")
		expect(shown() == "", N .. "taken off: none")

		-- its row in the settings
		has(11551, 180, 60)
		local db = s.ns.Core.db()
		s.ns.UI.openTab(1)
		local row
		for i = s.from + 1, #frames do if rawget(frames[i], "keep") then row = frames[i] end end
		expect(row and row:IsShown() and row.title._text == "Countdown: Battle Shout" and row.artBtn._text == "10 s before the end"
			and not (row.posBtn:IsShown() or row.sndBtn:IsShown() or row.tBtn:IsShown()), N .. "its settings: a row with the time")
		row.artBtn._OnClick(row.artBtn)
		expect(db.keepUp.shout.again == 3 and db.sealAgain == 5 and shown() == "100:57", N .. "3 seconds before the end; the Seal keeps its own time (" .. shown() .. ")")
		row.chk.GetChecked = function() return false end
		row.chk._OnClick(row.chk)
		expect(db.keepUp.shout.on == false and shown() == "", N .. "unticked: no number")
		pass(58)
		expect(s.lit() == "", N .. "and no light")
		row.chk.GetChecked = function() return true end
		row.chk._OnClick(row.chk)
		expect(s.lit() == "100", N .. "ticked again: it lights up in the last seconds")
		s.ns.Core.setTestMode(true)
		s.ns.Core.stopPreview()
		db.enabled = false s.ns.Core.changed()
		expect(s.lit() == "" and shown() == "", N .. "the addon off: nothing")
		row._OnEnter(row)
		s.logout()

		-- a rogue
		player("ROGUE", { [1] = 6774, [2] = 2098 })
		s.fight()
		for _, one in ipairs({ { 1, 6 }, { 2, 9 }, { 5, 18 } }) do
			points = one[1]
			cast(6774)
			expect(shown() == "100:" .. one[2], N .. "Slice and Dice with " .. one[1] .. " points: 3 seconds before its end (" .. shown() .. ")")
		end
		targetExists, targetHostile, points = true, true, 5
		s.ns.Core.evaluate()
		expect(s.lit() == "200", N .. "five points while it is up: the other finisher lights up, not this one (" .. s.lit() .. ")")
		pass(19)
		expect(s.lit() == "100 200", N .. "its last seconds: both (" .. s.lit() .. ")")
		for rank, left in ipairs({ 21, 24, 27 }) do
			traits[14165], points = rank, 5
			s.send("TRAIT_CONFIG_UPDATED", 7)
			cast(6774)
			expect(shown() == "100:" .. left, N .. "Improved Slice and Dice, rank " .. rank .. " (" .. shown() .. ")")
		end
		traits[14165] = 1
		s.send("TRAIT_CONFIG_UPDATED", 7)
		s.ns.Core.db().keepUp.slice.again = 10
		points = 1
		cast(6774)
		expect(shown() == "100:7", N .. "a short one keeps most of its countdown (" .. shown() .. ")")
		pass(30)
		points = SECRET_NUM
		cast(6774)
		expect(shown() == "" and #chatErrors == 0, N .. "hidden points: no number rather than a wrong one (" .. shown() .. ", " .. #chatErrors .. " " .. tostring(chatErrors[1]) .. ")")
		s.peace()
		-- read outside a fight: the time it really has is kept for the next one
		s.ns.Core.db().keepUp.slice.again = 3
		points = 5
		cast(6774)
		points = 1
		s.send("UNIT_SPELLCAST_SENT", "player", "", "guid", 6774) -- (a press that the game refuses)
		has(6774, 42, 42)
		expect(shown() == "100:39", N .. "the buff tells another time (" .. shown() .. ")")
		s.fight()
		points = 2
		cast(6774)
		expect(shown() == "100:21", N .. "and the next one goes by it (" .. shown() .. ")")
		traits[14165], points = 2, 5
		s.send("TRAIT_CONFIG_UPDATED", 7)
		cast(6774)
		expect(shown() == "100:24", N .. "other talents: by their rank again (" .. shown() .. ")")
		expectNoCombatViolations(N .. "no protected call")
		s.peace() s.logout()

		-- a shaman
		player("SHAMAN", { [1] = 8075, [2] = 10438, [3] = 8071 })
		s.fight()
		cast(8075)
		cast(10438)
		expect(shown() == "100:295 200:50", N .. "two totems, each with its own time (" .. shown() .. ")")
		s.send("PLAYER_TOTEM_UPDATE", 2)
		expect(shown() == "100:295 200:50", N .. "hidden totems do not stop it")
		pass(51)
		expect(shown() == "100:244" and s.lit() == "200", N .. "Searing Totem ends: only its button lights up (" .. shown() .. ", " .. s.lit() .. ")")
		cast(8071)
		expect(shown() == "300:295", N .. "another earth totem takes the place of the first (" .. shown() .. ")")
		cast(2484)
		expect(shown() == "", N .. "Earthbind too, which has a cooldown of its own")
		cast(8075) cast(36936)
		expect(shown() == "" and s.lit() == "", N .. "Totemic Recall: none")
		cast(8075)
		s.peace()
		clock = clock + 5
		totems[2] = { name = "Strength", start = clock - 5, long = 300, icon = 136023, id = 8075 }
		s.send("PLAYER_TOTEM_UPDATE", 2)
		expect(shown() == "100:290", N .. "outside a fight the totem is read (" .. shown() .. ")")
		totems[2] = nil
		s.send("PLAYER_TOTEM_UPDATE", 2)
		expect(shown() == "", N .. "destroyed: none")
		s.fight() cast(8075) clock = clock + 5
		s.send("PLAYER_TOTEM_UPDATE", 2)
		expect(shown() == "100:290", N .. "destroyed while the game hides it: it goes on")
		s.peace()
		expect(shown() == "", N .. "and stops with the fight")
		s.bars[1] = 8190
		s.send("ACTIONBAR_SLOT_CHANGED", 1) runTimers(1)
		s.fight() cast(8190)
		expect(shown() == "100:15", N .. "Magma Totem (" .. shown() .. ")")
		traits[16086] = 2
		s.send("TRAIT_CONFIG_UPDATED", 7)
		cast(8190)
		expect(shown() == "100:35", N .. "with both ranks of Trial by Fire (" .. shown() .. ")")
		s.bars[1] = 8075
		s.send("ACTIONBAR_SLOT_CHANGED", 1) runTimers(1)
		s.peace()
		cast(8075)
		s.send("PLAYER_TOTEM_UPDATE", 2)
		expect(shown() == "100:295", N .. "the totem comes a moment after the cast: the number waits for it")
		s.send("PLAYER_ENTERING_WORLD", false, false)
		expect(shown() == "", N .. "another zone: the totems stayed behind")
		expectNoCombatViolations(N .. "no protected call")
		s.logout()

		-- Classic Era has other durations: only what the game says
		build, hidden = 11509, false
		player("SHAMAN", { [1] = 8075 })
		s.fight()
		cast(8075)
		expect(shown() == "", N .. "Classic Era: nothing is guessed")
		totems[2] = { name = "Strength", start = clock, long = 120, icon = 136023 }
		s.send("PLAYER_TOTEM_UPDATE", 2)
		expect(shown() == "100:115", N .. "Classic Era: the totem's own time, known by its icon (" .. shown() .. ")")
		s.peace() s.logout()
		player("WARRIOR", { [1] = 11551 })
		s.fight()
		cast(11551)
		has(11551, 120, 120)
		expect(shown() == "100:110", N .. "Classic Era: the shout's own time, in a fight too (" .. shown() .. ")")
		s.peace() s.logout()

		player("MAGE", { [1] = 8075, [2] = 11551 })
		cast(11551) cast(8075)
		expect(shown() == "", N .. "another class: nothing")
		s.logout()
		for _, k in ipairs(WAS) do _G[k] = was[k] end
		btn1.GetCenter, btn2.GetCenter, btn3.GetCenter = was.C1, was.C2, was.C3
	end

	-- 12.1f Crusader: a frame for each weapon's, with its own seconds
	do
		local N = "12.1f "
		local function near(x, y) return math.abs(x - y) <= 1.5 end
		local s = login({ class = "PALADIN", native = true, db = { lang = "en" } })
		local c, slots
		for _, one in ipairs(s.containers) do
			if one._group then expect(c == nil, N .. "one group of its own") c = one end
			if one._slots.sf_all_crusader_A then slots = one end
		end
		local g = c._group
		expect(g.opts.maxFrameCount == 2 and g.filter == "HELPFUL" and g.opts.candidateFilters.includeSpellIDs[20007] and g.opts.candidateFilters.includeSpellIDs[1231124]
			and c._enabled[g.key] == true, N .. "on from the start, up to two at once")
		expect(slots._enabled.sf_all_crusader_A == false and slots._enabled.sf_all_crusader_B == false, N .. "and not a third time in the usual slots")
		local fine = true
		for _, b in ipairs(g.buttons) do
			local bar = b.pulsableItem.applicationBar
			if not (b._timeText and b._swipe and b._icon and b._icon[1] == bar.buffIcon and bar.customTexture._tex == 629198 and b._w == g.buttons[1]._w and b._pt == nil) then fine = false end
		end
		expect(fine, N .. "all its buttons alike: frame, icon and seconds by the game, the place left to the game")
		local w = g.buttons[1]._w
		local first = c._pt[4] + w / 2
		expect(c._pt[1] == "TOPLEFT" and first < -60 and near(first + w + c._gap, -first), N .. "the second one is as far on the other side")
		local db = s.ns.Core.db()
		db.ownPlaces.all_crusader = { x = db.overlayOffsetX + 5, y = 200 } s.ns.Core.changed()
		first = c._pt[4] + w / 2
		expect(near(first, 5) and near(w + c._gap, 62), N .. "put in the middle: side by side")
		db.ownPlaces.all_crusader = nil s.ns.Core.changed()
		s.fight()
		s.ns.Core.setRuleOverride("all_crusader", "enabled", false)
		expect(c._enabled[g.key] == true, N .. "nothing is asked of it in a fight")
		s.peace()
		expect(c._enabled[g.key] == false, N .. "off after it")
		s.ns.Core.setRuleOverride("all_crusader", "enabled", nil)
		s.ns.Core.setRuleOverride("all_crusader", "position", "LEFT")
		expect(c._enabled[g.key] == false and slots._enabled.sf_all_crusader_A == true, N .. "as a picture at the side: one like the others")
		expectNoCombatViolations(N .. "no protected call")
		s.logout()

		-- Classic Era: the addon reads the buffs and draws both
		s = login({ class = "WARRIOR", db = { lang = "en" } })
		local function frame(own)
			for i = s.from + 1, #frames do
				if rawget(frames[i], "own") == own and frames[i]:IsShown() then return frames[i] end
			end
		end
		s.buff("none", aura(20007, "Holy Strength", { expirationTime = clock + 7 }))
		local one = frame("all_crusader")
		expect(one and one.badge.timer._text == "7" and not frame("all_crusader#2"), N .. "one weapon: one frame, its seconds")
		s.buff("none", aura(20007, "Holy Strength", { expirationTime = clock + 7 }), aura(20007, "Holy Strength"))
		local two = frame("all_crusader#2")
		expect(two and frame("all_crusader").badge.timer._text == "7" and two.badge.timer._text == "15" and near(one._pt[4], -two._pt[4]), N .. "both weapons: two frames, each with its own")
		s.buff("none", aura(20007, "Holy Strength"))
		clock = clock + 1
		s.send("UNIT_AURA", "player")
		local left = 0
		for i = s.from + 1, #frames do
			if rawget(frames[i], "own") == "all_crusader#2" and frames[i]:IsShown() and not frames[i].leaving then left = left + 1 end
		end
		expect(left == 0, N .. "one is over: one frame again")
		s.buff("none")
		expect(not s.active("all_crusader"), N .. "it is over")
		s.logout()
	end

	-- 12.1e Vengeance and Reckoning: quiet buffs. Vengeance is a row of runes at the feet, Reckoning small and inside of the others
	do
		local N = "12.1e "
		local textureWas = C_Texture
		C_Texture = { GetAtlasInfo = atlasInfo }
		local s = login({ class = "PALADIN", native = true, db = { lang = "en" } })
		local slots, on = {}, {}
		for _, c in ipairs(s.containers) do
			for key, b in pairs(c._slots) do slots[key], on[key] = b, c._enabled[key] end
		end
		local a, b = slots.sf_pal_vengeance_A, slots.sf_pal_vengeance_B
		local runes = a._sfRunes
		expect(a and b and on.sf_pal_vengeance_A and not on.sf_pal_vengeance_B and a._ids[20050] == true, N .. "Vengeance: one place, nothing at the sides")
		expect(runes and runes:IsShown() and #runes.lit == 5 and runes.lit[5]:IsShown() and a._charges[1] == runes.bar
			and a._charges[2].minApplications == 0 and a._charges[2].maxApplications == 5, N .. "five runes, and the game fills them with the charges")
		expect(runes.dark[5]._atlas == "uf-holypower-rune5" and runes.lit[5]._atlas == "uf-holypower-rune5-active", N .. "by the names the game's own bar uses")
		expect(not a._count and not a._timeText and a.pulsableItem.applicationBar.customTexture._tex == nil and a._strata == "MEDIUM", N .. "no number, no seconds, no picture")
		s.ns.Core.setRuleOverride("pal_vengeance", "position", "BOTH")
		expect(not runes:IsShown() and on.sf_pal_vengeance_A and a.pulsableItem.applicationBar.customTexture._tex ~= nil, N .. "moved to the sides by the player: a picture there")
		s.ns.Core.setRuleOverride("pal_vengeance", "position", nil)
		expect(runes:IsShown(), N .. "and back: the runes")
		expect(slots.sf_pal_unsealed_wrath_A._count == nil, N .. "Unsealed Wrath waits for all three: no number")
		local function near(x, y) return math.abs(x - y) <= 1.5 end
		local loud, top = slots.sf_pal_infusion_of_light_A, slots.sf_pal_reckoning_A
		do
			local x, y = s.ns.Parser.picturePlace(s.ns.Core.db(), "BOTTOM")
			expect(near(a._pt[4], x) and near(a._pt[5], y + 42), N .. "they stand at the feet, on the inner edge of the picture below")
		end
		expect(on.sf_pal_reckoning_A and not on.sf_pal_reckoning_B and top._ids[1326084] and top._count[2].formatter.format == "%.0f/4" and not top._timeText
			and top._pt[3] == "TOP" and top._pt[5] <= 0 and near(top._h, slots.sf_pal_divine_favor_A._h * 0.65), N .. "Reckoning: one over the head, up to 4")
		s.ns.Core.setRuleOverride("pal_reckoning", "position", "BOTH")
		-- (inside of the first one: their frames meet, but the outer 27% of this picture and the inner 26% of that one are empty)
		expect(near(top._w, loud._w * 0.65) and top._pt[1] == "CENTER" and top._pt[3] == "LEFT" and top._pt[4] - top._w * 0.23 > -loud._w * 0.26,
			N .. "moved to the sides: two thirds as big, inside of the first picture")
		s.ns.Core.db().picturePlaces = { LEFT = { x = -86, y = 10 } } s.ns.Core.changed()
		expect(top._pt[4] <= -75 and top._pt[5] == 10, N .. "the pictures put close to the character: not over it")
		s.ns.Core.setRuleOverride("pal_reckoning", "position", nil)
		local db = s.ns.Core.db()
		db.picturePlaces = {} s.ns.Core.changed()
		s.fight()
		s.buff("pal_vengeance", aura(20050, "Vengeance", { applications = 3, duration = 30, expirationTime = clock + 30 }))
		expect(s.lit() == "", N .. "no button lights up")
		expectNoCombatViolations(N .. "no protected call")
		s.peace()
		for _, set in ipairs(s.ns.SPEC_SETS.PALADIN) do
			s.ns.Core.applySpecSet("PALADIN", set.id)
			local rules = s.ns.Core.db().rules
			expect(rules.pal_vengeance.art == "holy_runes" and rules.pal_reckoning.art == "blizz_top_gale", N .. "the set " .. set.id .. " leaves their pictures alone")
		end
		s.logout()

		-- The game's Cooldown Manager names the talent, not the buff: the picture was there twice
		local shows
		local function manager()
			local icon, viewer = frameStub("FakeTrackedBuff"), frameStub("BuffIconCooldownViewer")
			icon.cooldownID, icon.isActive = 1, true
			viewer.itemFramePool = { EnumerateActive = function() local n = 0 return function() n = n + 1 return n == 1 and icon or nil end end }
			BuffIconCooldownViewer, GetCVarBool = viewer, function() return true end
			C_CooldownViewer = { GetCooldownViewerCooldownInfo = function() return shows end }
		end
		for _, case in ipairs({
			{ "pal_vengeance", { spellID = 20049 }, "the talent only" },
			{ "pal_vengeance", { spellID = 20049, linkedSpellIDs = { 20050 } }, "the talent and its buff" },
			{ "pal_reckoning", { spellID = 20177 }, "Reckoning's" },
			{ "pal_infusion_of_light", { spellID = 426065, linkedSpellIDs = { 437063 } }, "one whose talent we do not know" },
		}) do
			shows = case[2]
			s = login({ class = "PALADIN", native = true, db = { lang = "en" }, before = manager,
				names = { [20049] = "Vengeance", [20177] = "Reckoning", [426065] = "Infusion of Light" } })
			s.fight()
			s.ns.Core.evaluate()
			expect(s.active(case[1]) and s.ns.Overlay.getVisibleSlotCount() == 0, N .. "the Cooldown Manager names " .. case[3] .. ": only the game's picture")
			s.logout()
		end

		s = login({ class = "MAGE", native = true, db = { lang = "en" } })
		for _, c in ipairs(s.containers) do for key, x in pairs(c._slots) do slots[key] = x end end
		expect(slots.sf_mage_fingers_of_frost_A._count[2].formatter.format == "%.0f/2", N .. "Fingers of Frost still counts to two")
		s.logout()

		s = login({ class = "PALADIN", db = { lang = "en" } })
		s.fight()
		s.buff("pal_vengeance", aura(20050, "Vengeance", { applications = 3, duration = 30, expirationTime = clock + 30 }))
		local act = s.active("pal_vengeance")
		expect(act and act.stacks == 3 and act.maxStacks == 5 and act.remaining > 29, N .. "without the game's aura buttons: the same")
		local text, own = nil, {}
		for i = s.from + 1, #frames do
			if rawget(frames[i], "_text") == "3/5" then text = true end
			if rawget(frames[i], "slotKey") then own[frames[i].slotKey] = frames[i] end
		end
		expect(own.LEFT_Q1 and not own.LEFT_Q1:IsShown() and not own.LEFT_1:IsShown(), N .. "nothing at the sides")
		expect(#s.ns.Parser.procsOf({ act }) == 0, N .. "nothing to press: not in the strip, nor at the cursor")
		s.buff("pal_vengeance", aura(20055, "Vengeance", { duration = 8, expirationTime = clock + 8 }))
		act = s.active("pal_vengeance")
		expect(act and act.stacks == 0 and act.remaining < 9, N .. "Classic Era's, 8 seconds and no charges")
		s.buff("none")
		expect(not s.active("pal_vengeance"), N .. "it is over")
		s.logout()

		-- drawn by the addon itself (Edit Mode, previews, a client that lets us read the buff)
		s = login({ class = "PALADIN", native = true, db = { lang = "en", rules = { pal_vengeance = { art = "blizz_phoenix", position = "BOTH" } } } })
		expect(s.ns.Core.db().rules.pal_vengeance.art == nil and s.ns.Core.db().rules.pal_vengeance.position == nil, N .. "the old flames go once")
		local rule = s.ns.RULE_BY_ID.pal_vengeance
		local function shown(stacks)
			s.ns.Overlay.render({ { id = rule.id, rule = rule, showOverlay = true, position = "BOTTOM", art = rule.art, color = rule.color,
				stacks = stacks, maxStacks = 5, remaining = 20, duration = 30 } }, s.ns.Core.db(), function() return "4" end)
			for i = s.from + 1, #frames do
				if rawget(frames[i], "own") == "pal_vengeance" and rawget(frames[i], "runes") then return frames[i] end
			end
		end
		local f = shown(3)
		expect(f and f:IsShown() and f.runes:IsShown() and f.runes.bar._high == 5 and f.runes.bar._value == 3 and f.tex._tex == nil and f.buffIcon._tex == nil
			and not f.badge:IsShown(), N .. "three charges: three of five runes, no icon, number or key")
		expect(shown(0).runes.bar._value == 1, N .. "one that has no number yet: one rune")
		s.logout()
		C_Texture = textureWas
	end

	-- 12.1c The pictures and bars grow outward as the camera comes near
	do
		local N = "12.1c "
		local zoom = 20
		GetCameraZoom = function() return zoom end
		local s = login({ class = "MAGE", native = true, db = { lang = "en", overlayOffsetX = 100, overlayOffsetY = -40 } })
		local view, C = SpellForeverView, s.ns.Camera
		local function look(yards)
			zoom = yards
			for _ = 1, 100 do view._OnUpdate(view, 0.02) end
		end
		local function at(k) -- every root in that size, and the middle of the group where it was
			local x, y = view._pt[4] + 100 * k, view._pt[5] - 40 * k
			for _, name in ipairs({ "SpellForeverOverlayRoot", "SpellForeverAuraRoot" }) do
				if math.abs((rawget(_G[name], "_scale") or 1) - k) > 0.001 then return false end
			end
			return math.abs(x - 100) < 0.01 and math.abs(y + 40) < 0.01
		end
		look(20)
		expect(at(1), N .. "far away: as Edit Mode has them")
		s.fight()
		zoom = 6
		view._OnUpdate(view, 0.02)
		local first = SpellForeverAuraRoot._scale
		look(6)
		expect(first > 1 and first < 1.5 and at(1.5), N .. "nearer, in a fight: they grow, not at once, around the middle of the group")
		look(2)
		expect(at(2.2), N .. "very near: only so big that they stay on the screen")
		look(0)
		expect(at(1), N .. "first person: no character to make room for")
		look(6)
		SpellForeverAuraRoot.IsProtected = function() return true end
		look(20)
		expect(at(1.5), N .. "a client that protects one of them: in a fight all stay as they are")
		s.peace()
		look(20)
		expect(at(1), N .. "after the fight they follow again")
		SpellForeverAuraRoot.IsProtected = nil
		look(6)
		s.ns.Core.setEditMode(true)
		expect(at(1), N .. "Edit Mode: at once where their boxes are")
		look(6)
		expect(at(1), N .. "and they stay there")
		s.ns.Core.setEditMode(false)
		look(6)
		expect(at(1.5), N .. "closed: with the camera again")
		local indoorsWas, roof = IsIndoors, true
		IsIndoors = function() return roof end
		look(20)
		expect(at(1.3), N .. "under a roof: somewhat further out, however far the camera is said to be")
		look(6)
		expect(at(1.5), N .. "and nearer there: as outside")
		look(0)
		expect(at(1), N .. "first person under a roof: as ever")
		s.ns.Core.db().cameraIndoors = false
		s.ns.Core.changed() look(20)
		expect(at(1), N .. "that switched off: as outside")
		s.ns.Core.db().cameraIndoors, roof = true, false
		look(20)
		expect(at(1), N .. "outside again")
		IsIndoors = indoorsWas
		s.ns.Core.db().cameraFrom = 12
		s.ns.Core.changed() look(6)
		expect(at(2), N .. "a greater distance: they grow sooner")
		local mountedWas, riding = IsMounted, true
		IsMounted = function() return riding end
		local function high(up) return math.abs(view._pt[5] + 40 * (1 - (rawget(SpellForeverAuraRoot, "_scale") or 1)) - up) < 0.01 and math.abs(SpellForeverMiddle._pt[5] - up) < 0.01 end
		look(20)
		expect(high(45), N .. "on a mount: above its body")
		s.ns.Core.setEditMode(true)
		expect(high(0), N .. "Edit Mode on a mount: where the boxes are")
		riding = false
		s.ns.Core.db().mountLift = 60
		s.ns.Camera.preview("mount") s.ns.Core.changed() look(20)
		expect(high(60), N .. "a mount setting changed in Edit Mode: it shows, without a mount")
		advance(5) look(20)
		expect(high(0), N .. "and goes back to its box after a while")
		s.ns.Camera.preview("indoors") s.ns.Core.changed() look(20)
		expect(at(1.3), N .. "the indoor one: as under a roof")
		s.ns.Camera.preview("camera") s.ns.Core.changed() look(6)
		expect(at(2), N .. "the distance: as the camera is now")
		s.ns.Overlay.follow("LEFT", CreateFrame("Frame"))
		expect(at(1) and high(0), N .. "a box is dragged: back at once")
		s.ns.Core.db().mountLift, riding = 45, true
		s.ns.Core.setEditMode(false)
		look(6)
		expect(high(90), N .. "on a mount and near: as much higher as it is bigger")
		s.ns.Core.db().mountLift = 0
		s.ns.Core.changed() look(20)
		expect(high(0), N .. "a lift of 0: it stays")
		s.ns.Core.db().mountLift, riding = 45, false
		look(20)
		expect(high(0) and at(1), N .. "dismounted: back in its place")
		IsMounted = mountedWas
		s.ns.Core.db().cameraFollow = false
		s.ns.Core.changed() look(6)
		expect(at(1), N .. "switched off: always the same size")
		s.logout()
		GetCameraZoom = nil
	end

	-- 12.2 Execute rules where the game hides the target's health: by whether the spell can be cast now
	do
		local can -- [spell ID] = { castable, only the power is missing }
		local function fresh(class, spell, hidden)
			can = {}
			knownSpells = { [spell] = true }
			local s = login({ class = class, native = hidden, before = function()
				C_Spell = { IsSpellUsable = function(id) local c = can[id] or {} return c[1] or false, c[2] or false end }
				UnitHealth = function() if hidden then return SECRET_NUM end return targetHp end
			end })
			targetExists, targetHostile = true, true
			s.send("PLAYER_TARGET_CHANGED")
			s.fight()
			return s
		end
		for _, r in ipairs({ { "WARRIOR", 5308, "war_execute", "Execute" }, { "PALADIN", 24275, "pal_hammer_of_wrath", "Hammer of Wrath" } }) do
			local s = fresh(r[1], r[2], true)
			expect(not s.active(r[3]), "12.2 " .. r[4] .. ", health hidden: quiet on a healthy target")
			can[r[2]] = { false, true }
			s.send("SPELL_UPDATE_USABLE") runTimers(1)
			expect(not s.active(r[3]), "12.2 " .. r[4] .. ": only too little power is no sign of low health")
			can[r[2]] = { true, false }
			s.send("SPELL_UPDATE_USABLE") runTimers(1)
			expect(s.active(r[3]), "12.2 " .. r[4] .. ": the game lets it be cast, it lights up")
			runTimers(1)
			local before = #timers
			s.send("UNIT_HEALTH", "target")
			expect(#timers == before, "12.2 " .. r[4] .. ": health that cannot be read starts no work")
			can[r[2]] = { false, true }
			s.send("UNIT_HEALTH", "target") runTimers(1)
			expect(not s.active(r[3]), "12.2 " .. r[4] .. ": it goes out with the next change of health, without an event of its own")
			can[r[2]] = { true, false }
			s.send("UNIT_POWER_UPDATE", "player", "RAGE") runTimers(1)
			expect(s.active(r[3]), "12.2 " .. r[4] .. ": and comes back as soon as the power for it is there")
			local spells, had, answer = C_Spell, C_Spell.IsSpellInRange, false
			spells.IsSpellInRange = function(id) if id == r[2] then return answer end end
			local function far()
				s.ns.Core.evaluate()
				for _, act in ipairs(s.ns.Core.activeActivations()) do if act.id == r[3] then return act.far end end
			end
			local out = far()
			answer = true
			local near = far()
			answer = SECRET_NUM
			local hiddenFar = far()
			answer = nil
			expect(out == true and near == false and hiddenFar == false and far() == false, "12.2 " .. r[4] .. ": marked while the target is out of its range, and only then")
			spells.IsSpellInRange = had
			local cool = { isActive = false, isOnGCD = false, duration = SECRET_NUM, startTime = SECRET_NUM }
			spells.GetSpellCooldown = function() return cool end
			local function waits(active, global, event)
				cool.isActive, cool.isOnGCD = active, global
				if event then s.send("SPELL_UPDATE_COOLDOWN") runTimers(1) end
				s.ns.Core.evaluate()
				for _, act in ipairs(s.ns.Core.activeActivations()) do if act.id == r[3] then return act.wait end end
			end
			expect(waits(false, false, true) == nil and waits(true, true, true) == nil, "12.2 " .. r[4] .. ": ready, and only the global cooldown: no countdown")
			expect(waits(true, false, true) == r[2], "12.2 " .. r[4] .. ": its own cooldown is seen though its length is hidden")
			expect(waits(true, SECRET_NUM, false) == r[2] and waits(false, false, false) == nil, "12.2 " .. r[4] .. ": until it is over, without an event")
			spells.GetSpellCooldown = nil
			targetDead = true
			s.send("PLAYER_TARGET_CHANGED")
			expect(not s.active(r[3]), "12.2 " .. r[4] .. ": quiet on a dead target")
			s.logout()
		end
		local s = fresh("WARLOCK", 1120, true)
		can[1120] = { true, false }
		s.send("SPELL_UPDATE_USABLE") runTimers(1)
		expect(not s.active("lock_drain_soul"), "12.2 Drain Soul, health hidden: it can always be cast, so it stays quiet")
		s.logout()
		s = fresh("WARLOCK", 1120, false)
		targetHp = 24
		s.send("UNIT_HEALTH", "target") runTimers(1)
		expect(s.active("lock_drain_soul"), "12.2 Drain Soul, health known (Classic Era): it lights up below 25%")
		s.logout()
	end

	-- 12.3 Overpower: an opening belongs to the target that dodged, and to our own attack
	do
		local can = {}
		knownSpells = { [7384] = true }
		local s = login({ class = "WARRIOR", before = function()
			C_Spell = { IsSpellUsable = function(id) if id ~= 7384 then return false, false end return can[1] or false, can[2] or false end }
		end })
		targetExists, targetHostile = true, true
		s.send("PLAYER_TARGET_CHANGED")
		s.fight()
		local function dodge(castable, noPower)
			can[1], can[2] = castable, noPower
			s.send("UNIT_COMBAT", "target", "DODGE")
			return s.active("war_overpower")
		end
		local a = dodge(true)
		expect(a and a.remaining > 4, "12.3 our attack was dodged: Overpower, with its countdown")
		can[1] = false
		s.send("PLAYER_TARGET_CHANGED")
		expect(not s.active("war_overpower"), "12.3 another target: the opening is gone")
		expect((s.ns.Core.sessionStats().war_overpower or {}).used == 0, "12.3 and it does not count as used")
		expect(not dodge(false), "12.3 Battle Stance, another player's attack was dodged: the game says no, so does the addon")
		expect(dodge(false, true), "12.3 a real opening with too little rage still shows")
		can[2] = false
		s.send("PLAYER_TARGET_CHANGED")
		playerStance = 3
		a = dodge(false)
		expect(a and a.stanceHint == "Battle Stance", "12.3 another stance: the window shows, with the stance to go to")
		s.send("PLAYER_TARGET_CHANGED")
		expect(not s.active("war_overpower"), "12.3 another stance: it ends with the target too")
		s.logout()
	end

	-- [part456.lua

	-- 12.4 to 12.6 The cost of a fight, in calls (not in time)
	do
		local asked, over = 0, {}
		local function mage(db)
			knownSpells = { [11366] = true }
			over = {}
			local s = login({ class = "MAGE", db = db, bars = { [1] = 11366, [2] = 30455, [3] = 133 },
				names = { [11366] = "Pyroblast", [30455] = "Ice Lance", [133] = "Fireball", [48108] = "Hot Streak" }, before = function()
					C_SpellActivationOverlay = { IsSpellOverlayed = function(id) asked = asked + 1 return over[id] == true end }
				end })
			s.fight()
			return s
		end
		local function count(t, k, fn)
			local n, real = 0, t[k]
			t[k] = function(...) n = n + 1 return real(...) end
			fn()
			t[k] = real
			return n
		end

		local s = mage()
		local Core, P = s.ns.Core, s.ns.Parser
		s.buff("mage_hot_streak", aura(48108, "Hot Streak"))
		expect(s.active("mage_hot_streak") and s.ns.Glow.getActiveCount() == 1, "12.4 Hot Streak lights Pyroblast")
		advance(0.6) Core.evaluate()
		expect(count(P, "normName", Core.evaluate) == 0, "12.4 an evaluation with nothing new compares no spell names")
		s.bars[1], s.bars[3] = 133, 11366
		s.send("ACTIONBAR_SLOT_CHANGED") runTimers(1)
		expect(s.lit() == "500" and s.ns.Glow.getMatchingButtonRects(s.ns.RULE_BY_ID.mage_hot_streak, {})[1].btn == btn3, "12.4 Pyroblast moves to another button: the glow goes there after the scan")
		s.buff("mage_hot_streak", aura(48108, "Hot Streak"), aura(1, "My Aura"))
		Core.addCustomRule({ auraInput = "My Aura", glowInput = "Fireball", name = "Mine" })
		expect(s.ns.Glow.getActiveCount() == 2, "12.4 a rule added in the middle of it is matched at once")

		-- 12.5 The game's own highlights
		advance(2) Core.evaluate()
		asked = 0
		for _ = 1, 9 do advance(0.1) Core.evaluate() end
		expect(asked == 0, "12.5 no highlight, no event: the game is not asked 200 times on every evaluation")
		advance(0.2) Core.evaluate()
		local all = asked
		expect(all > 50, "12.5 once a second all spells are asked for, as a safety net")
		local ids, twice = {}, false
		local real = C_SpellActivationOverlay.IsSpellOverlayed
		C_SpellActivationOverlay.IsSpellOverlayed = function(id) if ids[id] then twice = true end ids[id] = true return real(id) end
		advance(1.1) Core.evaluate()
		C_SpellActivationOverlay.IsSpellOverlayed = real
		expect(not twice, "12.5 each of them once")
		fakeBuffs = {}
		s.send("UNIT_AURA", "player")
		over[12043] = true -- Presence of Mind
		s.send("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", SECRET_NUM)
		Core.evaluate()
		expect(s.active("mage_presence_of_mind"), "12.5 a highlight whose event hides the spell shows on the next evaluation")
		advance(0.6) Core.evaluate()
		asked = 0
		advance(0.1) Core.evaluate()
		expect(asked == 1 and s.active("mage_presence_of_mind"), "12.5 one that is lit is asked for on every evaluation, alone")
		over[12043] = nil
		advance(0.1) Core.evaluate()
		expect(not s.active("mage_presence_of_mind"), "12.5 and goes out on the next evaluation")
		expect(count(_G, "IsSpellKnown", Core.evaluate) == 0, "12.5 what is in the spellbook is not asked for again")
		knownSpells = {}
		s.send("SPELLS_CHANGED")
		expect(count(_G, "IsSpellKnown", Core.evaluate) > 0, "12.5 until the spellbook changes")
		s.logout()

		-- A highlight that was there before the addon (a /reload in the middle of it)
		over = { [12043] = true }
		knownSpells = {}
		s = login({ class = "MAGE", before = function()
			C_SpellActivationOverlay = { IsSpellOverlayed = function(id) return id == 12043 end }
		end })
		expect(s.active("mage_presence_of_mind"), "12.5 a highlight from before the login is found")
		s.logout()

		-- 12.6 Work that nothing needs
		s = mage()
		runTimers(1)
		local before = #timers
		s.send("UNIT_POWER_UPDATE", "player", "MANA") s.send("UNIT_POWER_UPDATE", "player", "ENERGY")
		expect(#timers == before, "12.6 a mage's mana starts no evaluation: no rule looks at it")
		s.logout()
		s = login({ class = "ROGUE" })
		s.fight()
		before = #timers
		s.send("UNIT_POWER_UPDATE", "player", "ENERGY")
		expect(#timers == before, "12.6 nor does a rogue's energy")
		GetComboPoints = function() return 5 end
		s.send("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
		expect(#timers == before + 1, "12.6 combo points do")
		runTimers(1)
		expect(s.active("rog_combo_5"), "12.6 and 5 of them light up")
		s.logout()

		s = mage({ lang = "en", combatOnly = true })
		s.peace()
		s.send("SPELL_ACTIVATION_OVERLAY_GLOW_SHOW", 11366)
		fakeBuffs = { aura(48108, "Hot Streak"), aura(777001, "Something New") }
		asked = 0
		expect(count(s.ns.Parser, "evaluateRules", function() s.send("UNIT_AURA", "player") end) == 0 and asked == 0, "12.6 combat only, out of a fight: no rules, no questions to the game")
		expect(#s.ns.Core.activeActivations() == 0, "12.6 and nothing shows")
		local caught = false
		for _, e in ipairs(s.ns.Core.recentAuras()) do caught = caught or e.name == "Something New" end
		expect(caught, "12.6 the Live Buff Catcher still sees new buffs")
		s.send("PLAYER_REGEN_DISABLED")
		expect(s.active("mage_hot_streak"), "12.6 the fight starts: the proc shows on that very event")
		s.logout()
	end

	-- 12.12 Proc statistics when the game starts and stops hiding auras from addons
	do
		local hidden = false
		local s = login({ class = "MAGE", names = { [48108] = "Hot Streak" }, before = function()
			C_Secrets = { ShouldAurasBeSecret = function() return hidden end }
		end })
		local function stat(k) return (s.ns.Core.sessionStats().mage_hot_streak or {})[k] or 0 end
		local function see(...) fakeBuffs = { ... } s.send("UNIT_AURA", "player") end
		local function lock(on) hidden = on s.ns.Core.evaluate() end
		local proc = aura(48108, "Hot Streak")
		see(proc)
		expect(stat("fired") == 1, "12.12 a proc is counted")
		fakeBuffs = { { name = SECRET_STR, spellId = SECRET_NUM } }
		lock(true)
		advance(1) s.ns.Core.evaluate()
		expect(stat("used") == 0 and stat("expired") == 0, "12.12 the game hides auras: the proc did not end")
		fakeBuffs = { proc }
		lock(false)
		expect(s.active("mage_hot_streak") and stat("fired") == 1, "12.12 readable again: it is still the same proc")
		advance(1)
		see()
		expect(stat("used") == 1, "12.12 and its real end counts once")
		see(aura(48108, "Hot Streak"))
		fakeBuffs = {}
		lock(true)
		advance(20) s.ns.Core.evaluate()
		lock(false)
		expect(stat("fired") == 2 and stat("used") == 1 and stat("expired") == 0, "12.12 one that ended out of sight is not guessed at")
		see(aura(48108, "Hot Streak"))
		expect(stat("fired") == 3, "12.12 the next one counts again")
		s.logout()
	end

	-- part456.lua]

	-- [part7_11.lua

	-- 12.7 The icons of the procs: the game's own or our strip, never both
	do
		local viewer, on
		local function cdm()
			local icon = frameStub("FakeTrackedBuff")
			viewer = frameStub("BuffIconCooldownViewer")
			icon.cooldownID, icon.isActive = 1, true
			viewer.itemFramePool = { EnumerateActive = function() local n = 0 return function() n = n + 1 return n == 1 and icon or nil end end }
			BuffIconCooldownViewer, GetCVarBool = viewer, function() return on end
			C_CooldownViewer = { GetCooldownViewerCooldownInfo = function() return { spellID = 44544 } end }
		end
		local s
		local function look() return viewer:GetAlpha(), SpellForeverProcStrip:IsShown(), #s.ns.Core.activeActivations() end
		local function is(alpha, strip, what)
			s.ns.Core.evaluate()
			local a, shown, n = look()
			expect(a == alpha and shown == strip and n == 1, "12.7 " .. what .. " (" .. tostring(a) .. ", " .. tostring(shown) .. ", " .. n .. ")")
		end
		local function choose(v) s.ns.Core.db().procIcons = v s.ns.Core.changed() end
		on = true
		s = login({ class = "MAGE", db = { lang = "en", stripEnabled = true, hideBlizzardCdm = true, cdmNoticeShown = true }, before = cdm })
		expect(s.ns.Core.db().procIcons == "game" and s.ns.Core.db().stripEnabled == nil and s.ns.Core.db().hideBlizzardCdm == nil, "12.7 the two old switches are one choice now")
		is(1, false, "by default the game shows its own icons, and ours are not drawn again")
		s.ns.UI.openTab(4)
		local function said(words)
			for i = #frames, 1, -1 do
				local v = rawget(frames[i], "_text")
				if type(v) == "string" and v:find(words, 1, true) then return true end
			end
			return false
		end
		expect(said("the tracked buffs of the Cooldown Manager"), "12.7 the Display tab says where the game's icons are moved")
		choose("own")
		is(0, true, "our strip: the game's icons are hidden")
		choose("off")
		is(0, false, "off: neither")
		choose("game")
		is(1, false, "the game's again: they are back")
		on = false
		s.ns.Core.changed()
		expect(s.ns.Core.procIcons() == "own" and viewer:GetAlpha() == 1 and said("Cooldown Manager is off"), "12.7 the game's Cooldown Manager is off: our strip takes its place, and the Display tab says why")
		s.logout()
		on = true
		s = login({ class = "MAGE", db = { lang = "en", stripEnabled = false, hideBlizzardCdm = true }, before = cdm })
		is(0, false, "both were off before the update: they stay off")
		s.logout()
		s = login({ class = "MAGE", db = { lang = "en" } })
		expect(s.ns.Core.procIcons() == "own", "12.7 a client without a Cooldown Manager: our strip")
		s.logout()
	end

	-- 12.8 The picture picker loads what can be seen
	do
		local s = login({ class = "MAGE", native = true })
		s.ns.UI.openRuleArtPicker("mage_fingers_of_frost")
		local p = SpellForeverArtPicker
		local function loaded()
			local n, wrong = 0, 0
			for _, c in ipairs(p.allCards) do
				if c.picture._tex then n = n + 1 end
				if (c.picture._tex ~= nil) ~= (c:IsShown() and p:IsShown()) then wrong = wrong + 1 end
			end
			return n, wrong
		end
		local n, wrong = loaded()
		expect(n > 0 and n < #p.allCards / 2 and wrong == 0, "12.8 the picker opens: only the pictures of its tab are loaded (" .. n .. " of " .. #p.allCards .. ")")
		p.tabBtns[#p.tabBtns]._OnClick(p.tabBtns[#p.tabBtns])
		n, wrong = loaded()
		expect(n > 0 and wrong == 0, "12.8 another tab: its pictures come, the others go")
		p:Hide()
		expect(loaded() == 0, "12.8 closed, it holds none")
		s.ns.UI.openRuleArtPicker("mage_fingers_of_frost")
		n, wrong = loaded()
		expect(n > 0 and wrong == 0, "12.8 opened again, they are back")
		p:Hide()
		s.logout()
	end

	-- 12.10 The walk over every frame of the game
	do
		local walks = 0
		local function count() EnumerateFrames = function() walks = walks + 1 return nil end end
		local s = login({ class = "MAGE", bars = { [1] = 11366 }, before = count })
		expect(walks == 0, "12.10 the game's own bars are there: no walk over all frames after login")
		SlashCmdList["SPELLFOREVER"]("scan")
		expect(walks == 1, "12.10 /sf scan still does it")
		s.logout()
		walks = 0
		btn1:Hide() btn2:Hide() btn3:Hide()
		s = login({ class = "MAGE", bars = { [1] = 11366 }, before = count })
		expect(walks == 1, "12.10 the game's bars are hidden (Neuron, ConsolePort): once after login, as before")
		s.logout()
		btn1:Show() btn2:Show() btn3:Show()
		walks = 0
		for _, b in ipairs({ btn1, btn2, btn3 }) do b:Show() b:SetAlpha(0) end
		s = login({ class = "MAGE", bars = { [1] = 11366 }, before = count })
		expect(walks == 1, "12.10 the game's bars are there but see-through: once after login too")
		s.logout()
		for _, b in ipairs({ btn1, btn2, btn3 }) do b._alpha = nil end

		-- A bar addon nobody knows, next to the game's own bars: after /sf scan found it, it is looked for at each login
		local own = frameStub("SomeOddBarThing7")
		own.GetObjectType = function() return "CheckButton" end
		own.IsForbidden = function() return false end
		own.GetSpellId = function() return 11366 end
		own.GetAction = function() return "spell" end
		local function one() EnumerateFrames = function(prev) if prev then return nil end walks = walks + 1 return own end end
		walks = 0
		s = login({ class = "MAGE", bars = { [1] = 11366 }, before = one })
		expect(walks == 0, "12.10 an unknown bar addon next to the game's bars: no walk before /sf scan")
		SlashCmdList["SPELLFOREVER"]("scan")
		local db = s.ns.Core.db()
		expect(walks == 1 and s.ns.Glow.getDiscoveryStats().enum == 1 and db.walkAtLogin == true, "12.10 /sf scan finds its button and remembers that")
		s.logout()
		s = login({ class = "MAGE", bars = { [1] = 11366 }, db = db, before = one })
		expect(walks == 2 and s.ns.Glow.getDiscoveryStats().enum == 1, "12.10 the next login finds it by itself")
		EnumerateFrames = function() return nil end
		SlashCmdList["SPELLFOREVER"]("scan")
		expect(db.walkAtLogin == nil, "12.10 a scan that finds none ends it")
		s.logout()
	end

	-- 12.13 The marching ants are cut out of their sheet where the pictures are: 22 of 48 x 48 in 256 x 256
	for _, native in ipairs({ true, false }) do
		local what = native and " (the game's half)" or " (the Lua glow)"
		local s = login({ class = "DRUID", native = native, names = { [5176] = "Wrath", [16870] = "Clearcasting" }, bars = { [1] = 5176 }, db = { lang = "en", glowStyle = "pixel" } })
		s.buff("dru_omen_of_clarity", aura(16870, "Clearcasting"))
		s.ns.Core.evaluate()
		local ants
		for i = s.from + 1, #frames do ants = ants or rawget(frames[i], "classicAnts") end
		expect(ants ~= nil, "12.13 there is a glow with ants" .. what)
		local flip = ants._flip
		expect(flip and flip.SetFlipBookFrames == 22 and flip.SetFlipBookRows == 5 and flip.SetFlipBookColumns == 5
			and flip.SetFlipBookFrameWidth == 48 and flip.SetFlipBookFrameHeight == 48, "12.13 the flip book has its 22 pictures of 48 x 48" .. what)
		s.logout()
	end

	-- 12.14 The one-time new colors reach every class that has a build set, not only the one that logs in first
	do
		local db = { lang = "en", nativeBlizzDefaultV3 = true, glowStyle = "pulse", activeSpecSet = { MAGE = "frost", ROGUE = "assassination", PRIEST = "gone" }, rules = {} }
		local s = login({ class = "MAGE", db = db })
		local function top(class) -- (of those the set dresses)
			local best
			for _, r in ipairs(s.ns.RULES) do if r.class == class and (not r.build or r.build == db.activeSpecSet[class]) and (not best or (r.priority or 0) > (best.priority or 0)) then best = r end end
			return db.rules[best.id] and db.rules[best.id].color
		end
		local function set(class, id) for _, v in ipairs(s.ns.SPEC_SETS[class]) do if v.id == id then return v end end end
		for class, id in pairs({ MAGE = "frost", ROGUE = "assassination" }) do
			local c, want = top(class), set(class, id).color
			expect(c and c[1] == want[1] and c[2] == want[2] and c[3] == want[3], "12.14 the new colors of " .. class .. "'s build set are on")
		end
		expect(db.glowStyle == set("MAGE", "frost").glowStyle and db.cleanGlowV8 == true, "12.14 the glow is the one of the character that logs in")
		s.logout()
	end

	-- 12.14b A mage whose Frost set had put ice on the Arcane procs: once, they get their own pictures back
	do
		local function saved(active)
			return { lang = "en", nativeBlizzDefaultV3 = true, cleanGlowV8 = true, activeSpecSet = { MAGE = active }, rules = {
				mage_hot_streak = { position = "TOP", art = "blizz_top_rime", sound = "proc", color = { 0.24, 0.88, 1 } },
				mage_fingers_of_frost = { art = "blizz_frost" },
				mage_shatter_frozen = { art = "blizz_top_brainfreeze" },
				mage_clearcasting = { art = "blizz_top_brainfreeze", color = { 0.78, 0.46, 1 } },
				mage_missile_barrage = { art = "blizz_clearcast", color = { 0.11, 0.22, 0.33 } },
			} }
		end
		local db = saved("frost")
		local s = login({ class = "MAGE", db = db })
		local r = db.rules
		expect(r.mage_clearcasting.art == "blizz_top_circle" and r.mage_missile_barrage.art == "blizz_arcane" and r.mage_shatter_frozen.art == "blizz_top_rime"
			and r.mage_fingers_of_frost.art == "blizz_frost" and r.mage_hot_streak.art == "blizz_fire", "12.14b every proc has a picture of its own school again")
		expect(r.mage_hot_streak.position == "TOP" and r.mage_hot_streak.sound == "proc" and r.mage_hot_streak.color[1] == 1 and r.mage_missile_barrage.color[1] == 0.11,
			"12.14b place, sound and a color chosen by hand stay")
		s.logout()
		db = saved(nil)
		s = login({ class = "MAGE", db = db })
		expect(db.rules.mage_clearcasting.art == "blizz_top_brainfreeze" and db.rules.mage_hot_streak.art == "blizz_top_rime", "12.14b pictures chosen by hand stay")
		s.logout()
	end

	-- 12.15 A fight in which the game refuses every call on a glow frame: no error, and the Lua glow takes over
	do
		local CENTER = btn1.GetCenter
		btn1.GetCenter = function() return 100, 50 end
		local s = login({ class = "DRUID", native = true, names = { [5176] = "Wrath", [16870] = "Clearcasting" }, bars = { [1] = 5176 } })
		s.fight()
		s.buff("dru_omen_of_clarity", aura(16870, "Clearcasting"))
		for i = s.from + 1, #frames do
			if rawget(frames[i], "pipFrame") then
				for _, k in ipairs({ "GetParent", "SetAlpha", "SetPoint", "ClearAllPoints", "SetSize", "Show", "Hide", "GetPoint", "IsShown", "SetParent" }) do
					frames[i][k] = function() error("denied") end
				end
			end
		end
		expect((pcall(s.ns.AuraEngine.syncButtonGlows)), "12.15 refused calls: the glows are gone through to the last one")
		s.send("PLAYER_ENTERING_WORLD", false, false)
		runTimers(3)
		expect(#chatErrors == 0 and not s.ns.AuraEngine.handlesGlow("dru_omen_of_clarity"), "12.15 refused calls: no error, and the game's half gives the glow up")
		s.logout()
		btn1.GetCenter = CENTER
	end

	-- 12.16 Dead while the group still fights the boss: our fight is over, but auras stay secret, and as long as they are the
	-- game's aura buttons refuse every call of an addon (Blizzard_AuraContainerFrameProviders.lua, AccessRestrictionFlags)
	do
		local FOF = "mage_fingers_of_frost"
		local A, B = "sf_" .. FOF .. "_A", "sf_" .. FOF .. "_B"
		local secret, refuseNew

		-- Every call on this frame fails while auras are secret
		local function restrict(f, asks)
			local function wrap(fn)
				return function(...)
					if secret then error("Attempt to access forbidden object from code tainted by an AddOn", 2) end
					return fn(...)
				end
			end
			for k, v in pairs(f) do if type(v) == "function" then f[k] = wrap(v) end end
			local mt = getmetatable(f)
			local index = mt.__index
			mt.__index = function(t, k)
				if k == "CanBeAccessedInContext" then return asks and function() return not secret end or nil end
				local v = index(t, k)
				return type(v) == "function" and wrap(v) or v
			end
		end

		-- o.asks: the client can tell whether a button may be touched; o.deep: what hangs on the button refuses too
		local function mage(o)
			return login({ class = "MAGE", native = true, names = { [44544] = "Fingers of Frost", [30455] = "Ice Lance", [5143] = "Arcane Missiles" }, bars = { [1] = 30455 }, before = function()
				C_Secrets.ShouldAurasBeSecret = function() return secret end
				local make, refusing = CreateFrame, {}
				CreateFrame = function(ftype, name, parent, ...)
					if ftype ~= "AuraContainer" then
						if secret and refusing[parent] then error("the parent refuses") end
						local f = make(ftype, name, parent, ...)
						if refusing[parent] then
							refusing[f] = true
							restrict(f, o.asks)
						end
						return f
					end
					if secret and refuseNew then error("not now") end
					local c = make(ftype, name, parent, ...)
					local add = c.AddAuraSlot
					c.AddAuraSlot = function(...)
						local from = #frames
						local b = add(...)
						if o.deep then
							refusing[b.pulsableItem.applicationBar] = true
							for i = from + 1, #frames do -- (the glow frames that were hung on it while it was made)
								local f = frames[i]
								if refusing[rawget(f, "_parent")] and not refusing[f] then
									refusing[f] = true
									restrict(f, o.asks)
								end
							end
							restrict(b.pulsableItem.applicationBar, o.asks)
							for _, k in ipairs({ "durationBar", "customTexture", "ghostTexture", "buffIcon", "durationMask", "durationText", "durationBg" }) do
								restrict(b.pulsableItem.applicationBar[k], o.asks)
							end
							restrict(b.pulsableItem.spentGhost, o.asks)
						end
						restrict(b, o.asks)
						return b
					end
					return c
				end
			end })
		end
		local function events(s, event)
			for i = s.from + 1, #frames do if frames[i]._events and frames[i]._events[event] then return true end end
			return false
		end
		local function applied(s)
			local n, real = { n = 0 }, s.ns.AuraEngine.applySettings
			s.ns.AuraEngine.applySettings = function(...) n.n = n.n + 1 return real(...) end
			return n
		end

		for _, o in ipairs({ { name = "asks the button", asks = true }, { name = "cannot ask, all of it refuses", deep = true } }) do
			local N = "12.16 (" .. o.name .. ") "
			secret, refuseNew = false, false
			local s = mage(o)
			local core, slots = s.ns.Core, s.containers[1]._slots
			expect(s.ns.AuraEngine.handlesGlow(FOF), N .. "before the fight: the glow hangs on the aura button")
			local width = slots[A]._w
			s.send("PLAYER_REGEN_DISABLED")
			inCombat, secret = true, true
			runTimers(1)
			core.db().overlayScale = 1.5
			core.changed()
			local renders, render = 0, s.ns.Overlay.render
			s.ns.Overlay.render = function(...) renders = renders + 1 return render(...) end
			inCombat = false
			s.send("PLAYER_REGEN_ENABLED")
			expect(#chatErrors == 0 and renders > 0, N .. "dead in a boss fight: no error, and the rest of the check is done")
			expect(slots[A]._w == width, N .. "the held button keeps its size")
			runTimers()
			local n = applied(s)
			for _ = 1, 5 do s.send("UNIT_AURA", "player") s.send("SPELL_UPDATE_USABLE") runTimers() end
			expect(n.n == 0, N .. "nothing is tried again and again while it is held")

			core.db().rules[FOF] = { enabled = false }
			expect((pcall(core.changed)), N .. "a setting changed meanwhile: no error")
			expect(s.containers[1]._enabled[A] == false, N .. "a rule switched off goes out at once")
			core.db().rules[FOF] = nil
			s.bars[2] = 5143 -- (a button for a rule that had none: it needs its first glow frame)
			expect((pcall(core.rescanActionBars)), N .. "/sf scan meanwhile: no error, the glows are gone through to the last one")
			core.changed()
			expect(s.containers[1]._enabled[A] == true and slots[A]._w == width, N .. "and on again, its looks still wait")

			secret = false
			s.send("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
			runTimers()
			expect(slots[A]._w == math.floor(118 * 1.5 + 0.5), N .. "the boss fight ends: the size chosen in the fight is there")
			n.n = 0
			for _ = 1, 3 do s.send("UNIT_AURA", "player") runTimers() end
			expect(n.n == 0 and #chatErrors == 0, N .. "once, and without an error")
			s.logout()

			-- Nothing waits from the fight, and the bars change while the buttons are held (a form is lost with death)
			s = mage(o)
			s.send("PLAYER_REGEN_DISABLED")
			inCombat, secret = true, true
			runTimers(1)
			inCombat = false
			s.send("PLAYER_REGEN_ENABLED")
			runTimers()
			s.bars[2] = 5143
			s.send("ACTIONBAR_SLOT_CHANGED", 2)
			runTimers()
			secret = false
			s.send("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
			runTimers()
			expect(s.ns.AuraEngine.handlesGlow("mage_missile_barrage"), N .. "a button that changed meanwhile has its glow")
			secret = true
			s.ns.Core.db().glowEnabled = false
			s.ns.Core.changed()
			local lit = 0
			for i = s.from + 1, #frames do
				local f = frames[i]
				if rawget(f, "pipFrame") and rawget(f, "_shown") and (rawget(f, "_alpha") or 1) > 0 then lit = lit + 1 end
			end
			expect(not s.ns.AuraEngine.handlesGlow(FOF) and (o.deep or lit == 0), N .. "button glows switched off go out at once")
			s.logout()

			-- /reload in that state
			secret = true
			SlashCmdList["SPELLFOREVER"] = nil
			s = mage(o)
			expect(#chatErrors == 0 and SlashCmdList["SPELLFOREVER"] and events(s, "UNIT_AURA") and events(s, "PLAYER_REGEN_ENABLED"), N .. "/reload while dead: the addon starts whole")
			expect(s.ns.AuraEngine.isActive() and s.containers[1]._slots[A]._w == 118, N .. "and its pictures are set up")
			expect(s.containers[1]._enabled[A] == true and s.containers[2]._enabled["sf_mage_shatter_frozen_B"] == false, N .. "only the slots a rule uses are on")
			local function countdowns()
				local n = 0
				for _, side in ipairs({ "_A", "_B" }) do
					local text = s.containers[1]._slots["sf_mage_missile_barrage" .. side].pulsableItem.applicationBar.durationText
					if rawget(text, "_shown") then n = n + 1 end
				end
				return n
			end
			expect(countdowns() == 1, N .. "two pictures have one countdown")
			secret = false
			s.send("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
			runTimers()
			expect(#chatErrors == 0 and s.containers[1]._slots[B]._w == 118 and countdowns() == 1, N .. "readable again: no error")
			s.logout()

			-- The same, and the game makes no new containers in that state
			secret, refuseNew = true, true
			s = mage(o)
			expect(#chatErrors == 0 and not s.ns.AuraEngine.isActive(), N .. "no containers for now: no error")
			secret = false
			s.send("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
			runTimers()
			expect(s.ns.AuraEngine.isActive() and #chatErrors == 0, N .. "they are made when the game lets us")
			s.logout()
		end
	end

	-- 12.11 The strip's countdown is written when it changes, not on every frame
	do
		local s = login({ class = "MAGE" })
		s.fight()
		s.buff("mage_hot_streak", aura(48108, "Hot Streak", { expirationTime = clock + 5 }))
		local timer, writes, colour = nil, 0, nil
		for i = s.from + 1, #frames do
			local f = frames[i]
			if rawget(f, "barFill") and rawget(f, "timer") and f:IsShown() then timer = f.timer end
		end
		timer.SetText = function(self, t) writes, self._text = writes + 1, t end
		timer.SetTextColor = function(_, _, g) writes, colour = writes + 1, g end
		local root = SpellForeverOverlayRoot
		for _ = 1, 20 do advance(0.001) root._OnUpdate(root, 0.001) end
		expect(timer._text == "5.0" and writes == 0, "12.11 20 frames within a tenth of a second: nothing is written")
		advance(0.1) root._OnUpdate(root, 0.1)
		expect(timer._text == "4.9" and writes == 1, "12.11 the next tenth: the text, not the colour")
		advance(3) root._OnUpdate(root, 3)
		expect(timer._text == "1.9" and colour and colour < 0.5, "12.11 nearly over: it turns red")
		s.ns.Core.evaluate()
		expect(timer._text == "1.9" and colour < 0.5, "12.11 and stays so after an evaluation")
		s.buff("mage_hot_streak", aura(48108, "Hot Streak", { expirationTime = clock + 12 }))
		expect(timer._text == "12" and colour == 1, "12.11 a fresh proc in the same tile starts over")
		s.logout()
	end

	-- 12.17 The shield bar: what is left of the absorbs on the player, which WoW Forever only hands on and never tells
	do
		local N = "12.17 "
		local absorb, readable = 0, false
		local function forever()
			C_Secrets = { GetSpellAuraSecrecy = function() return 1 end, ShouldAurasBeSecret = function() return inCombat end }
			UnitGetTotalAbsorbs = function() return readable and absorb or secretNumber(absorb) end
			UnitName = function() return "Sabri" end
		end
		local function character(class, db)
			absorb = 0
			return login({ class = class, native = true, db = db, before = forever })
		end
		local function plain(v) return secretNumbers[v] or v end
		-- What the player sees: "left/full" and the number under it, or "" for nothing
		function shieldSeen()
			booked()
			local root = SpellForeverShield
			if not root or not root:IsShown() or plain(root:GetAlpha()) == 0 then return "" end
			local bar, text
			for _, f in ipairs(frames) do
				local p = rawget(f, "_parent")
				if rawget(f, "_high") and p and rawget(p, "_parent") == root then bar = f end
				if rawget(f, "_format") and rawget(f, "_fontObj") and f._fontObj._fontSize then text = f end
			end
			return ("%.0f/%.0f %.0f"):format(plain(bar._value), plain(bar._high), plain(text._format[2]))
		end
		-- Some frames go by, until the addon has booked all that happened (Bars.lua). With the game's part of it: the filled
		-- part of a status bar is as wide as the number, and one inside that of another is as wide as the smaller one.
		function booked(span)
			local scale
			for _, f in ipairs(frames) do if rawget(f, "most") and rawget(f, "part") then scale = f end end
			if not scale then return end
			local function part()
				assert(plain(scale.from._high) == plain(scale.most._value) and scale.from._low == -1, "a pixel for each point")
				return math.min(plain(scale.from._value), plain(scale.most._value))
			end
			scale.part.GetWidth = function() return secretNumber(part()) end
			scale.left.GetWidth = function() return secretNumber(plain(scale.sum._value) - part()) end
			local to = clock + (span or 5)
			while scale._OnUpdate and clock < to do
				clock = clock + 1 / 64
				scale._OnUpdate(scale, 1 / 64)
			end
		end
		local seen = shieldSeen
		local function amount(s, n) absorb = n s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player") end
		local function cast(s, id, to)
			s.send("UNIT_SPELLCAST_SENT", "player", to or "", "guid", id)
			s.send("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id)
		end

		local s = character("MAGE")
		expect(SpellForeverShield and SpellForeverShield:IsShown() and seen() == "", N .. "a mage without a shield: there, and not to be seen")
		s.fight()
		cast(s, 13033)
		amount(s, 818)
		expect(seen() == "818/818 818", N .. "Ice Barrier in a fight, the amount comes after the cast: full")
		advance(2) amount(s, 500)
		expect(seen() == "500/818 500", N .. "hit: what is left of it")
		advance(20) amount(s, 120)
		expect(seen() == "120/818 120", N .. "and again")
		amount(s, 1010) cast(s, 10177)
		expect(seen() == "120/818 120", N .. "Frost Ward on top, the amount comes before the cast: only what the Ice Barrier has, and it is still the 100%")
		advance(1) amount(s, 950) s.send("UNIT_COMBAT", "player", "WOUND", "ABSORB", secretNumber(0), 32)
		expect(seen() == "60/818 60", N .. "Shadow: the Ice Barrier pays")
		advance(1) amount(s, 409) s.send("UNIT_COMBAT", "player", "WOUND", "ABSORB", secretNumber(0), 16)
		expect(seen() == "", N .. "more Frost than it has: it is used up, and the ward has the rest")
		cast(s, 13033) amount(s, 1227)
		expect(seen() == "818/818 818", N .. "a new Ice Barrier with the ward still up: whole (" .. seen() .. ")")
		advance(3) amount(s, 0)
		expect(seen() == "", N .. "used up: gone")
		advance(10) amount(s, 900)
		expect(seen() == "900/818 900", N .. "a priest's shield meanwhile: measured by the last one")
		amount(s, 0)
		advance(100) amount(s, 900)
		advance(1) amount(s, 450)
		expect(seen() == "450/900 450", N .. "long after it: a shield of its own")
		for _ = 1, 4 do advance(20) amount(s, 300) end
		expect(seen() == "300/900 300", N .. "a shield that is hit for a long time does not turn full again")
		s.peace()
		expect(seen() == "300/900 300", N .. "nor when the fight ends and the buffs can be read again")
		fakeBuffs = { aura(10901, "Power Word: Shield") }
		s.send("UNIT_AURA", "player")
		amount(s, 942)
		expect(seen() == "942/942 942", N .. "out of a fight a new shield buff counts, whoever cast it")
		advance(2) amount(s, 400)
		s.send("UNIT_AURA", "player")
		advance(2) s.ns.Core.evaluate()
		expect(seen() == "400/942 400", N .. "and only once")
		expect(s.ns.Shield.state():find("failed=false", 1, true) and s.ns.Shield.state():find("secret=true", 1, true), N .. "/sf debug tells what the game allowed")

		-- what happens right after a shield lands, and around its end
		s.logout()
		local function fighting()
			local m = character("MAGE")
			m.fight()
			return m
		end
		local m = fighting()
		cast(m, 13033) advance(0.05) amount(m, 818) advance(0.3) amount(m, 618)
		expect(seen() == "618/818 618", N .. "hit a moment after it landed: not 100% again")
		m.logout()
		m = fighting()
		amount(m, 818) cast(m, 13033) advance(0.3) amount(m, 618)
		expect(seen() == "618/818 618", N .. "the same when the amount comes before the cast")
		m.logout()
		m = fighting()
		cast(m, 13033) amount(m, 818) advance(50) cast(m, 13033) advance(20) amount(m, 618)
		expect(seen() == "618/818 618", N .. "cast again while it was full, hit later: measured by the whole shield")
		m.logout()
		m = fighting()
		cast(m, 13033) amount(m, 818) advance(5) cast(m, 10177) amount(m, 1738) advance(1) amount(m, 700) advance(34) amount(m, 500)
		expect(seen() == "500/818 500", N .. "a shorter ward on top does not make the barrier be forgotten")
		m.logout()
		m = fighting()
		cast(m, 10177) amount(m, 920) advance(2) amount(m, 460)
		expect(seen() == "", N .. "only a ward: its own bar shows it, this one does not look like an Ice Barrier")
		advance(60) cast(m, 13033) amount(m, 818) advance(2) amount(m, 400)
		expect(seen() == "400/818 400", N .. "and the Ice Barrier after it has its own again")
		m.logout()
		m = character("MAGE")
		fakeBuffs = { aura(13033, "Ice Barrier") }
		m.send("UNIT_AURA", "player") amount(m, 818)
		fakeBuffs = { aura(13033, "Ice Barrier"), aura(10177, "Frost Ward") }
		advance(3) m.send("UNIT_AURA", "player") amount(m, 1738)
		expect(seen() == "1738/818 1738", N .. "the same out of a fight, seen by the buffs")
		fakeBuffs = { aura(10177, "Frost Ward") }
		advance(3) m.send("UNIT_AURA", "player") amount(m, 920)
		cast(m, 6143) advance(1)
		expect(m.ns.Shield.state():find("full=true", 1, true) and seen() == "", N .. "the Ice Barrier is gone: what is left is the ward, which has its own bar")
		cast(m, 13033) amount(m, 1738)
		expect(seen() == "818/818 818", N .. "a new Ice Barrier: back again (" .. seen() .. ")")
		m.logout()

		-- only a ward, or not
		for _, ward in ipairs({ 10177, 10225 }) do
			m = fighting()
			amount(m, 920) cast(m, ward)
			expect(seen() == "", N .. ward .. " in a fight, its amount before the cast: not here")
			advance(3) amount(m, 500)
			expect(seen() == "", N .. "nor when it is hit")
			m.logout()
		end
		m = character("MAGE")
		fakeBuffs = { aura(10177, "Frost Ward", { duration = 30, expirationTime = clock + 30 }) }
		amount(m, 920) m.send("UNIT_AURA", "player")
		expect(seen() == "", N .. "Frost Ward before the fight: not here")
		m.fight() m.send("UNIT_AURA", "player")
		expect(seen() == "", N .. "nor when the fight hides the buffs")
		advance(2) cast(m, 13033) amount(m, 1738)
		expect(seen() == "1738/1738 1738", N .. "an Ice Barrier over it: here")
		advance(2) amount(m, 900) m.send("UNIT_COMBAT", "player", "WOUND", "ABSORB", secretNumber(0), 1)
		expect(seen() == "900/1738 900", N .. "as long as it may still be there")
		amount(m, 700) m.send("UNIT_COMBAT", "player", "WOUND", "", secretNumber(0), 1)
		expect(seen() == "", N .. "a blow gets through: the Ice Barrier is used up, only the ward is left")
		advance(1) amount(m, 1642) advance(1.3) runTimers()
		expect(seen():match("^1642/%d+ 1642$"), N .. "a priest's shield on top, which no cast and no blow explains: here")
		m.logout()
		m = fighting()
		amount(m, 942) advance(3) cast(m, 10177) amount(m, 1862)
		expect(seen():match(" 942$"), N .. "a ward over a priest's shield: that one is still there (" .. seen() .. ")")
		m.logout()
		m = fighting()
		cast(m, 13033) amount(m, 818) advance(40) cast(m, 10177) amount(m, 1738) advance(1) amount(m, 920)
		expect(seen() == "", N .. "what is left is as much as the ward has: the Ice Barrier is gone (" .. seen() .. ")")
		m.logout()
		m = fighting()
		m.ns.Core.db().bars.bar_frost_ward = { on = false } m.ns.Core.changed()
		cast(m, 10177) amount(m, 920)
		expect(seen() == "", N .. "the ward's own bar switched off: still no Ice Barrier")
		advance(2) amount(m, 1862) advance(1.3) runTimers()
		expect(seen():match(" 942$"), N .. "and a priest's shield is noticed all the same (" .. seen() .. ")")
		m.logout()
		m = fighting()
		amount(m, 818)
		m.send("PLAYER_ENTERING_WORLD", false, true)
		advance(1) cast(m, 10177) amount(m, 1738)
		expect(seen():match(" 818$"), N .. "/reload in a fight: there may be an Ice Barrier that nobody has seen")
		fakeBuffs = { aura(10177, "Frost Ward", { duration = 30, expirationTime = clock + 20 }) }
		m.peace() m.send("UNIT_AURA", "player") m.ns.Core.evaluate()
		expect(seen() == "", N .. "after it the buffs say that there is none")
		fakeBuffs[2] = aura(17543, "Fire Protection", { duration = 120, expirationTime = clock + 120 })
		amount(m, 3338) m.send("UNIT_AURA", "player")
		expect(seen():match(" 3338$"), N .. "a potion's shield is not a ward")
		m.logout()
		m = fighting()
		cast(m, 13033) amount(m, 818) advance(60.05) amount(m, 0) advance(15) amount(m, 300)
		expect(seen() == "300/300 300", N .. "it ran out: the next one is measured by itself")
		m.logout()
		m = character("MAGE")
		absorb, fakeBuffs = 500, { aura(13033, "Ice Barrier") }
		m.send("PLAYER_ENTERING_WORLD", false, true)
		expect(seen() == "500/500 500", N .. "/reload with a shield: it shows at once, what is left is 100%")
		advance(1) amount(m, 200)
		expect(seen() == "200/500 200", N .. "and a hit counts as one")
		m.send("PLAYER_ENTERING_WORLD", false, false)
		expect(seen() == "200/500 200", N .. "another loading screen changes nothing")
		m.logout()
		s = character("MAGE")
		amount(s, 942) advance(2) amount(s, 400)

		-- settings
		local db = s.ns.Core.db()
		local function picture()
			for _, f in ipairs(frames) do if rawget(f, "_all") and rawget(f._all, "_parent") == SpellForeverShield and rawget(f, "_uv") then return f end end
		end
		expect(picture()._tex == s.ns.TEX.frost and picture()._uv[1] == 0 and place(SpellForeverShield)[1] < -50, N .. "the mage's picture, on the left of the character")
		s.ns.UI.openTab(5)
		local row, low = nil, 0
		for _, f in ipairs(frames) do
			if rawget(f, "item") and f:IsVisible() then
				row = row or f
				low = math.min(low, f._pt[5] - f._h)
			end
		end
		local right, show, pic = row.sideBtn, row.chk, row.artBtn
		expect(show:GetChecked() and right._text == "Left" and pic._text == "Frost Shards" and low >= -330, N .. "the Bars tab has its switch, side and picture, and all rows fit (" .. low .. ")")
		right._OnClick(right)
		expect(db.shieldSide == "RIGHT" and right._text == "Right" and picture()._uv[1] == 1 and place(SpellForeverShield)[1] > 50 and seen() == "400/942 400", N .. "Right: it stands there, mirrored, with the same shield")
		pic._OnClick(pic)
		local cards = {}
		for _, c in ipairs(SpellForeverArtPicker.allCards) do cards[c.artId] = c end
		cards.blizz_top_rime._OnClick(cards.blizz_top_rime)
		expect(db.shieldArt.MAGE == "blizz_frost" and picture()._tex == 449489 and seen() == "650/1000 650", N .. "a picture for the top: its partner for the sides, shown at once with an example")
		SpellForeverArtPicker.resetBtn._OnClick(SpellForeverArtPicker.resetBtn)
		expect(db.shieldArt.MAGE == nil and picture()._tex == s.ns.TEX.frost, N .. "Default: the class's own again")
		SpellForeverArtPicker:Hide()
		expect(seen() == "400/942 400", N .. "the picker closed: the real shield")
		show:SetChecked(false) show._OnClick(show)
		expect(db.shieldClasses.MAGE == false and seen() == "", N .. "switched off")
		amount(s, 300)
		show:SetChecked(true) show._OnClick(show)
		expect(seen() == "300/942 300", N .. "and on again: it kept count")
		db.combatOnly = true s.ns.Core.changed()
		expect(seen() == "", N .. "only in combat: hidden before the fight")
		s.fight()
		expect(seen() == "300/942 300", N .. "and there when it starts, with what is left")
		s.peace()
		db.combatOnly, db.enabled = false, false s.ns.Core.changed()
		expect(seen() == "", N .. "Spell Forever off: hidden")
		s.logout()

		-- a priest's shields go to others too
		s = character("PRIEST")
		s.fight()
		cast(s, 10901, "Sabri-Realm") amount(s, 942)
		advance(5) amount(s, 300)
		cast(s, 10901, "Tank") advance(0.1) amount(s, 250)
		expect(seen() == "250/942 250", N .. "a priest shields the tank: their own does not turn full")
		advance(15) cast(s, 10901, "Sabri") amount(s, 942)
		expect(seen() == "942/942 942" and picture()._tex == 450925, N .. "their own again does")
		s.logout()

		-- the others can have it
		s = character("WARRIOR")
		amount(s, 942)
		expect(seen() == "", N .. "a warrior does not get it unasked")
		s.ns.Core.db().shieldClasses.WARRIOR = true
		s.ns.Core.changed()
		expect(seen() == "942/942 942" and picture()._tex == 450933, N .. "asked for: a priest's shield shows")
		s.logout()

		-- where the amount can be read, and where there is none
		readable = true
		s = character("MAGE")
		amount(s, 400) amount(s, 100) amount(s, 700) amount(s, 350)
		expect(seen() == "350/700 350", N .. "amounts that can be read: exact, without a cast")
		amount(s, 0)
		expect(seen() == "", N .. "and gone at 0")
		s.logout()
		s = login({ class = "MAGE", before = function() UnitGetTotalAbsorbs = function() return 0 end end })
		expect(SpellForeverShield == keep.SpellForeverShield and not s.ns.Shield.supported(), N .. "Classic Era: no bar")
		s.logout()
		s = login({ class = "MAGE", before = function()
			forever() -- (it has this part of the interface too by now)
			GetBuildInfo = function() return "1.15.9", "71313", "Dec 1 2026", 11509 end
		end })
		expect(SpellForeverShield == keep.SpellForeverShield and not s.ns.Shield.supported() and s.ns.resolveArtTexture("blizz_frost", "LEFT") == s.ns.TEX.frost,
			N .. "Classic Era with C_Secrets: no bar either, and our own pictures instead of the game's it lacks")
		s.logout()
		s = login({ class = "MAGE", native = true, before = forever, without = "Shield.lua" })
		s.fight()
		amount(s, 500) cast(s, 13033)
		s.peace()
		s.ns.UI.openTab(5)
		SlashCmdList["SPELLFOREVER"]("debug")
		expect(SpellForeverMain:IsShown() and #chatErrors == 0, N .. "updated while the game runs, then /reload: everything but the bar works")
		s.logout()
		readable = false

		-- it comes and goes smoothly where the game moves a status bar's value smoothly
		local enumWas = Enum
		s = login({ class = "MAGE", native = true, before = function()
			forever()
			Enum = CopyTable(enumWas)
			Enum.StatusBarInterpolation = { Immediate = 0, ExponentialEaseOut = 1 }
		end })
		local root = SpellForeverShield
		local fader, eased
		for _, f in ipairs(frames) do
			if rawget(f, "_parent") == root and rawget(f, "_low") == -1 then fader = f end
		end
		local function frame() -- what the game does in one: half the way, and the opacity as wide as the filled part
			local want = math.max(0, math.min(1, plain(fader._value)))
			eased = (eased or 0) + (want - (eased or 0)) / 2
			for _, f in ipairs(frames) do
				local p = rawget(f, "_pt")
				if p and p[2] == fader:GetStatusBarTexture() then f.GetWidth = function() return secretNumber(eased) end end
			end
			root._OnUpdate(root, 0.02)
			return plain(root:GetAlpha())
		end
		s.fight()
		cast(s, 13033) amount(s, 818)
		local first = frame()
		for _ = 1, 10 do frame() end
		expect(fader and first > 0 and first < 1 and frame() > 0.99 and fader._interp == 1, N .. "a fight: it fades in (" .. first .. ")")
		advance(2) amount(s, 0)
		local half = frame()
		expect(half > 0.1 and half < 0.9, N .. "used up: it fades out, not at once (" .. half .. ")")
		for _ = 1, 20 do frame() end
		expect(frame() < 0.01, N .. "and is gone")
		s.peace()
		local text
		for _, f in ipairs(frames) do
			local set = f.SetFormattedText
			f.SetFormattedText = function(self, ...) text = { ... } return set(self, ...) end
		end
		UnitGetTotalAbsorbs = function() return 500 end
		s.ns.Shield.onCast(13033) s.ns.Shield.onAbsorb()
		local before = text and text[2]
		UnitGetTotalAbsorbs = function() return 0 end
		s.ns.Shield.onAbsorb()
		expect(plain(fader._value) == 0 and text[2] == before, N .. "gone outside a fight: it fades out with its last amount, no 0 (" .. tostring(before) .. ")")
		s.logout()
		Enum = enumWas

		-- a client that refuses the amount
		s = login({ class = "MAGE", native = true, before = function()
			forever()
			local make = CreateFrame
			CreateFrame = function(kind, ...)
				local f = make(kind, ...)
				if kind == "StatusBar" then f.SetMinMaxValues = function(_, _, high) if issecretvalue(high) then error("secret values are not allowed") end end end
				return f
			end
		end })
		amount(s, 500) amount(s, 400)
		local said = 0
		for _, line in ipairs(s.ns.Core.db().log) do if line:find("shield bar", 1, true) then said = said + 1 end end
		expect(seen() == "" and said == 1 and not SpellForeverShield:IsShown(), N .. "a client that refuses it: no bar, one line in the log")
		s.logout()

		-- Edit Mode: a box of its own
		local callbacks = EventRegistry._cb
		EventRegistry._cb = {}
		s = login({ class = "MAGE", native = true, before = function()
			forever()
			EditModeManagerFrame = frameStub("EditModeManagerFrame")
			EditModeManagerFrame:Hide()
			EditModeManagerFrame.IsSnapEnabled = function() return false end
			EditModeManagerFrame.Grid = frameStub()
			EditModeManagerFrame.Grid:Hide()
		end })
		local lem, db = s.ns.LibEditMode, s.ns.Core.db()
		absorb = 0
		EditModeManagerFrame:Show()
		local box
		for f in pairs(lem.frameSelections) do if rawget(f, "id") == "shield" then box = f end end
		local function same()
			local a, b = place(box), place(SpellForeverShield)
			return math.abs(a[1] - b[1]) < 0.11 and math.abs(a[2] - b[2]) < 0.11 and math.abs(a[3] - b[3]) < 1 and math.abs(a[4] - b[4]) < 1
		end
		expect(box and box:IsShown() and same() and seen() == "650/1000 650", N .. "Edit Mode: an example in a box of its own")
		for _, f in ipairs({ box, UIParent }) do
			f.GetRect = function(self)
				local p = place(self)
				return p[1] - p[3] / 2 + UIParent._w / 2, p[2] - p[4] / 2 + UIParent._h / 2, p[3], p[4]
			end
			f.GetCenter = function(self) local l, b, w, h = self:GetRect() return l + w / 2, b + h / 2 end
			f.GetLeft = function(self) return (self:GetRect()) end
			f.GetBottom = function(self) return (select(2, self:GetRect())) end
			f.GetRight = function(self) local l, _, w = self:GetRect() return l + w end
			f.GetTop = function(self) local _, b, _, h = self:GetRect() return b + h end
		end
		local k = lem.frameSelections[box]
		local function drag(x, y)
			k._OnDragStart(k)
			box._pt = { "CENTER", UIParent, "CENTER", x, y }
		end
		local shiftWas = IsShiftKeyDown
		IsShiftKeyDown = function() return true end -- (alone; with the others of its side: 12.19)
		drag(-240, 33)
		expect(same(), N .. "the bar goes with the mouse")
		k._OnDragStop(k)
		expect(db.ownPlaces.shield.x == -240 and db.ownPlaces.shield.y == 33 and same(), N .. "let go: it stands there")
		local side, size = lem.frameSettings[box][1], lem.frameSettings[box][2]
		side.set("Modern", "RIGHT")
		expect(db.ownPlaces.shield.x == 240 and same() and picture()._uv[1] == 1, N .. "Side: as far on the right")
		drag(-50, 0) k._OnDragStop(k)
		side.set("Modern", "LEFT")
		expect(db.ownPlaces.shield.x == -50, N .. "one that was moved to that side already stays where it is")
		size.set("Modern", 150)
		expect(db.ownSizes.shield == 1.5 and place(SpellForeverShield)[3] == 126 and same(), N .. "its own size")
		editLayouts = { active = 1, layouts = { "Raid" } }
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		editLayouts.active = 2
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		side.set("Raid", "RIGHT")
		expect(db.ownPlaces.shield.x == 50 and db.shieldSide == "RIGHT", N .. "in another layout: on the right")
		editLayouts.active = 1
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		expect(db.ownPlaces.shield.x == -50 and db.shieldSide == "LEFT" and picture()._uv[1] == 0, N .. "back in the first: its place and its side")
		editLayouts = { active = 1, layouts = {} }
		drag(300, 0)
		EditModeManagerFrame:Hide()
		expect(place(SpellForeverShield)[1] == -50 and not box:IsShown() and seen() == "", N .. "closed in the middle of a drag: back in its place, and no example")
		s.ns.Core.resetPositions()
		expect(db.ownPlaces.shield == nil and db.ownSizes.shield == nil and place(SpellForeverShield)[3] == 84, N .. "/sf reset: next to the character again")
		IsShiftKeyDown = shiftWas
		for _, k in ipairs({ "GetRect", "GetCenter", "GetLeft", "GetBottom", "GetRight", "GetTop" }) do UIParent[k] = nil end
		s.logout()
		EventRegistry._cb = callbacks
		expectNoCombatViolations(N .. "no protected call")
	end

	-- 12.18 The bars of single buffs: the game's own buttons on WoW Forever, frames of our own everywhere else
	do
		local N = "12.18 "
		local absorb = 0
		local function plain(v) return secretNumbers[v] or v end
		local function near(a, b) return math.abs(a - b) < 0.6 end
		local function forever()
			C_Secrets = { GetSpellAuraSecrecy = function() return 1 end, ShouldAurasBeSecret = function() return inCombat end }
			UnitGetTotalAbsorbs = function() return secretNumber(absorb) end
			UnitName = function() return "Sabri" end
		end
		local function slots(s) -- [bar id] = the game's button, and the container they are in
			for _, c in ipairs(s.containers) do
				if rawget(c, "_name") == "SpellForeverBarsContainer" then
					local list = {}
					for key, b in pairs(c._slots) do list[key:sub(4)] = b end
					return list, c
				end
			end
			return {}
		end
		-- Our own frames on the screen: { [picture] = "value/full number", with the seconds in its icon }
		local s
		local function mine() -- the frames of this login
			local list = {}
			for i = s.from + 1, #frames do list[#list + 1] = frames[i] end
			return list
		end
		local function own()
			local list = {}
			for _, f in ipairs(mine()) do
				local look = rawget(f, "look")
				if look and f:IsVisible() then
					list[look.tex._tex] = ("%g/%g %s"):format(look.bar._value, look.bar._high, tostring(look.number._text))
						.. (look.time:IsShown() and " in " .. tostring(look.time._text) or "")
				end
			end
			return list
		end
		local function count(list) local n = 0 for _ in pairs(list) do n = n + 1 end return n end
		local function rows()
			local list = {}
			for _, f in ipairs(mine()) do if rawget(f, "item") and f:IsVisible() then list[#list + 1] = f end end
			return list
		end

		-- WoW Forever
		s = login({ class = "MAGE", native = true, before = forever })
		local b, c = slots(s)
		expect(count(b) == 6 and b.bar_fire_ward._ids[10225] and b.bar_fire_ward._ids[543] and not b.bar_fire_ward._ids[10177] and b.bar_frost_ward._ids[10177] and b.bar_mana_shield._ids[10193],
			N .. "a mage: Fire Ward, Frost Ward, Mana Shield and Ice Block, each with its own spells")
		local fire, look = b.bar_fire_ward, b.bar_fire_ward.pulsableItem.applicationBar
		expect(fire._timeText[1] == look.durationText and not fire._time and not fire._charges and c._enabled.sf_bar_fire_ward,
			N .. "Fire Ward: the game writes the time, the amount is ours")
		local mana = b.bar_mana_shield
		expect(mana._time[1] == mana.pulsableItem.applicationBar.durationBar and mana._timeText[1] == mana.pulsableItem.applicationBar.durationText,
			N .. "Mana Shield, whose amount nobody tells: the game fills the bar with the time")
		expect(look.customTexture._tex == 6160021 and near(look.customTexture._uv[1], 1.15) and near(look.customTexture._uv[2], 0.15) and b.bar_frost_ward.pulsableItem.applicationBar.customTexture._tex == 458740,
			N .. "a picture of its own for each, not a proc's, turned to the right side; one that is not in the middle of its file is moved there")
		local one, two, left = place(fire), place(b.bar_frost_ward), place(b.bar_mana_shield)
		expect(near(one[1], 85) and near(two[1], 85) and near(left[1], -85) and near(one[2], -38) and one[3] == 84 and one[4] == 168,
			N .. "the wards on the right, Mana Shield on the left: whichever comes up first stands next to the character (12.19)")
		expect(SpellForeverBars:GetAlpha() == 1 and count(own()) == 0, N .. "only the game's buttons, none of ours")
		local db = s.ns.Core.db()
		db.combatOnly = true s.ns.Core.changed()
		expect(SpellForeverBars:GetAlpha() == 0, N .. "only in combat: hidden before the fight")
		local switched = c._switched
		s.fight()
		expect(SpellForeverBars:GetAlpha() == 1, N .. "and there when it starts")
		s.ns.Bars.set(db, s.ns.BARS[1], "art", "blizz_flameblade")
		s.ns.Bars.set(db, s.ns.BARS[2], "on", false)
		s.ns.Core.changed()
		expect(look.customTexture._tex == 6160021 and c._enabled.sf_bar_frost_ward and c._switched == switched, N .. "another picture chosen in the fight: the buttons are not touched")
		s.peace()
		expect(look.customTexture._tex == 1030393 and c._enabled.sf_bar_frost_ward == false, N .. "after it they are")
		db.combatOnly = false s.ns.Core.changed()

		-- the settings tab
		s.ns.UI.openTab(5)
		local r = rows()
		expect(#r == 5 and r[1].artBtn._text == "Frost Shards" and r[2].artBtn._text == "WoW Flaming Sword" and r[2].chk:GetChecked() and not r[3].chk:GetChecked(),
			N .. "the Bars tab: the shield bar and the four others, with what was chosen")
		r[3].chk:SetChecked(true) r[3].chk._OnClick(r[3].chk)
		expect(db.bars.bar_frost_ward.on == true and c._enabled.sf_bar_frost_ward, N .. "switched on there")
		r[2].sideBtn._OnClick(r[2].sideBtn)
		expect(db.bars.bar_fire_ward.side == "LEFT" and look.customTexture._uv[1] == 0 and near(place(fire)[1], -85) and near(place(b.bar_frost_ward)[1], 85),
			N .. "Fire Ward to the left")
		r[2].artBtn._OnClick(r[2].artBtn)
		local cards = {}
		for _, card in ipairs(SpellForeverArtPicker.allCards) do cards[card.artId] = card end
		cards.blizz_top_impact._OnClick(cards.blizz_top_impact)
		expect(db.bars.bar_fire_ward.art == "blizz_fire" or db.bars.bar_fire_ward.art == "blizz_ember", N .. "its picture is picked from the cards; one for the top gives its partner for the sides")
		local o = own()
		expect(count(o) == 4 and o[458740] == "520/800 520 in 21" and SpellForeverBars:GetAlpha() == 0, N .. "shown at once, as an example")
		SpellForeverArtPicker.resetBtn._OnClick(SpellForeverArtPicker.resetBtn)
		expect(db.bars.bar_fire_ward.art == nil and look.customTexture._tex == 6160021, N .. "Default: its first picture")
		SpellForeverArtPicker:Hide()
		expect(count(own()) == 0 and SpellForeverBars:GetAlpha() == 1, N .. "the picker closed: no example any more")
		db.enabled = false s.ns.Core.changed()
		expect(SpellForeverBars:GetAlpha() == 0, N .. "Spell Forever off: hidden")
		s.logout()

		-- how much a ward still absorbs
		do
			local FIRE, FROST, BARRIER = 10225, 10177, 13033
			local function gauge(id)
				for _, f in ipairs(mine()) do
					local g = rawget(f, "gauge")
					if g and g.def.id == id then return g end
				end
			end
			-- "left/whole number" as the player sees it, "time left/lasts" when it goes by the time
			local function ward(id)
				booked()
				local g = gauge(id or "bar_fire_ward")
				if g.base._OnUpdate then g.base._OnUpdate(g.base, 1) end
				local high, v = plain(g.bar._high), plain(g.bar._value)
				if plain(g.label:GetAlpha()) == 0 then return ("time %d/%g"):format(math.ceil(v), high) end
				return ("%g/%g "):format(math.min(v, high), high) .. string.format(g.number._format[1], plain(g.number._format[2]))
			end
			local function amount(n) absorb = n s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player") end
			local function cast(id) s.send("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id) end
			local function buffs(list) fakeBuffs = list s.send("UNIT_AURA", "player") runTimers() end
			local function hit(flag, school) s.send("UNIT_COMBAT", "player", "WOUND", flag, secretNumber(0), school) end
			local function buff(id, left, lasts, n) return aura(id, "Ward" .. id, { duration = lasts, expirationTime = clock + left, points = n and { n } or {} }) end
			local function mage(db)
				absorb = 0
				s = login({ class = "MAGE", native = true, db = db, before = forever })
			end

			local both = function() return ward() .. " | " .. ward("bar_frost_ward") .. " | " .. shieldSeen() end

			mage()
			amount(799) buffs({ buff(FIRE, 30, 30, 799) })
			expect(ward() == "799/799 799", N .. "Fire Ward before the fight: what the buff says")
			amount(600) buffs({ buff(FIRE, 28, 30, 600) })
			expect(ward() == "600/799 600", N .. "some of it used: of its whole amount")
			s.fight()
			s.send("UNIT_AURA", "player")
			expect(ward() == "600/799 600", N .. "the fight starts and the buffs are hidden: it stays")
			amount(250) hit("ABSORB", 4)
			expect(ward() == "250/799 250", N .. "hit: what is left of it, from the total")
			hit("ABSORB", 1)
			expect(ward() == "250/799 250", N .. "a blow that a Mana Shield takes is not in the total: nothing changes")
			s.peace() fakeBuffs = {} s.logout()

			-- Ice Barrier and Fire Ward: every blow takes from the shield that absorbs its school
			mage()
			amount(1598) buffs({ buff(BARRIER, 50, 60, 799), buff(FIRE, 30, 30, 799) })
			expect(ward() == "799/799 799" and shieldSeen() == "799/799 799", N .. "with an Ice Barrier: each only its own amount (" .. shieldSeen() .. ")")
			s.fight() s.send("UNIT_AURA", "player")
			advance(2) amount(1317) hit("ABSORB", 32)
			expect(ward() == "799/799 799" and shieldSeen() == "518/799 518", N .. "a Shadow Bolt: the Ice Barrier has it, the Fire Ward is untouched (" .. both() .. ")")
			advance(2) amount(1217) hit("ABSORB", 1)
			advance(2) amount(1117) hit("ABSORB", 16)
			expect(ward() == "799/799 799" and shieldSeen() == "318/799 318", N .. "a weapon, Frost: also (" .. both() .. ")")
			advance(2) hit("ABSORB", 32) amount(1017)
			expect(ward() == "799/799 799" and shieldSeen() == "218/799 218", N .. "the blow told of before the total changes: the same (" .. both() .. ")")
			-- fast ones, each in the moment of its change, with no time to book them in between
			advance(2)
			amount(987) hit("ABSORB", 32) advance(0.02)
			amount(967) hit("ABSORB", 1) advance(0.15)
			amount(917) hit("ABSORB", 64) advance(0.05)
			amount(907) hit("ABSORB", 8)
			expect(ward() == "799/799 799" and shieldSeen() == "108/799 108", N .. "four in a fifth of a second (" .. both() .. ")")
			advance(2) amount(700) hit("", 32)
			expect(ward() == "700/799 700" and shieldSeen() == "", N .. "one gets through: the Ice Barrier is used up, what is left is the ward's (" .. both() .. ")")
			advance(2) amount(500) hit("ABSORB", 4)
			expect(ward() == "500/799 500" and shieldSeen() == "", N .. "Fire: the ward (" .. both() .. ")")
			advance(1) amount(1299) cast(BARRIER)
			expect(ward() == "500/799 500" and shieldSeen() == "799/799 799", N .. "a new Ice Barrier on top, its amount before the cast (" .. both() .. ")")
			advance(1) hit("RESIST", 1)
			expect(ward() == "500/799 500", N .. "a blow of which nobody knows where it went: as it was")
			s.logout()

			-- Fire with both up: the one that was there first goes first, as the game's table says
			mage()
			amount(1598) buffs({ buff(BARRIER, 50, 60, 799), buff(FIRE, 30, 30, 799) })
			s.fight() s.send("UNIT_AURA", "player")
			amount(1298) hit("ABSORB", 4)
			expect(ward() == "799/799 799" and shieldSeen() == "499/799 499", N .. "Fire, the Ice Barrier was there first (" .. both() .. ")")
			advance(1) amount(698) hit("ABSORB", 4)
			expect(ward() == "698/799 698" and shieldSeen() == "", N .. "more of it than the Ice Barrier has: the ward has the rest of it (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()
			mage()
			amount(1598) buffs({ buff(FIRE, 25, 30, 799), buff(BARRIER, 58, 60, 799) })
			s.fight() s.send("UNIT_AURA", "player")
			amount(1298) hit("ABSORB", 4)
			expect(ward() == "499/799 499" and shieldSeen() == "799/799 799", N .. "Fire, the ward was there first (" .. both() .. ")")
			advance(1) amount(700) hit("ABSORB", 4)
			expect(ward() == "time 0/799" and shieldSeen() == "700/799 700",
				N .. "more of it than the ward has: the Ice Barrier has the rest of it (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			-- ... and the game's own buffs tell after the fight whether it does
			local function taught(left, rest)
				mage()
				amount(1598) buffs({ buff(BARRIER, 50, 60, 799), buff(FIRE, 30, 30, 799) })
				s.fight() s.send("UNIT_AURA", "player")
				amount(left + rest) hit("ABSORB", 4) advance(2)
				fakeBuffs = { buff(BARRIER, 48, 60, rest), buff(FIRE, 28, 30, left) }
				s.peace() buffs(fakeBuffs)
				return s.ns.Core.db().wardsFirst
			end
			expect(taught(799, 499) == false, N .. "the ward was cast last and waited: so it is the first that goes first")
			s.logout()
			expect(taught(499, 799) == true, N .. "it was used all the same: the wards go first")
			s.fight() s.send("UNIT_AURA", "player")
			amount(998) hit("ABSORB", 4)
			expect(ward() == "199/799 199" and shieldSeen() == "799/799 799", N .. "and from then on they do here (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			-- both wards and the Ice Barrier
			mage()
			amount(2300) buffs({ buff(BARRIER, 50, 60, 800), buff(FROST, 30, 30, 700), buff(FIRE, 30, 30, 800) })
			s.ns.Core.db().wardsFirst = true
			expect(both() == "800/800 800 | 700/700 700 | 800/800 800", N .. "two wards and an Ice Barrier: each has its own amount (" .. both() .. ")")
			s.fight() s.send("UNIT_AURA", "player")
			amount(2100) hit("ABSORB", 16)
			expect(both() == "800/800 800 | 500/700 500 | 800/800 800", N .. "a Frostbolt: the Frost Ward (" .. both() .. ")")
			advance(1) amount(1800) hit("ABSORB", 4)
			expect(both() == "500/800 500 | 500/700 500 | 800/800 800", N .. "Fire: the Fire Ward (" .. both() .. ")")
			advance(1) amount(1600) hit("ABSORB", 32)
			expect(both() == "500/800 500 | 500/700 500 | 600/800 600", N .. "Shadow: the Ice Barrier (" .. both() .. ")")
			advance(1)
			amount(1500) hit("ABSORB", 16) advance(0.1) amount(1400) hit("ABSORB", 4) advance(0.1) amount(1300) hit("ABSORB", 1)
			expect(both() == "400/800 400 | 400/700 400 | 500/800 500", N .. "all three in a row (" .. both() .. ")")
			advance(1) amount(800) hit("CRITICAL", 64)
			expect(ward() == "400/800 400" and ward("bar_frost_ward") == "400/700 400" and shieldSeen() == "", N .. "Arcane gets through: the Ice Barrier is gone, both wards are whole (" .. both() .. ")")
			advance(1) amount(400) hit("", 4)
			expect(ward("bar_frost_ward") == "400/700 400" and ward():match("^time"), N .. "Fire gets through: the Frost Ward is left (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			-- a Mana Shield comes last, is not in the total and takes only weapons
			mage()
			amount(1598) buffs({ buff(BARRIER, 50, 60, 799), buff(FROST, 30, 30, 799), aura(10193, "Mana Shield", { duration = 60, expirationTime = clock + 60 }) })
			s.ns.Core.db().wardsFirst = true
			s.fight() s.send("UNIT_AURA", "player")
			amount(1298) advance(0.9) hit("ABSORB", 1)
			expect(ward("bar_frost_ward") == "799/799 799" and shieldSeen() == "499/799 499", N .. "a weapon: the Ice Barrier first (" .. both() .. ")")
			advance(2) amount(799) advance(0.9) hit("ABSORB", 1)
			expect(ward("bar_frost_ward") == "799/799 799" and shieldSeen() == "", N .. "more than it has: the Mana Shield takes the rest (" .. both() .. ")")
			advance(2) hit("ABSORB", 1)
			advance(0.05) hit("ABSORB", 1) amount(599) hit("ABSORB", 16)
			expect(ward("bar_frost_ward") == "599/799 599" and shieldSeen() == "", N .. "Frost among the blows that the Mana Shield takes: the Frost Ward (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			-- told of late, or not at all
			mage()
			amount(1598) buffs({ buff(FIRE, 25, 30, 799), buff(BARRIER, 58, 60, 799) })
			s.fight() s.send("UNIT_AURA", "player")
			amount(1398) advance(0.9) hit("ABSORB", 1)
			expect(ward() == "799/799 799" and shieldSeen() == "599/799 599", N .. "a weapon is told of late: the Ice Barrier all the same (" .. both() .. ")")
			advance(2) amount(1198) booked()
			expect(ward() == "799/799 799" and shieldSeen() == "399/799 399", N .. "nothing is told: the Ice Barrier")
			advance(0.3) hit("ABSORB", 4)
			expect(ward() == "599/799 599" and shieldSeen() == "599/799 599", N .. "Fire is told of late: put right (" .. both() .. ")")
			s.send("UNIT_COMBAT", "player", "WOUND", secretNumber(1), secretNumber(0), secretNumber(1))
			expect(ward() == "599/799 599", N .. "a client that hides more of the hit: no error")
			advance(3) amount(1541)
			expect(ward() == "599/799 599" and shieldSeen():match(" 942$"), N .. "a priest's shield on top: not the ward's (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			mage()
			amount(1588) buffs({ buff(BARRIER, 3, 60, 789), buff(FIRE, 30, 30, 799) })
			s.fight() s.send("UNIT_AURA", "player")
			advance(3) amount(799)
			expect(ward() == "799/799 799" and shieldSeen() == "", N .. "the Ice Barrier runs out in the fight: the ward is untouched (" .. both() .. ")")
			advance(2) amount(600) hit("ABSORB", 4)
			expect(ward() == "600/799 600", N .. "and goes on")
			s.peace() fakeBuffs = {} s.logout()
			mage()
			amount(1588) buffs({ buff(BARRIER, 30, 60, 789), buff(FIRE, 4, 30, 799) })
			s.fight() s.send("UNIT_AURA", "player")
			advance(4) amount(789)
			expect(shieldSeen() == "789/789 789", N .. "the ward runs out: the Ice Barrier is untouched (" .. shieldSeen() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			-- a potion takes its own school
			mage()
			amount(2399) buffs({ aura(17543, "Fire Protection", { duration = 120, expirationTime = clock + 100, points = { 1600 } }), buff(FROST, 30, 30, 799) })
			expect(ward("bar_frost_ward") == "799/799 799", N .. "with a Fire Protection Potion: its own amount")
			s.fight() s.send("UNIT_AURA", "player")
			amount(2199) hit("ABSORB", 16)
			expect(ward("bar_frost_ward") == "599/799 599", N .. "Frost: the ward, whoever came first (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()

			-- a blow right after it landed
			mage()
			s.fight()
			amount(799) cast(FIRE)
			advance(0.05)
			hit("ABSORB", 4) amount(600)
			expect(ward() == "600/799 600", N .. "a hit right after it landed is not taken for the landing (" .. ward() .. ")")
			s.peace() s.logout()

			-- bars that are off
			mage({ lang = "en", bars = { bar_frost_ward = { on = false }, bar_fire_ward = { on = true } } })
			amount(1500) buffs({ buff(BARRIER, 50, 60, 800), buff(FROST, 30, 30, 700) })
			s.fight() s.send("UNIT_AURA", "player")
			amount(1400) hit("ABSORB", 1)
			expect(shieldSeen() == "700/800 700", N .. "a ward whose bar is off: the Ice Barrier still has only its own (" .. shieldSeen() .. ")")
			amount(0) advance(20) cast(FROST) amount(700) booked()
			expect(s.ns.Bars.state():find("refused=false", 1, true) and #chatErrors == 0, N .. "and no error, and nothing is refused")
			s.peace() fakeBuffs = {} s.logout()

			-- cast in the fight
			mage()
			amount(789) buffs({ buff(BARRIER, 60, 60, 789) })
			s.fight()
			s.send("UNIT_AURA", "player")
			advance(2) cast(FIRE)
			expect(ward() == "time 30/30" and shieldSeen() == "789/789 789", N .. "cast in the fight, not in the total yet: the time (" .. both() .. ")")
			advance(0.1) cast(FIRE) amount(1588)
			expect(ward() == "799/799 799" and shieldSeen() == "789/789 789", N .. "never seen before: its number at once, and the Ice Barrier has only its own (" .. both() .. ")")
			advance(1) amount(1388) hit("ABSORB", 32)
			expect(ward() == "799/799 799" and shieldSeen() == "589/789 589", N .. "Shadow takes from the Ice Barrier (" .. both() .. ")")
			advance(1) amount(988) hit("ABSORB", 1) advance(1) amount(1388) cast(FIRE)
			expect(shieldSeen() == "189/789 189", N .. "cast again: the Ice Barrier stays as it was (" .. both() .. ")")
			s.logout()
			mage()
			s.fight()
			amount(0) advance(1) cast(FIRE) amount(799) booked() advance(1) amount(400) hit("ABSORB", 4)
			expect(ward() == "400/799 400", N .. "alone, and what is left after a hit")
			advance(40)
			expect(ward() == "time 1/1", N .. "over: nothing of it stays")
			advance(1) amount(799) cast(FIRE) booked()
			expect(s.ns.Bars.state():find("bar_fire_ward=secret", 1, true) and s.ns.Bars.state():find("spell told after", 1, true) and s.ns.Bars.state():find("refused=false", 1, true),
				N .. "/sf debug says so (" .. s.ns.Bars.state() .. ")")

			-- a client that does not take the amounts
			local g = gauge("bar_fire_ward")
			local good = g.bar.SetValue
			g.bar.SetValue = function(self, v) if issecretvalue(v) then error("no secrets here") end good(self, v) end
			amount(300) hit("ABSORB", 4)
			expect(ward():match("^time %d+/30$") and s.ns.Bars.state():find("refused=true", 1, true), N .. "refused: the time, and no error (" .. ward() .. ")")
			amount(200)
			expect(ward():match("^time %d+/30$") and #chatErrors == 0, N .. "from then on")
			s.peace() fakeBuffs = {} s.logout()
			mage()
			amount(1598) buffs({ buff(BARRIER, 50, 60, 799), buff(FIRE, 30, 30, 799) })
			s.fight() s.send("UNIT_AURA", "player")
			for _, f in ipairs(mine()) do
				if rawget(f, "most") then f.sum.SetValue = function() error("no secrets here") end end
			end
			amount(1298) hit("ABSORB", 32)
			expect(ward():match("^time") and shieldSeen():match(" 1298$") and #chatErrors == 0, N .. "refused where it is measured: the time, and the shield bar has all there is (" .. both() .. ")")
			s.peace() fakeBuffs = {} s.logout()
			mage()
			buffs({})

			-- the shields of the shield bar: their time
			local b, c = slots(s)
			local icon, other = b.shield_1, b.shield_others
			expect(icon._ids[BARRIER] and not icon._ids[10901] and other._ids[10901] and not other._ids[FIRE] and not other._ids[BARRIER],
				N .. "under the shield bar: the Ice Barrier, and beside it what others put on you")
			local item = icon.pulsableItem.applicationBar
			expect(icon._icon[1] == item.buffIcon and icon._timeText[1] == item.durationText and item.buffIcon:IsShown() and not item.customTexture:IsShown()
				and c._enabled.sf_shield_1 and c._enabled.sf_shield_others, N .. "the game's icon with its seconds, and nothing else")
			expect(near(place(icon)[1], -85) and place(other)[1] > place(icon)[1] + 20, N .. "in the middle under it, the other towards the character")
			local db = s.ns.Core.db()
			s.ns.Shield.setSide(db, "RIGHT") s.ns.Core.changed()
			expect(near(place(icon)[1], 85) and place(other)[1] < place(icon)[1] - 20, N .. "on the right side the other way round")
			-- how the seconds of a button are written and how far under the bar they are; alpha 0: not to be seen
			local function seconds(btn)
				local text = btn.pulsableItem.applicationBar.durationText
				if text:GetAlpha() == 0 then return "" end
				return ("%s %.0f"):format(tostring(btn._timeText[2].textFormatter.format), text._pt[5] + (text._pt[2] ~= btn and text._pt[2]._pt[5] or 0))
			end
			expect(b.bar_fire_ward._timeText[2].textFormatter.format == "%.0f", N .. "in the icon: the seconds alone")
			amount(799) buffs({ buff(FIRE, 30, 30, 799) })
			db.barIcons = false s.ns.Core.changed()
			expect(c._enabled.sf_shield_1 == false and c._enabled.sf_bar_fire_ward and not b.bar_fire_ward.pulsableItem.applicationBar.buffIcon:IsShown()
				and seconds(b.bar_fire_ward) == "", N .. "Buff icons off: neither, and no seconds (" .. seconds(b.bar_fire_ward) .. ")")
			db.barIcons = true
			local keep = { C_CooldownViewer, BuffIconCooldownViewer, GetCVarBool }
			local gameShows = true
			C_CooldownViewer, BuffIconCooldownViewer = { GetCooldownViewerCooldownInfo = function() end }, frameStub("BuffIconCooldownViewer")
			GetCVarBool = function(k) return k == "cooldownViewerEnabled" and gameShows end
			s.send("CVAR_UPDATE", "cooldownViewerEnabled", "1")
			expect(c._enabled.sf_shield_1 == false and c._enabled.sf_shield_others == false and c._enabled.sf_bar_fire_ward
				and not b.bar_fire_ward.pulsableItem.applicationBar.buffIcon:IsShown() and seconds(b.bar_fire_ward) == "",
				N .. "the game shows the icons of these buffs itself: under the bars only the amount")
			s.fight() s.send("UNIT_AURA", "player")
			amount(0) advance(40) ward() cast(FIRE) ward()
			expect(seconds(b.bar_fire_ward) == "", N .. "nor in a fight, cast and not in the total yet")
			s.peace() buffs({ buff(FIRE, 30, 30, 799) })
			expect(seconds(b.bar_fire_ward) == "", N .. "nor after it")
			db.barTime = true s.ns.Core.changed()
			expect(c._enabled.sf_shield_1 and not item.buffIcon:IsShown() and seconds(icon) == "%.0fs -23" and seconds(b.bar_fire_ward) == "%.0fs -23",
				N .. "the time under them switched on: under the shield bar and the wards")
			s.fight() s.send("UNIT_AURA", "player")
			amount(0) advance(40) ward() cast(FIRE) ward()
			expect(seconds(b.bar_fire_ward) == "%.0fs 0", N .. "in a fight, and nobody knows yet how much the ward has: the time is where the number was")
			s.peace() buffs({ buff(FIRE, 30, 30, 799) })
			expect(seconds(b.bar_fire_ward) == "%.0fs -23", N .. "the number is back, and the time under it")
			db.barTime = false s.ns.Core.changed()
			expect(c._enabled.sf_shield_1 == false and seconds(b.bar_fire_ward) == "", N .. "and off again")
			amount(0) buffs({})
			gameShows = false
			s.send("CVAR_UPDATE", "cooldownViewerEnabled", "0")
			expect(c._enabled.sf_shield_1 and b.bar_fire_ward.pulsableItem.applicationBar.buffIcon:IsShown(), N .. "its Cooldown Manager switched off: ours are back")
			C_CooldownViewer, BuffIconCooldownViewer, GetCVarBool = keep[1], keep[2], keep[3]
			db.shieldClasses.MAGE = false s.ns.Core.changed()
			expect(c._enabled.sf_shield_1 == false and c._enabled.sf_bar_fire_ward, N .. "the shield bar off: its icons too")
			s.logout()
			s = login({ class = "WARLOCK", native = true, before = forever })
			b = slots(s)
			expect(b.shield_1._ids[11740] and b.shield_2._ids[19443] and b.shield_others._ids[10901], N .. "a warlock: Shadow Ward, Sacrifice, the others")
			s.logout()
			absorb = 0
		end

		-- charges
		s = login({ class = "SHAMAN", native = true, before = forever })
		b = slots(s)
		local orbs = b.bar_lightning_shield
		local bar = orbs.pulsableItem.applicationBar.durationBar
		expect(orbs._charges[1] == bar and orbs._charges[2].maxApplications == 3 and orbs._charges[2].minApplications == 0 and orbs._count and orbs._count[2].formatter and not orbs._time,
			N .. "a shaman: Lightning Shield empties with its orbs")
		expect(b.bar_earth_shield._charges[2].maxApplications == 9, N .. "Earth Shield: of nine")
		s.logout()
		s = login({ class = "PRIEST", native = true, before = forever })
		b, c = slots(s)
		expect(c._enabled.sf_bar_inner_fire == false, N .. "a priest's Inner Fire is there when asked for")
		s.logout()

		-- logged in in the middle of a fight
		s = login({ class = "MAGE", native = true, before = function() forever() inCombat = true end })
		expect(count((slots(s))) == 0, N .. "a login in a fight: no button is made in it")
		s.peace()
		expect(count((slots(s))) == 6 and SpellForeverBars:GetAlpha() == 1, N .. "but after it")
		s.logout()

		-- Classic Era: what the buffs say
		s = login({ class = "MAGE" })
		fakeBuffs = { aura(10225, "Fire Ward", { duration = 30, expirationTime = clock + 30 }) }
		s.send("UNIT_AURA", "player")
		runTimers()
		local FIRE = s.ns.TEX.blade -- (Hot Streak has the other one)
		expect(own()[FIRE] == "30/30 30s" and count(own()) == 1, N .. "Classic Era: Fire Ward, full")
		s.fight()
		advance(12)
		for _, f in ipairs(mine()) do if rawget(f, "look") and f:IsVisible() then f._OnUpdate(f) end end
		expect(own()[FIRE] == "18/30 18s", N .. "it runs down in a fight")
		fakeBuffs = {}
		s.send("UNIT_AURA", "player")
		runTimers()
		expect(count(own()) == 0, N .. "used up: gone")
		s.logout()
		s = login({ class = "PALADIN" })
		fakeBuffs = { aura(20928, "Holy Shield", { applications = 3, duration = 10, expirationTime = clock + 10 }) }
		s.send("UNIT_AURA", "player")
		runTimers()
		expect(own()[s.ns.TEX.lightning] == "3/4 3 in 10", N .. "Holy Shield: 3 of 4 blocks, for 10 seconds")
		s.ns.UI.openTab(5)
		expect(#rows() == 2, N .. "its tab has no shield bar there")
		s.logout()
		s = login({ class = "SHAMAN" })
		s.ns.UI.openTab(5)
		expect(#rows() == 1, N .. "and no Earth Shield")
		s.logout()
		s = login({ class = "MAGE", native = true, before = forever, without = "Bars.lua" })
		s.ns.UI.openTab(5)
		SlashCmdList["SPELLFOREVER"]("debug")
		s.ns.Core.setTestMode(true)
		expect(#rows() == 1 and #chatErrors == 0 and SpellForeverShield:IsShown(), N .. "updated while the game runs, then /reload: the rest works, the live preview too")
		s.logout()

		-- Edit Mode: a box for each
		local function measured(f)
			f.GetRect = function(self)
				local p = place(self)
				return p[1] - p[3] / 2 + UIParent._w / 2, p[2] - p[4] / 2 + UIParent._h / 2, p[3], p[4]
			end
			f.GetLeft = function(self) return (self:GetRect()) end
			f.GetBottom = function(self) return (select(2, self:GetRect())) end
			f.GetRight = function(self) local l, _, w = self:GetRect() return l + w end
			f.GetTop = function(self) local _, b, _, h = self:GetRect() return b + h end
			f.GetCenter = function(self) local l, b, w, h = self:GetRect() return l + w / 2, b + h / 2 end
		end
		local callbacks = EventRegistry._cb
		EventRegistry._cb = {}
		s = login({ class = "MAGE", native = true, before = function()
			forever()
			EditModeManagerFrame = frameStub("EditModeManagerFrame")
			EditModeManagerFrame:Hide()
			EditModeManagerFrame.IsSnapEnabled = function() return false end
			EditModeManagerFrame.Grid = frameStub()
			EditModeManagerFrame.Grid:Hide()
		end })
		local lem = s.ns.LibEditMode
		db = s.ns.Core.db()
		local shift, shiftWas = true, IsShiftKeyDown -- (held: a bar is moved alone; the rows are in 12.19)
		IsShiftKeyDown = function() return shift end
		b = slots(s)
		EditModeManagerFrame:Show()
		local box, names = {}, 0
		for f in pairs(lem.frameSelections) do
			if rawget(f, "home") then
				box[f.id], names = f, names + (rawget(f, "side") and 0 or 1)
				measured(f)
			end
		end
		measured(UIParent)
		expect(names == 6 and box.all_crusader and box.bar_fire_ward:IsShown() and near(place(box.bar_fire_ward)[1], 85) and count(own()) == 4, N .. "Edit Mode: the shield bar and the four others, with examples (and Crusader's frames)")
		local function frameOf(tex) for _, f in ipairs(mine()) do if rawget(f, "look") and f:IsVisible() and f.look.tex._tex == tex then return f end end end
		local k = lem.frameSelections[box.bar_fire_ward]
		k._OnDragStart(k)
		box.bar_fire_ward._pt = { "CENTER", UIParent, "CENTER", 220, 40 }
		expect(near(place(frameOf(6160021))[1], 220), N .. "the bar goes with the mouse")
		k._OnDragStop(k)
		expect(db.ownPlaces.bar_fire_ward.x == 220 and near(place(b.bar_fire_ward)[1], 220) and near(place(b.bar_fire_ward)[2], 40) and near(place(b.bar_frost_ward)[1], 85),
			N .. "let go: the game's button stands there too, the others stay")
		local side, size = lem.frameSettings[box.bar_fire_ward][1], lem.frameSettings[box.bar_fire_ward][2]
		side.set("Modern", "LEFT")
		expect(side.get() == "LEFT" and db.ownPlaces.bar_fire_ward.x == -220 and near(place(frameOf(6160021))[1], -220), N .. "Side: as far on the left")
		size.set("Modern", 150)
		expect(place(b.bar_fire_ward)[3] == 126 and place(b.bar_frost_ward)[3] == 84, N .. "its own size")
		editLayouts = { active = 1, layouts = { "Raid" } }
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		editLayouts.active = 2
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		side.set("Raid", "RIGHT")
		editLayouts.active = 1
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		expect(db.bars.bar_fire_ward.side == "LEFT" and db.ownPlaces.bar_fire_ward.x == -220 and near(place(b.bar_fire_ward)[1], -220), N .. "every layout keeps its place and its side")
		editLayouts = { active = 1, layouts = {} }

		-- the bars are magnets for each other
		s.ns.Bars.set(db, s.ns.BARS[1], "side", nil)
		s.ns.Core.resetPositions()
		local function drop(id, x, y)
			local sel = lem.frameSelections[box[id]]
			sel._OnDragStart(sel)
			box[id]._pt = { "CENTER", UIParent, "CENTER", x, y }
			sel._OnDragStop(sel)
			local at = place(box[id])
			return at[1], at[2]
		end
		local function at(id, x, y, toX, toY, what)
			local gotX, gotY = drop(id, x, y)
			expect(near(gotX, toX) and near(gotY, toY), N .. what .. " (" .. gotX .. ", " .. gotY .. ")")
		end
		drop("bar_ice_block", -400, -200) -- (out of the way)
		at("bar_fire_ward", 400, 100, 400, 100, "the game's Snap box is off: where it was dropped")
		EditModeManagerFrame.IsSnapEnabled = function() return true end
		at("bar_frost_ward", 449, 125, 458, 100, "near another bar: beside it with a gap, and level with it")
		at("bar_mana_shield", 334, 80, 342, 100, "on its other side the same")
		local x, y = drop("bar_ice_block", 454, 94)
		expect(not near(x, 458) and near(y, 100), N .. "not on one that stands there already (" .. x .. ", " .. y .. ")")
		at("bar_ice_block", 508, 60, 516, 100, "the next one in the row")
		at("bar_fire_ward", 80, -20, 85, -38, "near the side picture: inside it")
		expect(db.ownPlaces.bar_fire_ward == nil, N .. "that is where it stands at first: it goes with the group again")
		at("bar_frost_ward", 245, -50, 235, -38, "or on its other side")
		EditModeManagerFrame.IsSnapEnabled = function() return false end
		drop("bar_fire_ward", 400, 330)
		db.ownSizes.bar_fire_ward = 1.5 s.ns.Core.changed()
		EditModeManagerFrame.IsSnapEnabled = function() return true end
		at("bar_frost_ward", 480, 320, 470, 330, "a bigger one: the same gap, and their middles level")
		at("bar_frost_ward", 520, 230, 520, 230, "too far down: it does not jump")

		-- 12.19 the bars of a side are linked: drag one and they all go, the other side stays; with Shift it goes alone
		N = "12.19 "
		shift = false
		s.ns.Core.resetPositions()
		local function setting(id, name) for _, e in ipairs(lem.frameSettings[box[id]]) do if e.name:find(name) then return e end end end
		local function stands(id) local p = place(box[id]) return ("%.0f %.0f"):format(p[1], p[2]) end
		expect(setting("shield", "Linked").get() and next(db.barRows) == nil and stands("shield") == "-85 -38" and stands("bar_mana_shield") == "-143 -38" and stands("bar_fire_ward") == "85 -38"
			and stands("bar_frost_ward") == "143 -38", N .. "never moved: beside the character, two on each side")
		local function rings() return s.ns.Parser.sideDistance(db, db.barRows) end
		expect(near(rings(), 155) and stands("bar_ice_block") == "379 -38", N .. "the proc pictures begin behind the two; a third one stands on their other side, not on them")
		local sel = lem.frameSelections[box.shield]
		sel._OnDragStart(sel)
		expect(not ForeverSnapFrames[box.bar_mana_shield], N .. "what goes along is no magnet")
		box.shield._pt = { "CENTER", UIParent, "CENTER", -90, -50 }
		box.shield._OnUpdate(box.shield)
		expect(stands("bar_mana_shield") == "-148 -50" and near(place(frameOf(592058))[1], -148) and stands("bar_fire_ward") == "85 -38",
			N .. "the Ice Barrier is dragged: Mana Shield goes with the mouse too, the right side stays")
		sel._OnDragStop(sel)
		expect(stands("shield") == "-90 -50" and stands("bar_mana_shield") == "-148 -50" and stands("bar_fire_ward") == "85 -38" and box.shield._OnUpdate == nil
			and near(place(b.bar_mana_shield)[1], -90), N .. "let go: so it stays (in the game the first one that comes up is in front)")
		expect(near(rings(), 160) and place(SpellForeverAuraRoot)[3] == 320, N .. "and the proc pictures make room, the game's own buttons as well as ours")
		drop("bar_frost_ward", 200, 20)
		expect(stands("bar_frost_ward") == "200 20" and stands("bar_fire_ward") == "142 20" and stands("bar_ice_block") == "436 20" and stands("shield") == "-90 -50" and near(rings(), 212),
			N .. "the right side by its second bar: the two stay side by side, and the pictures make room")
		local R = frameOf(6160021)
		sel = lem.frameSelections[box.shield]
		sel._OnDragStart(sel)
		box.shield._pt = { "CENTER", UIParent, "CENTER", -80, -50 }
		box.shield._OnUpdate(box.shield)
		expect(stands("bar_mana_shield") == "-138 -50" and near(place(R)[1], 142), N .. "the left side again, while the right one is elsewhere")
		box.shield._pt = { "CENTER", UIParent, "CENTER", -90, -50 }
		sel._OnDragStop(sel)
		local buttons = lem.frameButtons[box.shield]
		expect(buttons[1].text == "Line up on both sides", N .. "a button in the box of every bar")
		buttons[1].click()
		expect(stands("shield") == "-90 -50" and stands("bar_fire_ward") == "90 -50" and stands("bar_frost_ward") == "148 -50" and stands("bar_ice_block") == "384 -50" and near(rings(), 160),
			N .. "both sides: the right one as far and as high as this one")

		shift = true
		drop("bar_fire_ward", 300, 100)
		shift = false
		expect(stands("bar_fire_ward") == "300 100" and stands("bar_frost_ward") == "90 -50" and stands("bar_ice_block") == "148 -50" and not setting("bar_fire_ward", "Linked").get(),
			N .. "with Shift it leaves the others, and they close up")
		drop("bar_fire_ward", 310, 110)
		drop("bar_frost_ward", 95, -50)
		expect(stands("bar_fire_ward") == "310 110" and stands("bar_ice_block") == "153 -50", N .. "from then on each is moved by itself")
		setting("bar_fire_ward", "Size").set("Modern", 150)
		setting("bar_ice_block", "Size").set("Modern", 120)
		expect(place(b.bar_fire_ward)[3] == 126 and near(place(b.bar_frost_ward)[3], 100.8) and near(place(b.bar_ice_block)[3], 100.8), N .. "a size of its own, and one for those that are linked")
		setting("bar_ice_block", "Size").set("Modern", 100, true)
		setting("bar_fire_ward", "Linked").set("Modern", true)
		expect(stands("bar_fire_ward") == "95 -50" and stands("bar_frost_ward") == "153 -50" and place(b.bar_fire_ward)[3] == 84, N .. "linked again: back in the row, as big as the others")
		setting("bar_fire_ward", "Linked").set("Modern", false)
		expect(stands("bar_fire_ward") == "95 -50" and db.ownPlaces.bar_fire_ward.x == 95 and stands("bar_frost_ward") == "95 -50", N .. "the box switched off: it stays where it is")
		drop("bar_fire_ward", 300, 100)
		expect(near(box.bar_fire_ward.home.x, 95), N .. "Reset Position of one that is alone ...")
		drop("bar_fire_ward", box.bar_fire_ward.home.x, box.bar_fire_ward.home.y)
		expect(setting("bar_fire_ward", "Linked").get() and stands("bar_frost_ward") == "153 -50", N .. "... is the row")
		drop("bar_frost_ward", box.bar_frost_ward.home.x, box.bar_frost_ward.home.y)
		expect(db.barRows.RIGHT == nil and stands("bar_fire_ward") == "85 -38" and stands("shield") == "-90 -50", N .. "and of one in the row: that side is where it was at first")

		editLayouts = { active = 1, layouts = { "Raid" } }
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		editLayouts.active = 2
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		drop("shield", -120, 10)
		editLayouts.active = 1
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		expect(stands("shield") == "-90 -50" and stands("bar_mana_shield") == "-148 -50", N .. "every layout keeps its rows")
		editLayouts = { active = 1, layouts = {} }

		-- 12.20 the proc pictures: a box for each side. Left and right go together, with Shift one alone; locked, all is one box
		N = "12.20 "
		s.ns.Core.resetPositions()
		local lua, pictures, group = {}, nil, SpellForeverOverlayGroup
		for _, f in ipairs(mine()) do if rawget(f, "slotKey") and not rawget(f, "own") then lua[f.slotKey] = f end end
		for _, c in ipairs(s.containers) do if c._slots.sf_mage_fingers_of_frost_A then pictures = c._slots end end
		local fofA, fofB = pictures.sf_mage_fingers_of_frost_A, pictures.sf_mage_fingers_of_frost_B
		measured(group)
		local function at20(f) local p = place(f) return ("%.0f %.0f"):format(p[1], p[2]) end
		local function shows(key) return lua[key]:IsShown() end
		expect(box.LEFT:IsShown() and box.RIGHT:IsShown() and box.TOP:IsShown() and box.BOTTOM:IsShown() and stands("LEFT") == "-214 0" and stands("TOP") == "0 156"
			and stands("LEFT") == at20(lua.LEFT_1) and stands("BOTTOM") == at20(lua.BOTTOM_1), N .. "Edit Mode: a box over the pictures of each side")
		expect(not ForeverSnapFrames[box.LEFT] and place(box.TOP)[3] == 240 and place(box.LEFT)[4] == 236, N .. "as big as they are, and no magnet for the group they go with")
		EditModeManagerFrame.IsSnapEnabled = function() return false end
		sel = lem.frameSelections[box.LEFT]
		sel._OnDragStart(sel)
		box.LEFT._pt = { "CENTER", UIParent, "CENTER", -300, 40 }
		box.LEFT._OnUpdate(box.LEFT)
		expect(at20(lua.LEFT_1) == "-300 40" and at20(lua.RIGHT_1) == "300 40" and stands("RIGHT") == "300 40" and at20(lua.TOP_1) == "0 156",
			N .. "the left one is dragged: the right one goes with it on the other side, the rest stays")
		sel._OnDragStop(sel)
		expect(stands("LEFT") == "-300 40" and at20(lua.RIGHT_1) == "300 40" and db.picturePlaces.RIGHT.x == 300 and at20(fofA) == "-300 40" and at20(fofB) == "300 40",
			N .. "let go: so it stays, the game's own buttons too")
		expect(at20(lua.LEFT_2) == "-382 40" and box.LEFT._OnUpdate == nil, N .. "a second proc stands further out, as before")
		expect(stands("bar_fire_ward") == "85 -38" and stands("bar_frost_ward") == "143 -38", N .. "the bars do not move for it")
		drop("TOP", 30, 260)
		expect(at20(lua.TOP_1) == "30 260" and at20(lua.BOTTOM_1) == "0 -156" and db.picturePlaces.BOTTOM == nil, N .. "top and bottom each by itself")
		shift = true
		drop("RIGHT", 200, -60)
		shift = false
		expect(at20(lua.RIGHT_1) == "200 -60" and at20(lua.LEFT_1) == "-300 40" and db.sidesApart and not setting("LEFT", "together").get(), N .. "with Shift only the right one")
		drop("LEFT", -310, 0)
		expect(at20(lua.RIGHT_1) == "200 -60" and at20(lua.LEFT_1) == "-310 0", N .. "from then on each is moved by itself")
		setting("RIGHT", "Size").set("Modern", 60)
		expect(place(lua.RIGHT_1)[4] == 142 and place(lua.LEFT_1)[4] == 236 and place(fofB)[4] == 142 and place(box.RIGHT)[3] == 118 * 0.6, N .. "each in its own size")
		setting("RIGHT", "together").set("Modern", true)
		expect(at20(lua.LEFT_1) == "-200 -60" and place(lua.LEFT_1)[4] == 142 and not db.sidesApart, N .. "together again: the other one stands opposite, as big")
		setting("LEFT", "Size").set("Modern", 100, true)
		expect(db.pictureSizes.LEFT == nil and db.pictureSizes.RIGHT == nil, N .. "the size of both, back to the group's")

		-- the whole group
		drop("bar_fire_ward", 100, -40)
		shift = true drop("bar_ice_block", 350, 200) shift = false
		local gsel = lem.frameSelections[group]
		local function dragGroup(x, y)
			gsel._OnDragStart(gsel)
			group._pt = { "CENTER", UIParent, "CENTER", x, y }
		end
		dragGroup(50, 20)
		expect(at20(lua.LEFT_1) == "-150 -40" and at20(lua.TOP_1) == "80 280", N .. "the big box: the pictures go along where they were put")
		gsel._OnDragStop(gsel)
		expect(stands("LEFT") == "-150 -40" and stands("bar_fire_ward") == "100 -40" and stands("bar_ice_block") == "350 200" and at20(fofA) == "-150 -40", N .. "not locked: bars that were moved stay")
		setting("LEFT", "Lock").set("Modern", true)
		runTimers()
		expect(db.editLocked and group:IsShown() and not box.LEFT:IsShown() and not box.bar_fire_ward:IsShown() and not box.shield:IsShown() and shows("LEFT_1") and count(own()) == 4,
			N .. "locked: one box only, and all pictures are still to be seen")
		dragGroup(60, 10)
		local blade = frameOf(6160021)
		expect(near(place(blade)[1], 110) and near(place(blade)[2], -50) and at20(lua.LEFT_1) == "-140 -50", N .. "dragged: everything goes with the mouse")
		gsel._OnDragStop(gsel)
		expect(db.barRows.RIGHT.x == 110 and db.barRows.RIGHT.y == -50 and db.ownPlaces.bar_ice_block.x == 360 and db.ownPlaces.bar_ice_block.y == 190 and at20(fofA) == "-140 -50"
			and stands("bar_fire_ward") == "110 -50" and near(place(b.bar_ice_block)[1], 360), N .. "let go: everything has moved as far")
		expect(place(group)[3] >= 2 * (200 + 59), N .. "the one box is around all pictures")
		for _, e in ipairs(lem.frameSettings[group]) do if e.name:find("Lock") then e.set("Modern", false) end end
		expect(box.LEFT:IsShown() and box.bar_fire_ward:IsShown(), N .. "unlocked: each has its box again")

		-- every layout has its own
		editLayouts = { active = 1, layouts = { "Raid" } }
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		editLayouts.active = 2
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		shift = true drop("LEFT", -400, 0) shift = false
		editLayouts.active = 1
		EventRegistry:TriggerEvent("EDIT_MODE_LAYOUTS_UPDATED", C_EditMode.GetLayouts())
		expect(stands("LEFT") == "-140 -50" and not db.sidesApart, N .. "every layout keeps the places of its pictures")
		editLayouts = { active = 1, layouts = {} }
		drop("LEFT", box.LEFT.home.x, box.LEFT.home.y)
		expect(db.picturePlaces.LEFT == nil and db.picturePlaces.RIGHT == nil and db.picturePlaces.TOP ~= nil, N .. "Reset Position: both sides are where they were at first")

		-- one side only: two charges are one behind the other there
		s.ns.Core.resetPositions()
		local function side(v) for _, e in ipairs(lem.frameSettings[group]) do if e.name == "Side pictures" then e.set("Modern", v) end end end
		local slotsOn
		for _, c in ipairs(s.containers) do if c._slots == pictures then slotsOn = c._enabled end end
		expect(at20(fofA) == "-214 0" and at20(fofB) == "214 0" and fofB.pulsableItem.spentGhost:IsShown(), N .. "both sides: one charge left, one right")
		side("RIGHT")
		expect(shows("RIGHT_1") and not shows("LEFT_1") and not box.LEFT:IsShown() and box.RIGHT:IsShown(), N .. "right only: the example too")
		expect(at20(fofA) == "214 0" and at20(fofB) == "280 0" and slotsOn.sf_mage_fingers_of_frost_A and slotsOn.sf_mage_fingers_of_frost_B
			and fofB._charges[2].minApplications == 2 and not fofB.pulsableItem.spentGhost:IsShown(), N .. "the second charge behind the first; it goes when one is used")
		expect(fofA._count and fofA._count[1]._alpha == 1 and fofB._count == nil, N .. "and how many are left is written under the first one")
		expect(pictures.sf_mage_hot_streak_B and not slotsOn.sf_mage_hot_streak_B and slotsOn.sf_mage_hot_streak_A and at20(pictures.sf_mage_hot_streak_A) == "214 0",
			N .. "a proc without charges has one picture there")
		expect(at20(pictures.sf_mage_missile_barrage_A) == "341 0", N .. "one that stood second stands behind the second charge")
		drop("RIGHT", 260, 30)
		expect(at20(fofA) == "260 30" and at20(fofB) == "326 30", N .. "moved: both")
		db.showStacks = false s.ns.Core.changed()
		expect(fofA._count[1]._alpha == 0, N .. "Stacks off: no number")
		db.showStacks = true
		side("BOTH")
		expect(at20(fofA) == "-260 30" and at20(fofB) == "260 30" and at20(pictures.sf_mage_missile_barrage_A) == "-326 30", N .. "both sides again")
		-- the game draws each where it was put: no two in one place, however the player has them (Hot Streak and Fingers of
		-- Frost, of two builds, are both next to the character)
		local MAGE_PICTURES = { "hot_streak", "fingers_of_frost", "shatter_frozen", "missile_barrage", "clearcasting", "wake_of_fire", "presence_of_mind", "wits_end" }
		local function piled()
			local on, seen, list = {}, {}, {}
			for _, c in ipairs(s.containers) do
				for key, b in pairs(c._slots) do if c._enabled[key] then on[key] = b end end
			end
			for _, id in ipairs(MAGE_PICTURES) do
				for _, half in ipairs({ "_A", "_B" }) do
					local b = on["sf_mage_" .. id .. half]
					if b then
						local where = at20(b)
						if seen[where] and seen[where] ~= id then list[#list + 1] = seen[where] .. "+" .. id end
						seen[where] = id
					end
				end
			end
			return table.concat(list, " ")
		end
		s.ns.Core.resetPositions()
		expect(piled() == "hot_streak+fingers_of_frost hot_streak+fingers_of_frost", N .. "the pictures of a mage's procs: none on another (" .. piled() .. ")")
		s.ns.Core.setRuleOverride("mage_hot_streak", "position", "TOP")
		expect(piled() == "", N .. "Hot Streak moved to the top: it finds a place of its own (" .. piled() .. ")")
		s.ns.Core.setRuleOverride("mage_hot_streak", "position", nil)
		side("RIGHT")
		expect(piled() == "hot_streak+fingers_of_frost", N .. "all on one side: the same (" .. piled() .. ")")
		side("BOTH")
		-- our own pictures (Classic Era, and the previews): the same
		local slotted = s.ns.Parser.assignSlots({ { id = "fof", at = "RIGHT", position = "BOTH", showOverlay = true, stacks = 2, rule = { splitByStacks = true } } })
		expect(slotted.RIGHT_1 and slotted.RIGHT_2 == slotted.RIGHT_1 and not slotted.LEFT_1, N .. "our own: 2/2, two on the right")
		slotted = s.ns.Parser.assignSlots({ { id = "fof", at = "RIGHT", position = "BOTH", showOverlay = true, stacks = 1, rule = { splitByStacks = true } } })
		expect(slotted.RIGHT_1 and not slotted.RIGHT_2, N .. "1/2, one is left")
		s.ns.Core.resetPositions()
		IsShiftKeyDown = shiftWas
		EditModeManagerFrame:Hide()
		N = "12.19 "
		expect(count(own()) == 0 and SpellForeverBars:GetAlpha() == 1 and not box.bar_fire_ward:IsShown(), N .. "closed: the game's buttons again")
		for _, k in ipairs({ "GetRect", "GetCenter", "GetLeft", "GetBottom", "GetRight", "GetTop" }) do UIParent[k] = nil end
		s.logout()
		EventRegistry._cb = callbacks

		-- who comes up first stands next to the character, in a fight too
		local function cast(id) s.send("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", id) end
		local function at19(id) return math.floor(place(id == "shield" and SpellForeverShield or b[id])[1] + 0.5) end
		fakeBuffs, absorb = {}, 0
		s = login({ class = "MAGE", native = true, before = forever })
		db, b = s.ns.Core.db(), slots(s)
		db.barRows = s.ns.Parser.rowsAround(db, 90, -50) s.ns.Core.changed()
		expect(at19("bar_fire_ward") == 90 and at19("bar_frost_ward") == 90 and at19("bar_mana_shield") == -90 and at19("shield") == -90, N .. "nothing is up: each would be the first")
		s.fight()
		cast(10177)
		expect(at19("bar_frost_ward") == 90 and at19("bar_fire_ward") == 148 and at19("shield") == -90, N .. "Frost Ward in a fight: next to the character")
		advance(5) cast(10225)
		expect(at19("bar_frost_ward") == 90 and at19("bar_fire_ward") == 148 and at19("bar_ice_block") == 384, N .. "Fire Ward after it: behind it")
		advance(5) cast(10193) absorb = 818 cast(13033) s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player")
		expect(at19("bar_mana_shield") == -90 and at19("shield") == -148, N .. "on the other side the same: Mana Shield came before the Ice Barrier")
		advance(10) cast(10177)
		expect(at19("bar_frost_ward") == 90, N .. "cast again while it is up: it keeps its place")
		advance(16) cast(11958)
		expect(at19("bar_frost_ward") == 90 and at19("bar_ice_block") == 148, N .. "the second has ended: the first stays, and Ice Block takes the free place")
		advance(16) cast(10225)
		expect(at19("bar_fire_ward") == 90 and at19("bar_frost_ward") == 148, N .. "all ended: the next one is the first again")
		fakeBuffs = { aura(10225, "Fire Ward", { duration = 30, expirationTime = clock + 29 }), aura(10177, "Frost Ward", { duration = 30, expirationTime = clock + 12 }) }
		s.peace() s.send("UNIT_AURA", "player") s.ns.Core.evaluate()
		expect(at19("bar_fire_ward") == 90 and at19("bar_frost_ward") == 148, N .. "after the fight the buffs say it, and nobody changes places")
		s.logout()
		local wards = fakeBuffs
		s = login({ class = "MAGE", native = true, before = function() forever() fakeBuffs = wards end })
		b = slots(s)
		expect(at19("bar_frost_ward") == 85 and at19("bar_fire_ward") == 143, N .. "after a login: in the order they were cast")
		s.logout()

		-- one is gone: the one behind it closes up; it is back: so is its place
		fakeBuffs, absorb = {}, 0
		s = login({ class = "MAGE", native = true, before = forever })
		db, b = s.ns.Core.db(), slots(s)
		local function places() return at19("shield") .. " " .. at19("bar_mana_shield") end
		local function buffs(...) fakeBuffs = { ... } s.send("UNIT_AURA", "player") runTimers() s.ns.Core.evaluate() end
		local barrier = aura(13033, "Ice Barrier", { duration = 60, expirationTime = clock + 60 })
		local manaShield = aura(10193, "Mana Shield", { duration = 60, expirationTime = clock + 60 })
		absorb = 818 buffs(barrier, manaShield)
		expect(places() == "-85 -143", N .. "Ice Barrier and Mana Shield: one behind the other")
		absorb = 0 buffs(manaShield)
		expect(places() == "-143 -85", N .. "the Ice Barrier is used up, no fight: Mana Shield takes its place")
		barrier = aura(13033, "Ice Barrier", { duration = 60, expirationTime = clock + 61 })
		absorb = 818 buffs(manaShield, barrier)
		expect(places() == "-85 -143", N .. "cast again: both have their places back")
		s.fight()
		local function struck(flag, school) s.send("UNIT_COMBAT", "player", "WOUND", flag, secretNumber(0), school) runTimers() advance(1) end
		advance(2) absorb = 400 s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player") struck("ABSORB", 1)
		expect(places() == "-85 -143", N .. "in a fight, a blow that took from the Ice Barrier: it is still there")
		advance(2) absorb = 0 s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player") advance(1) struck("ABSORB", 1)
		expect(places() == "-85 -143", N .. "the game tells of a blow late: that one took from it too")
		struck("ABSORB", 1)
		expect(places() == "-143 -85", N .. "the next one was absorbed, but not by it: it is gone, and Mana Shield takes its place")
		advance(5) cast(13033) absorb = 818 s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player")
		expect(places() == "-85 -143", N .. "cast again in the fight: both have their places back")
		advance(2) absorb = 0 s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player") struck("", 16)
		expect(places() == "-143 -85", N .. "frost gets through: no Ice Barrier any more, but Mana Shield only takes blows that are not magic")
		advance(5) cast(13033) absorb = 818 s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player")
		cast(10225) cast(10177)
		expect(at19("bar_fire_ward") == 85 and at19("bar_frost_ward") == 143, N .. "the wards on the other side")
		advance(2) struck("", 4)
		expect(at19("bar_frost_ward") == 85 and at19("bar_fire_ward") == 143, N .. "fire gets through: Fire Ward is used up")
		cast(10225)
		expect(at19("bar_fire_ward") == 85 and at19("bar_frost_ward") == 143, N .. "it has its place back")
		cast(13033) absorb = 900 s.send("UNIT_ABSORB_AMOUNT_CHANGED", "player") advance(2) struck("", 1)
		barrier = aura(13033, "Ice Barrier", { duration = 60, expirationTime = clock + 57 })
		s.peace() buffs(barrier)
		expect(at19("shield") == -85, N .. "after the fight the buffs have the last word")
		-- a profile from before there were rows
		db = s.ns.Core.db()
		db.ownPlaces = { shield = { x = -87.8, y = -50 }, bar_fire_ward = { x = 108, y = -40 }, custom_1 = { x = 0, y = 391 } }
		db.overlayPlaces = { Raid = { x = 0, y = 0, own = { bar_fire_ward = { x = 100, y = 5 } } } }
		db.barRowsV1 = nil
		s.logout()
		fakeBuffs = {}
		s = login({ class = "MAGE", native = true, before = forever, db = db })
		db = s.ns.Core.db()
		expect(db.barRows.LEFT.x == -87.8 and db.barRows.RIGHT.x == 87.8 and db.barRows.RIGHT.y == -50 and db.ownPlaces.bar_fire_ward == nil and db.ownPlaces.custom_1.y == 391,
			N .. "bars that each had a place: beside the character, where the shield bar was")
		expect(db.overlayPlaces.Raid.rows.LEFT.x == -100 and db.overlayPlaces.Raid.own.bar_fire_ward == nil, N .. "in every layout")
		s.logout()
		s = login({ class = "MAGE" }) -- (Classic Era: frames of our own)
		s.ns.Core.db().barRows = s.ns.Parser.rowsAround(s.ns.Core.db(), 90, -50) s.ns.Core.changed()
		fakeBuffs = { aura(10177, "Frost Ward", { duration = 30, expirationTime = clock + 30 }) }
		s.send("UNIT_AURA", "player") runTimers() s.ns.Core.evaluate()
		advance(3)
		fakeBuffs[2] = aura(10225, "Fire Ward", { duration = 30, expirationTime = clock + 30 })
		s.send("UNIT_AURA", "player") runTimers() s.ns.Core.evaluate()
		local era = {}
		for _, f in ipairs(mine()) do if rawget(f, "look") and f:IsVisible() then era[f.look.tex._tex] = math.floor(place(f)[1] + 0.5) end end
		expect(era[s.ns.TEX.lightning] == 90 and era[s.ns.TEX.blade] == 148, N .. "Classic Era the same")
		fakeBuffs = { fakeBuffs[2] }
		s.send("UNIT_AURA", "player") runTimers() s.ns.Core.evaluate()
		for _, f in ipairs(mine()) do if rawget(f, "look") and f:IsVisible() then era[f.look.tex._tex] = math.floor(place(f)[1] + 0.5) end end
		expect(era[s.ns.TEX.blade] == 90, N .. "and there too the second closes up")
		s.logout()
		fakeBuffs = {}
		expectNoCombatViolations(N .. "no protected call")
	end

	-- part7_11.lua]

	for _, k in ipairs(GLOBALS) do _G[k] = keep[k] end
	SlashCmdList["SPELLFOREVER"], DEFAULT_CHAT_FRAME.AddMessage = keepSlash, keepChat
	playerClassName, playerClassToken, playerStance = keepClass, keepToken, keepStance
	btn1.action, btn2.action, btn3.action = keepAction[1], keepAction[2], keepAction[3]
	inCombat, fakeBuffs, fakeDebuffs, fakeTargetDebuffs, knownSpells = false, {}, {}, {}, keepKnown
	targetExists, targetHostile, targetDead, targetHp = false, false, false, 100
end

ns.Core.resetStats()
expect(#chatErrors == 0, "ZERO unhandled runtime/event errors printed to chat across all scenarios")
do
	local logErrs = 0
	for _, line in ipairs((ns.Core.db() and ns.Core.db().log) or {}) do
		if type(line) == "string" and line:find("ERROR (", 1, true) then logErrs = logErrs + 1 end
	end
	expect(logErrs == 0, "ZERO ERROR entries in SpellForeverDB.log")
end
expectNoCombatViolations("all scenarios finished with ZERO combat violations")
print("SIM DONE")
