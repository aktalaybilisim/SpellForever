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
	if k == "CreateTexture" or k == "CreateFontString" or k == "CreateAnimationGroup" or k == "CreateMaskTexture" then return function() return frameStub() end end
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
	GetActionInfo, GetMacroSpell, GetMacroBody, GetActionText, GetMacroIndexByName = origGAI, origGMS, origGMB, origGAT, origGMIBN
	ns.Glow.scanButtons()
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
