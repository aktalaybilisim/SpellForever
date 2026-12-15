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
	end end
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
EditModeManagerFrame = frameStub("EditModeManagerFrame")
EditModeManagerFrame:Show()
ns.Core.syncBlizzardCdmVisibility()
expect(BuffIconCooldownViewer:GetAlpha() == 1, "Blizzard BuffIconCooldownViewer restores alpha=1 while Edit Mode is open")
EditModeManagerFrame:Hide()
ns.Core.syncBlizzardCdmVisibility()
expect(BuffIconCooldownViewer:GetAlpha() == 0, "Blizzard BuffIconCooldownViewer hides again after Edit Mode closes")
EditModeManagerFrame = nil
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

-- Cross-class Visual Overlay Picker: 4 tabs (30 native WoW + 23 custom VFX)
ns.UI.openRuleArtPicker("mage_fingers_of_frost")
expect(_G.SpellForeverArtPicker and _G.SpellForeverArtPicker:IsShown() == true, "Visual Overlay Picker opens for Mage Fingers of Frost")
expect(#_G.SpellForeverArtPicker.allCards == 53, "Picker exposes all 53 overlays across 4 tabs (30 native WoW + 23 custom)")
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
expect(ns.Core.isPreviewDragGuide() == false, "Live preview hides strip drag guide by default for spotless screenshots")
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
	-- Toggle strip drag guide on & verify strip becomes draggable
	ns.Core.togglePreviewDragGuide()
	expect(ns.Core.isPreviewDragGuide() == true, "Move Strip button enables drag guide cleanly on demand")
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
		resolveArtTexture = ns.resolveArtTexture,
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
	expect(fofA.btn._appCfg.minApplications == 1 and fofB.btn._appCfg.minApplications == 2, "Fingers of Frost splits stacks natively: 1 stack = Left, 2 stacks = Right")
	expect(fofA.btn.pulsableItem.spentGhost:IsShown() == false and fofB.btn.pulsableItem.spentGhost:IsShown() == true, "Fingers of Frost 2nd stack fades into dimmed spentGhost silhouette when 1 charge is cast")

	local frzA = tCont._slots["sf_mage_shatter_frozen_A"]
	expect(frzA ~= nil and frzA.filter == "HARMFUL", "Frozen Target (Frostbite/Nova) registers on TARGET HARMFUL AuraContainer")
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
