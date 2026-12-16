local ADDON, ns = ...
local L = ns.L
local T = ns.T

-- The game's Edit Mode (through LibEditMode in libs\LibEditMode, its own license): one box around the whole group of proc
-- pictures. The box is Overlay.group, which every picture, ring and countdown hangs from: they move together and grow
-- together, and none of them can be moved alone. Its place and size are the Display tab's own settings (overlayOffsetX,
-- overlayOffsetY, overlayScale). The active proc strip has a box of its own (stripPos, stripSize). This file only listens
-- to Edit Mode. On a client without it nothing here runs.
local EditMode = {}
ns.EditMode = EditMode

local lem         -- the library, once the boxes are in Edit Mode
local group       -- the pictures
local strip       -- the active proc strip
local refreshing = false

local function locked() return InCombatLockdown and InCombatLockdown() or false end

-- Tenths: the smallest step of the arrow keys in Edit Mode
local function round(v) return math.floor(v * 10 + 0.5) / 10 end

local function copyPlace(from, to)
	if type(from) ~= "table" then return nil end
	to = type(to) == "table" and to or {}
	to.point, to.relPoint, to.x, to.y = from.point, from.relPoint, from.x, from.y
	return to
end

-- Both have a place in each Edit Mode layout, as the game's own frames do. The one in use is always what the settings hold.
local function remember(db)
	local layout = lem and lem:GetActiveLayoutName() -- (nil until the game has told)
	if not layout then return end
	local p = db.overlayPlaces[layout]
	if type(p) ~= "table" then
		p = {}
		db.overlayPlaces[layout] = p
	end
	p.x, p.y = db.overlayOffsetX, db.overlayOffsetY
	p.strip = copyPlace(db.stripPos, p.strip)
end

local function onLayout(name)
	local db = ns.Core.db()
	local p = name and db.overlayPlaces[name]
	if type(p) ~= "table" then return remember(db) end
	if type(p.x) == "number" and type(p.y) == "number" then db.overlayOffsetX, db.overlayOffsetY = p.x, p.y end
	if type(p.strip) == "table" then db.stripPos = copyPlace(p.strip) end
	ns.Core.changed() -- (remembers what the layout had no place for yet)
end

-- Dropped, nudged or reset in Edit Mode: where the box is now goes into the settings
local function onMoved()
	local x, y = group:GetCenter()
	local mx, my = UIParent:GetCenter()
	if not (x and mx) then return end
	local db = ns.Core.db()
	db.overlayOffsetX, db.overlayOffsetY = round(x - mx), round(y - my)
	ns.Core.changed()
end

-- The strip hangs by the side its icons stand on: that side stays where it is when its size changes
local function keepStrip(db)
	local l, b, w, h = strip:GetRect()
	local mx, my = UIParent:GetCenter()
	if not (l and mx) then return end
	local side = (db.stripAlign == "LEFT" or db.stripAlign == "RIGHT") and db.stripAlign or "CENTER"
	local x = side == "LEFT" and l or side == "RIGHT" and l + w or l + w / 2
	db.stripPos = { point = side, relPoint = "CENTER", x = round(x - mx), y = round(b + h / 2 - my) }
end

local function onStripMoved()
	keepStrip(ns.Core.db())
	ns.Core.changed()
end

-- Edit Mode's own X and Y follow a change made elsewhere. Not while the mouse is down: it may be on the size slider,
-- which the library builds again here.
local function refreshBox()
	if IsMouseButtonDown and IsMouseButtonDown("LeftButton") then
		C_Timer.After(0.2, refreshBox)
		return
	end
	refreshing = false
	pcall(lem.RefreshFrameSettings, lem, group)
	pcall(lem.RefreshFrameSettings, lem, strip)
end

-- Any setting changed (Core.changed)
function EditMode.changed()
	remember(ns.Core.db())
	if lem and lem:IsInEditMode() and not refreshing then
		refreshing = true
		C_Timer.After(0, refreshBox)
	end
end

-- One setting for all of the addon, in both boxes
local function onlyInCombat(lib)
	local db = ns.Core.db()
	return {
		kind = lib.SettingType.Checkbox,
		name = T(L("Sadece savaşta göster", "Show only in combat")),
		desc = T(L("Ayar penceresindeki ayarın aynısı: proc görselleri, proc çubuğu ve buton parlamaları birlikte uyar.",
			"The same setting as in the settings window: the proc pictures, the proc strip and the button glows all follow it.")),
		default = false,
		get = function() return db.combatOnly == true end,
		set = function(_, v)
			if locked() then return end
			db.combatOnly = v and true or false
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

local function groupSettings(lib)
	local db = ns.Core.db()
	return { {
		kind = lib.SettingType.Slider,
		name = T(L("Boyut", "Size")),
		desc = T(L("Görseller, aralarındaki boşluklar ve süre yazıları birlikte büyür ya da küçülür.",
			"The pictures, the gaps between them and the countdowns grow and shrink together.")),
		default = 100,
		minValue = 50,
		maxValue = 180,
		valueStep = 5,
		formatter = function(v) return math.floor((tonumber(v) or 0) + 0.5) .. "%" end,
		get = function() return math.floor((tonumber(db.overlayScale) or 1) * 100 + 0.5) end,
		set = function(_, v, fromReset)
			if locked() then return end
			db.overlayScale = math.floor((tonumber(v) or 100) + 0.5) / 100
			if fromReset then db.overlayScaleBase = 1 end
			ns.Core.changed()
		end,
		disabled = locked,
	}, onlyInCombat(lib) }
end

local function stripSettings(lib)
	local db = ns.Core.db()
	local sizes = {}
	for i, s in ipairs(ns.STRIP_SIZES) do sizes[i] = { text = T(L(s.nameTr, s.name)), value = s.id } end
	-- Alignment goes first: Reset To Default takes them in this order, so the size then changes around the middle
	return { {
		kind = lib.SettingType.Dropdown,
		name = T(L("Hizalama", "Alignment")),
		desc = T(L("Simgeler kutunun bu yanında durur, yenileri oradan eklenir.",
			"The icons stand on this side of the box, and new ones are added from there.")),
		default = "CENTER",
		values = {
			{ text = T(L("Sol", "Left")), value = "LEFT" },
			{ text = T(L("Orta", "Center")), value = "CENTER" },
			{ text = T(L("Sağ", "Right")), value = "RIGHT" },
		},
		get = function() return db.stripAlign end,
		set = function(_, v)
			if locked() then return end
			db.stripAlign = v
			keepStrip(db) -- the box stays, the icons go to the other side of it
			ns.Core.changed()
		end,
		disabled = locked,
	}, {
		kind = lib.SettingType.Dropdown,
		name = T(L("Boyut", "Size")),
		desc = T(L("Simgelerin boyutu.", "The size of the icons.")),
		default = ns.DEFAULTS.stripSize,
		values = sizes,
		get = function() return db.stripSize end,
		set = function(_, v)
			if locked() then return end
			db.stripSize = v
			ns.Core.changed()
		end,
		disabled = locked,
	}, onlyInCombat(lib) }
end

function EditMode.init()
	local lib = ns.LibEditMode
	group, strip = ns.Overlay and ns.Overlay.group, ns.Overlay and ns.Overlay.strip
	if lem or not (group and strip and ns.Snap and lib and lib.AddFrame and lib.SettingType and EditModeManagerFrame) then return end
	local ok, err = pcall(function()
		lib:AddFrame(group, onMoved, { point = "CENTER", x = 0, y = 0 }, "Spell Forever")
		ns.Snap.attach(lib, group)
		-- It is a big box in the middle of the screen: under the others', so they can all still be clicked
		lib.frameSelections[group]:SetFrameStrata("LOW")
		-- A number typed in its X or Y box: the library moves the frame in a fight too, and does not tell
		hooksecurefunc(lib.internal, "MoveParentToPoint", function(_, box)
			if not locked() then return end
			if box.parent == group then ns.Overlay.putBack() end
			if box.parent == strip then ns.Overlay.restoreStripPosition(ns.Core.db().stripPos) end
		end)
		-- Its X and Y boxes show the number as it comes out of the arithmetic: -3.0517578125e-05 in the middle of the screen
		hooksecurefunc(lib.internal.dialog.Coords, "Update", function(coords)
			for _, box in ipairs({ coords.XEditBox, coords.YEditBox }) do
				box.value = round(box.value)
				box:SetText(box.value)
			end
		end)
		lib:AddFrameSettings(group, groupSettings(lib))
		local first = ns.DEFAULTS.stripPos
		lib:AddFrame(strip, onStripMoved, { point = first.point, x = first.x, y = first.y },
			T(L("Spell Forever: proc çubuğu", "Spell Forever: proc strip")))
		ns.Snap.attach(lib, strip)
		lib:AddFrameSettings(strip, stripSettings(lib))
		for _, frame in ipairs({ group, strip }) do
			lib:AddFrameSettingsButtons(frame, { {
				text = T(L("Spell Forever ayarları", "Spell Forever settings")),
				click = function() ns.UI.openTab(4) end,
			} })
		end
		lem = lib
		lib:RegisterCallback("layout", onLayout)
		lib:RegisterCallback("create", function(name, _, source)
			-- The library takes the last layout for the new one, but the game puts account layouts before the characters':
			-- `name` may be an old one, with a place of its own
			local places = ns.Core.db().overlayPlaces
			local from = source and places[source]
			if type(from) == "table" and places[name] == nil then
				places[name] = { x = from.x, y = from.y, strip = copyPlace(from.strip) }
			end
		end)
		lib:RegisterCallback("rename", function(old, new)
			local places = ns.Core.db().overlayPlaces
			places[new], places[old] = places[old], nil
		end)
		lib:RegisterCallback("delete", function(name) ns.Core.db().overlayPlaces[name] = nil end)
		lib:RegisterCallback("enter", function() ns.Core.setEditMode(true) end)
		lib:RegisterCallback("exit", function() ns.Core.setEditMode(false) end)
	end)
	if not ok then ns.Core.log("ERROR (Edit Mode): " .. tostring(err)) end
end
