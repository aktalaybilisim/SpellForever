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

local FIELDS = { Text = true, TabSystem = true, NineSlice = true, Bg = true, TitleText = true, CloseButton = true, Icon = true, Applications = true }
local frameStub
local function frameMethod(k)
	if k == "SetScript" then return function(self, ev, fn) self["_" .. ev] = fn end end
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
	if k == "CreateTexture" or k == "CreateFontString" or k == "CreateMaskTexture" then return function() return frameStub() end end
	if k == "SetText" then return function(self, s) self._text = s end end
	if k == "SetTexture" then return function(self, t) self._tex = t end end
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
	if k == "SetFont" then return function(self, _, size) self._fontSize = size end end
	if k == "SetFontObject" then return function(self, f) self._fontObj = f end end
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
		local fn = frameMethod(k)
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
issecretvalue = function(v) return v == SECRET_TOKEN or v == SECRET_STR or v == SECRET_NUM end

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
expect(ns.Core.db().rules.mage_fingers_of_frost.art == "blizz_molten", "Mage Fire Set assigns distinct WoW Molten Core arc to 2nd side skill")
expect(ns.Core.db().rules.mage_missile_barrage.art == "blizz_arcane", "Mage Fire Set keeps 3rd side skill visually distinct")
expect(ns.Core.db().rules.mage_shatter_frozen.art == "blizz_top_impact", "Mage Fire Set assigns authentic WoW Impact top arch to Frostbite")
expect(ns.Core.applySpecSet("MAGE", "frost") == true, "1-click Mage Frost Spec Set applies cleanly")
expect(ns.Core.db().rules.mage_shatter_frozen.art == "blizz_top_rime", "Mage Frost Set assigns authentic WoW Rime frost top arch to Frostbite")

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
	fakeBuffs = {}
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
		Parser = ns.Parser, Glow = ns.Glow, RULES = ns.RULES, TEX = ns.TEX,
		CROWN_FOR_ART = ns.CROWN_FOR_ART, SIDE_FOR_CROWN = ns.SIDE_FOR_CROWN,
		ART_BY_ID = ns.ART_BY_ID, hasNativeBlizzOverlays = ns.hasNativeBlizzOverlays,
		resolveArtTexture = ns.resolveArtTexture, isIconFrame = ns.isIconFrame, placeBuffIcon = ns.placeBuffIcon, Core = ns.Core,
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
		expect(math.abs(p[1] + 410) < 0.01 and math.abs(p[2] - 222) < 0.01 and p[3] == 354 and bar.durationText._fontSize == 33,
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

	local enumList = { spellbookBtn, clickUnitBtn, neuronBtn }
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
	expect(st.enum == 1, "EnumerateFrames fallback found Neuron wildcard *macrotext1 button while rejecting SpellBook & click-cast unit frame")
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
		return n == 20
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
	expect(near(L1[1], -92.16 - 59) and L1[3] == 118 and L1[4] == 236 and near(R3[1], 92.16 + 152 + 71) and R3[3] == 142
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
	expect(shown() == "LEFT_1 RIGHT_1" and near(place(pictures.LEFT_1)[1], -80 - 92.16 * 0.8 - 47), "a proc shows at the new place and size")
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

		db.stripEnabled = false
		ns.Core.changed()
		expect(not strip:IsShown(), "Show Proc Strip off: no strip and no box")
		db.stripEnabled, db.overlayEnabled = true, false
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
		for _, f in pairs(box) do if f:IsShown() then count = count + 1 end end
		expect(count == 2, "a buff with wings stays in the group")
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
	expect(old.overlayScaleBase == 1.5 and l2[3] == math.floor(118 * 1.5 * 1.1 + 0.5) and near(l2[1], 50 - (144 + 114) - l2[3] / 2)
		and near(t2[2], -20 + 150 + 90) and near(f2._pt[4], -12) and near(f2._pt[5], 14) and p2.LEFT_2.badge.timer._fontObj._fontSize == 30,
		"a profile with its own Scale from before: nothing on the screen changes")
	expect(#chatErrors == 0 and old.overlaySpread == 200 and old.timerSize == 30, "nor do its settings")
	old.overlayScale = 0.75
	n2.Core.changed()
	expect(near(place(p2.LEFT_1)[1], 50 - 72 - place(p2.LEFT_1)[3] / 2) and near(g2._pt[4], 50) and p2.LEFT_2.badge.timer._fontObj._fontSize == 15,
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
		Parser = ns.Parser, Glow = ns.Glow, RULES = ns.RULES, TEX = ns.TEX,
		CROWN_FOR_ART = ns.CROWN_FOR_ART, SIDE_FOR_CROWN = ns.SIDE_FOR_CROWN,
		ART_BY_ID = ns.ART_BY_ID, hasNativeBlizzOverlays = ns.hasNativeBlizzOverlays,
		resolveArtTexture = ns.resolveArtTexture, isIconFrame = ns.isIconFrame,
		placeBuffIcon = ns.placeBuffIcon, Core = ns.Core, isSecret = ns.isSecret,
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
		_G.C_Texture = { GetAtlasInfo = function() return { file = 1 } end }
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

		n.UI.openTab(6)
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
		"SpellForeverMain", "SpellForeverMinimapButton", "SpellForeverPreviewBar", "SpellForeverOverlayGroup", "SpellForeverOverlayRoot",
		"SpellForeverProcStrip" }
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
		C_StringUtil = { CreateNumericRuleFormatter = function() return { AddBreakpoint = function() end } end }
		CreateFrame = function(ftype, name, parent, template)
			if ftype ~= "AuraContainer" then return keep.CreateFrame(ftype, name, parent, template) end
			local c = frameStub(name, parent)
			c._slots, c._enabled, c._switched = {}, {}, 0
			c.SetUnit, c.SetEnabled, c.SetEditModePreviewEnabled = function() end, function() end, function() end
			c.UpdateAllAuras = function() end
			c.SetAuraSlotEnabled = function(self, key, on) self._enabled[key], self._switched = on, self._switched + (inCombat and 1 or 0) end
			c.AddAuraSlot = function(self, key, _, opts)
				local b, bar = frameStub(key, self), frameStub()
				for _, k in ipairs({ "durationBar", "customTexture", "ghostTexture", "buffIcon", "durationMask", "durationText", "durationBg" }) do bar[k] = frameStub() end
				bar.durationBar.GetStatusBarTexture = function() return frameStub() end
				bar._parent = b
				b.pulsableItem = { applicationBar = bar, spentGhost = frameStub() }
				b.SetApplicationBar, b.SetDurationBar, b.SetDurationText = function() end, function() end, function() end
				b:Hide() -- (the game shows a slot while its aura is there)
				self._slots[key] = b
				opts.initializeFrame(b)
				return b
			end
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
		for _, f in ipairs(files) do assert(loadfile(dir .. "/" .. f))(ADDON, s.ns) end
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
				for key, b in pairs(c._slots) do b:SetShown(key:find("sf_" .. rule .. "_", 1, true) == 1) end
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

	-- 12.7 One line in the chat the first time the game's own tracked buffs are hidden with something in them
	do
		local icon, viewer
		local function cdm()
			icon, viewer = frameStub("FakeTrackedBuff"), frameStub("BuffIconCooldownViewer")
			icon.cooldownID, icon.isActive = 1, false
			viewer.itemFramePool = { EnumerateActive = function() local n = 0 return function() n = n + 1 return n == 1 and icon or nil end end }
			BuffIconCooldownViewer, GetCVarBool = viewer, function() return true end
			C_CooldownViewer = { GetCooldownViewerCooldownInfo = function() return { spellID = 999999 } end } -- (no rule knows it)
		end
		local function lines()
			local n = 0
			for _, m in ipairs(chat) do if m:find("Cooldown Manager", 1, true) and m:find("Display", 1, true) then n = n + 1 end end
			return n
		end
		local db = { lang = "en" }
		chat = {}
		local s = login({ class = "MAGE", db = db, before = cdm })
		expect(viewer:GetAlpha() == 0 and lines() == 0, "12.7 the game's tracked buffs are hidden by default; nothing in them yet, so nothing is said")
		icon.isActive = true
		s.ns.Core.evaluate()
		expect(lines() == 1, "12.7 a buff there that nobody can see now: one line says so, and where to switch it")
		s.ns.Core.evaluate()
		s.logout()
		s = login({ class = "MAGE", db = db, before = cdm })
		icon.isActive = true
		s.ns.Core.evaluate()
		expect(lines() == 1, "12.7 it is said once, also after /reload")
		s.logout()
		s = login({ class = "MAGE", db = { lang = "en", hideBlizzardCdm = false }, before = cdm })
		icon.isActive = true
		s.ns.Core.evaluate()
		expect(viewer:GetAlpha() == 1 and lines() == 1, "12.7 switched off: they stay, and there is nothing to say")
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
		local function top(class)
			local best
			for _, r in ipairs(s.ns.RULES) do if r.class == class and (not best or (r.priority or 0) > (best.priority or 0)) then best = r end end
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
