local ADDON, ns = ...
local P = ns.Parser
local L = ns.L
local T = ns.T

-- The game's Edit Mode (through LibEditMode in libs\LibEditMode, its own license): one box around the whole group of proc
-- pictures. The box is Overlay.group, which every picture, ring and countdown hangs from: they move together and grow
-- together. Over it are the boxes of its parts: the pictures of each side (LEFT, RIGHT, TOP, BOTTOM; the left and the right
-- ones mirror each other until one is dragged with Shift), each of the game's frames with a buff's icon in it
-- (Parser.ownPictures), the shield bar (Shield.lua) and the other bars (Bars.lua). What was never moved stays with the
-- group. The bars of a side are linked: drag one and all of that side come along, with Shift held it leaves them. With
-- `editLocked` only the group's box is there, and everything moves with it. The active proc strip has a box of its own.
-- Edit Mode is the only place where they are moved (overlayOffsetX, overlayOffsetY, picturePlaces, stripPos, ownPlaces,
-- barRows); the sizes of the group and the strip are in the Display tab too (overlayScale, stripSize). This file only
-- listens to Edit Mode. On a client without it nothing here runs.
local EditMode = {}
ns.EditMode = EditMode

local lem         -- the library, once the boxes are in Edit Mode
local group       -- the pictures
local strip       -- the active proc strip
local own = {}    -- [rule id] = the box of that buff's frame; [ns.SHIELD_BAR.id], [ns.BARS id] = a bar's; [SIDES id] = the pictures' there
local refreshing = false

-- The pictures of the group, each side a box
local SIDES = {
	{ id = "LEFT", name = "left proc picture", nameTr = "sol proc görseli" },
	{ id = "RIGHT", name = "right proc picture", nameTr = "sağ proc görseli" },
	{ id = "TOP", name = "top proc picture", nameTr = "üst proc görseli" },
	{ id = "BOTTOM", name = "bottom proc picture", nameTr = "alt proc görseli" },
}
local MIRROR = { LEFT = "RIGHT", RIGHT = "LEFT" }

local function locked() return InCombatLockdown and InCombatLockdown() or false end

-- Tenths: the smallest step of the arrow keys in Edit Mode
local function round(v) return math.floor(v * 10 + 0.5) / 10 end

local function copyPlace(from, to)
	if type(from) ~= "table" then return nil end
	to = type(to) == "table" and to or {}
	to.point, to.relPoint, to.x, to.y = from.point, from.relPoint, from.x, from.y
	return to
end

local function copyPlaces(from, to)
	to = wipe(type(to) == "table" and to or {})
	for id, at in pairs(from) do to[id] = { x = at.x, y = at.y } end
	return to
end

-- All have a place in each Edit Mode layout, as the game's own frames do. The one in use is always what the settings hold.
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
	p.own = copyPlaces(db.ownPlaces, p.own)
	p.rows = copyPlaces(db.barRows, p.rows)
	p.pictures, p.apart = copyPlaces(db.picturePlaces, p.pictures), db.sidesApart
	p.side = db.shieldSide
	p.barSides = wipe(type(p.barSides) == "table" and p.barSides or {})
	for id, bar in pairs(db.bars) do p.barSides[id] = bar.side end
end

local function onLayout(name)
	local db = ns.Core.db()
	local p = name and db.overlayPlaces[name]
	if type(p) ~= "table" then return remember(db) end
	if type(p.x) == "number" and type(p.y) == "number" then db.overlayOffsetX, db.overlayOffsetY = p.x, p.y end
	if type(p.strip) == "table" then db.stripPos = copyPlace(p.strip) end
	if type(p.own) == "table" then db.ownPlaces = copyPlaces(p.own) end
	if type(p.rows) == "table" then db.barRows = copyPlaces(p.rows) end
	if type(p.pictures) == "table" then db.picturePlaces, db.sidesApart = copyPlaces(p.pictures), p.apart == true end
	if p.side then db.shieldSide = p.side end
	if type(p.barSides) == "table" then
		for _, bar in pairs(db.bars) do bar.side = nil end
		for id, side in pairs(p.barSides) do
			db.bars[id] = db.bars[id] or {}
			db.bars[id].side = side
		end
	end
	ns.Core.changed() -- (remembers what the layout had no place for yet)
end

-- Where a box is now, from the middle of the screen
local function placeOf(box)
	local x, y = box:GetCenter()
	local mx, my = UIParent:GetCenter()
	if not (x and mx) then return end
	return round(x - mx), round(y - my)
end

-- Dropped, nudged or reset in Edit Mode: where the box is now goes into the settings. Locked together, what has a place of
-- its own goes as far.
local function onMoved()
	local x, y = placeOf(group)
	if not x then return end
	local db = ns.Core.db()
	if db.editLocked then
		local dx, dy = x - db.overlayOffsetX, y - db.overlayOffsetY
		for _, places in ipairs({ db.ownPlaces, db.barRows }) do
			for _, at in pairs(places) do at.x, at.y = round(at.x + dx), round(at.y + dy) end
		end
	end
	db.overlayOffsetX, db.overlayOffsetY = x, y
	ns.Core.changed()
end

-- Out of the row of its side, as big as it was there
local function unlink(db, box, x, y)
	if not db.ownPlaces[box.id] then db.ownSizes[box.id] = db.ownSizes.bars end
	db.ownPlaces[box.id] = { x = x, y = y }
end

-- The pictures of a side: from the middle of the group. The other side mirrors them, unless they were parted (with Shift).
local function movePictures(db, box, x, y, home)
	local side, other, group = box.side, MIRROR[box.side], P.overlaySize(db)
	local at = not home and { x = (x - db.overlayOffsetX) / group, y = (y - db.overlayOffsetY) / group } or nil
	if other and box.alone then db.sidesApart = true end
	db.picturePlaces[side] = at
	if other and not db.sidesApart then db.picturePlaces[other] = at and { x = -at.x, y = at.y } end
end

-- The same for a buff's frame. Back where it would be without a place (Reset Position): with the group again, or a bar in
-- its row.
local function onOwnMoved(box)
	local x, y = placeOf(box)
	if not x then return end
	local db = ns.Core.db()
	local home = math.abs(x - box.home.x) < 0.05 and math.abs(y - box.home.y) < 0.05
	if box.side then
		movePictures(db, box, x, y, home)
	elseif not box.bar then
		db.ownPlaces[box.id] = not home and { x = x, y = y } or nil
	elseif db.ownPlaces[box.id] and home then
		db.ownPlaces[box.id] = nil
	elseif db.ownPlaces[box.id] or box.alone then
		unlink(db, box, x, y)
	else
		db.barRows[box.bar.side] = not home and P.rowThrough(db, box.bar.side, box.nth, x, y) or nil
	end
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

local function placeOwnBox(box)
	local db, rule, nth = ns.Core.db(), box.rule, box.nth
	local x, y, size, placed, homeX, homeY
	if box.side then
		x, y, size = P.picturePlace(db, box.side)
		homeX, homeY = P.pictureHome(db, box.side)
		x, y, homeX, homeY = x + db.overlayOffsetX, y + db.overlayOffsetY, homeX + db.overlayOffsetX, homeY + db.overlayOffsetY
	else
		x, y, size, placed = P.ownPlace(db, box.id, rule.position, nth)
		homeX, homeY = P.ownHome(db, rule.position, nth, size)
	end
	if box.bar then homeX, homeY = P.barInRow(db, db.ownPlaces[box.id] and db.barRows or nil, rule.position, nth) end
	box.home.x, box.home.y = round(homeX), round(homeY)
	box.placed, box.alone = placed, nil
	box:SetScript("OnUpdate", nil)
	box:SetSize(box.w * size, box.h * size)
	box:ClearAllPoints()
	box:SetPoint("CENTER", UIParent, "CENTER", round(x), round(y))
	-- The group must not snap to a box that goes with it
	if _G.ForeverSnapFrames then _G.ForeverSnapFrames[box] = placed or nil end
end

-- The boxes that go with this one when it is dragged: the bars of its side, as long as they are linked; the pictures of the
-- other side, as long as they mirror these
local function mates(box)
	local db, list = ns.Core.db(), {}
	if box.alone then return list end
	if box.side then
		local other = not db.sidesApart and MIRROR[box.side] and own[MIRROR[box.side]]
		if other and other.wanted then list[1] = other end
	elseif box.bar and not db.ownPlaces[box.id] then
		for _, other in pairs(own) do
			if other ~= box and other.wanted and other.bar and other.bar.side == box.bar.side and not db.ownPlaces[other.id] then list[#list + 1] = other end
		end
	end
	return list
end

local function dragMates(box)
	if locked() then
		for _, other in pairs(own) do placeOwnBox(other) end
		return
	end
	local x, y = placeOf(box)
	if not x then return end
	local db, rows = ns.Core.db(), nil
	if box.bar then
		rows = { LEFT = db.barRows.LEFT, RIGHT = db.barRows.RIGHT }
		rows[box.bar.side] = P.rowThrough(db, box.bar.side, box.nth, x, y)
	end
	for _, other in ipairs(mates(box)) do
		other:ClearAllPoints()
		other:SetPoint("CENTER", UIParent, "CENTER", rows and (P.barInRow(db, rows, box.bar.side, other.nth)) or 2 * db.overlayOffsetX - x, y)
	end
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
	for _, box in pairs(own) do pcall(lem.RefreshFrameSettings, lem, box) end
	local open = lem.internal.dialog and lem.internal.dialog.selection
	if open and own[open.parent.id] == open.parent and not open.parent:IsShown() then lem.internal.dialog:Hide() end -- (locked away)
end

local syncOwn -- (below)

-- Any setting changed (Core.changed)
function EditMode.changed()
	remember(ns.Core.db())
	syncOwn()
	if lem and lem:IsInEditMode() and not refreshing then
		refreshing = true
		C_Timer.After(0, refreshBox)
	end
end

-- One setting for all of the addon, in the boxes of the group and the strip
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

-- In the box of a buff you keep up (a paladin's Seal)
local function keptInCombat(lib)
	local db = ns.Core.db()
	return {
		kind = lib.SettingType.Checkbox,
		name = T(L("Yalnız savaşta görünsün", "In a fight only")),
		desc = T(L("Savaş bitince bu çerçeve yavaşça kaybolur, savaş başlayınca geri gelir. Proc görsellerini etkilemez.",
			"After a fight this frame fades away, and it is back when the next one starts. The proc pictures do not follow it.")),
		default = false,
		get = function() return db.keptInFight == true end,
		set = function(_, v)
			if locked() then return end
			db.keptInFight = v and true or false
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

-- In every box: one for all of them
local function lockAll(lib)
	local db = ns.Core.db()
	return {
		kind = lib.SettingType.Checkbox,
		name = T(L("Hepsini kilitle", "Lock everything together")),
		desc = T(L("Kilitliyken tek kutu kalır; proc görselleri, çubuklar ve ikon çerçeveleri hepsi birlikte taşınır. Kilidi açınca her birinin yine kendi kutusu olur.",
			"Locked, there is one box only, and the proc pictures, the bars and the icon frames all move together. Unlocked, each has its own box again.")),
		default = false,
		get = function() return db.editLocked == true end,
		set = function(_, v)
			if locked() then return end
			db.editLocked = v and true or false
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

-- How the frames with a buff's icon go (one choice for all of them); choosing one shows it
local function endEffect(lib)
	local db, values = ns.Core.db(), {}
	for i, e in ipairs(ns.END_EFFECTS) do values[i] = { text = T(L(e.nameTr, e.name)), value = e.id } end
	return {
		kind = lib.SettingType.Dropdown,
		name = T(L("Bitiş efekti", "End effect")),
		desc = T(L("İkonlu çerçevelerin büyü bitince nasıl kaybolacağı. Seçince ekrandaki örnek çerçevede görürsün.",
			"How the frames with an icon go when the buff is over. Choose one and the example frame on the screen shows it.")),
		default = ns.DEFAULTS.endEffect,
		values = values,
		get = function() return db.endEffect end,
		set = function(_, v)
			if locked() then return end
			db.endEffect = v
			ns.Core.changed()
			ns.Overlay.previewEnd()
		end,
		disabled = locked,
	}
end

-- Which of the game's frames is around the icon, for this buff alone
local function frameArt(lib, box)
	local raw, values = ns.RULE_BY_ID[box.id], {}
	for _, rule in ipairs(raw and {} or ns.Core.db().customRules or {}) do
		if rule.id == box.id then raw = rule end
	end
	local home = raw and ns.ART_BY_ID[raw.art] and ns.ART_BY_ID[raw.art].icon and raw.art or "icon_light"
	for _, st in ipairs(ns.ART_STYLES) do
		if st.icon and ns.hasArt(st) then
			values[#values + 1] = { text = T((L(st.nameTr, st.name):gsub("^[^:]+: ", ""))), value = st.id }
		end
	end
	return {
		kind = lib.SettingType.Dropdown,
		name = T(L("Çerçeve", "Frame")),
		desc = T(L("Simgenin etrafındaki çerçeve, yalnız bu büyü için. Seçince ekrandaki örnekte görürsün.",
			"The frame around the icon, for this buff alone. Choose one and the example on the screen shows it.")),
		default = home,
		values = values,
		height = 320,
		get = function() return box.rule.art end,
		set = function(_, v)
			if locked() then return end
			local same = raw ~= nil and raw.art == v
			ns.Core.setRuleOverride(box.id, "art", not same and v or nil)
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
	}, {
		kind = lib.SettingType.Dropdown,
		name = T(L("Yan görseller", "Side pictures")),
		desc = T(L("İki yanda çıkan proclar yalnız bir yanda da gösterilebilir. İki atımlık bir procun (Fingers of Frost) iki görseli o yanda arka arkaya durur; biri gidince 2/2 yerine 1/2 yazar.",
			"Procs that show on both sides can be shown on one side only. The two pictures of a proc with two charges (Fingers of Frost) then stand one behind the other there; when one is used, 2/2 becomes 1/2.")),
		default = "BOTH",
		values = {
			{ text = T(L("İki yanda", "Both sides")), value = "BOTH" },
			{ text = T(L("Yalnız solda", "Left only")), value = "LEFT" },
			{ text = T(L("Yalnız sağda", "Right only")), value = "RIGHT" },
		},
		get = function() return db.sidePictures end,
		set = function(_, v)
			if locked() then return end
			db.sidePictures = v
			ns.Core.changed()
		end,
		disabled = locked,
	}, {
		kind = lib.SettingType.Checkbox,
		name = T(L("Kamerayla büyüsün", "Grow with the camera")),
		desc = T(L("Kamera yaklaşınca görseller ve çubuklar karakterle birlikte büyür ve dışarı açılır. Edit Mode açıkken asıl yerlerinde dururlar; bir ayar değişince etkisi birkaç saniye görünür.",
			"As the camera comes near, the pictures and bars grow with your character and move outward. While Edit Mode is open they stay in their own places; when a setting changes, you see what it does for a few seconds.")),
		default = true,
		get = function() return db.cameraFollow ~= false end,
		set = function(_, v, fromReset)
			if locked() then return end
			db.cameraFollow = v and true or false
			if not fromReset then ns.Camera.preview("camera") end
			ns.Core.changed()
		end,
		disabled = locked,
	}, {
		kind = lib.SettingType.Slider,
		name = T(L("Kamera uzaklığı", "Camera distance")),
		desc = T(L("Kamera bundan yakınsa büyümeye başlar. Karakter görsellere hâlâ değiyorsa artır.",
			"They start to grow when the camera is nearer than this. Raise it if your character still touches the pictures.")),
		default = ns.DEFAULTS.cameraFrom,
		minValue = 4,
		maxValue = 20,
		valueStep = 1,
		formatter = function(v) return tostring(math.floor((tonumber(v) or 0) + 0.5)) end,
		get = function() return tonumber(db.cameraFrom) or ns.DEFAULTS.cameraFrom end,
		set = function(_, v, fromReset)
			if locked() then return end
			db.cameraFrom = math.floor((tonumber(v) or ns.DEFAULTS.cameraFrom) + 0.5)
			if not fromReset then ns.Camera.preview("camera") end
			ns.Core.changed()
		end,
		disabled = function() return locked() or db.cameraFollow == false end,
	}, {
		kind = lib.SettingType.Checkbox,
		name = T(L("Kapalı mekânda açık dursun", "Further out indoors")),
		desc = T(L("Binalarda ve mağaralarda duvarlar kamerayı yaklaştırır, oyun da bunu bildirmez. Açıkken görseller oralarda baştan biraz büyük ve dışarıda durur.",
			"In buildings and caves walls push the camera nearer, and the game does not tell. With this the pictures are somewhat bigger and further out there from the start.")),
		default = true,
		get = function() return db.cameraIndoors ~= false end,
		set = function(_, v, fromReset)
			if locked() then return end
			db.cameraIndoors = v and true or false
			if not fromReset then ns.Camera.preview("indoors") end
			ns.Core.changed()
		end,
		disabled = function() return locked() or db.cameraFollow == false end,
	}, {
		kind = lib.SettingType.Slider,
		name = T(L("Binekte yukarı", "Higher on a mount")),
		desc = T(L("Binekteyken görseller ve çubuklar bu kadar yukarı çıkar, bineğin gövdesinin üstüne. 0: yerinde kalır.",
			"On a mount the pictures and bars are so much higher, above the mount's body. 0: they stay in their place.")),
		default = ns.DEFAULTS.mountLift,
		minValue = 0,
		maxValue = 150,
		valueStep = 5,
		formatter = function(v) return tostring(math.floor((tonumber(v) or 0) + 0.5)) end,
		get = function() return tonumber(db.mountLift) or ns.DEFAULTS.mountLift end,
		set = function(_, v, fromReset)
			if locked() then return end
			db.mountLift = math.floor((tonumber(v) or ns.DEFAULTS.mountLift) + 0.5)
			if not fromReset then ns.Camera.preview("mount") end
			ns.Core.changed()
		end,
		disabled = locked,
	}, endEffect(lib), lockAll(lib), onlyInCombat(lib) }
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

local function ownSize(lib, box)
	local db = ns.Core.db()
	local function key() return box.bar and not db.ownPlaces[box.id] and "bars" or box.id end
	local function sizes() return box.side and db.pictureSizes or db.ownSizes end
	return {
		kind = lib.SettingType.Slider,
		name = T(L("Boyut", "Size")),
		desc = T(box.side and L("Bu görselin boyutu; sol ve sağ birlikteyse ikisinin de. Sıfırlanınca grubun boyutuna döner.",
				"The size of this picture, and of the one on the other side if they move together. Reset, it has the group's size again.")
			or box.bar and L("Bağlı çubukların hepsinin boyutu; bağlı değilse yalnız bunun. Sıfırlanınca grubun boyutuna döner.",
				"The size of all linked bars; if this one is not linked, of it alone. Reset, it has the group's size again.")
			or L("Yalnız bu çerçevenin boyutu. Sıfırlanınca grubun boyutuna döner.",
				"The size of this frame alone. Reset, it has the group's size again.")),
		default = 100,
		minValue = 50,
		maxValue = 180,
		valueStep = 5,
		formatter = function(v) return math.floor((tonumber(v) or 0) + 0.5) .. "%" end,
		get = function() return math.floor((tonumber(sizes()[key()] or db.overlayScale) or 1) * 100 + 0.5) end,
		set = function(_, v, fromReset)
			if locked() then return end
			local size = not fromReset and math.floor((tonumber(v) or 100) + 0.5) / 100 or nil
			sizes()[key()] = size
			if MIRROR[box.side or ""] and not db.sidesApart then db.pictureSizes[MIRROR[box.side]] = size end
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

-- `bar`: { side = the side it stands on, home = the one it has at first, setSide(v), follow(box) }
local function barSide(lib, box)
	return {
		kind = lib.SettingType.Dropdown,
		name = T(L("Taraf", "Side")),
		desc = T(L("Çubuk karakterin solunda ya da sağında durur; görseli de o yana döner.",
			"The bar stands on the left or the right of your character, and its picture turns with it.")),
		default = box.bar.home,
		values = {
			{ text = T(L("Sol", "Left")), value = "LEFT" },
			{ text = T(L("Sağ", "Right")), value = "RIGHT" },
		},
		get = function() return box.bar.side end,
		set = function(_, v)
			if locked() then return end
			box.bar.setSide(v)
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

local function linked(lib, box)
	local db = ns.Core.db()
	return {
		kind = lib.SettingType.Checkbox,
		name = T(L("Yanındakilere bağlı", "Linked to its side")),
		desc = T(L("Bu taraftaki bağlı çubuklar birlikte taşınır: aynı hizada, aralarında hep aynı boşlukla. İlk açılan karakterin yanında, sonraki onun arkasında durur. Shift ile sürüklenen çubuk bağdan çıkar ve tek başına taşınır; kutuyu işaretleyince sıraya döner.",
			"The linked bars of a side are moved together: level, always with the same gap. The first one that comes up is next to your character, the next one behind it. Drag a bar with Shift held and it leaves the others and is moved alone; check this box and it is back in the row.")),
		default = true,
		get = function() return not db.ownPlaces[box.id] end,
		set = function(_, v)
			if locked() then return end
			if v then
				db.ownPlaces[box.id] = nil
			else
				local x, y = P.ownPlace(db, box.id, box.bar.side, box.nth)
				unlink(db, box, round(x), round(y))
			end
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

local function mirrored(lib, box)
	local db = ns.Core.db()
	return {
		kind = lib.SettingType.Checkbox,
		name = T(L("Sol ve sağ birlikte", "Left and right together")),
		desc = T(L("Sol ve sağ görsel birlikte taşınır: biri nereye giderse öbürü karşı yanda aynı uzaklıkta ve aynı yükseklikte durur. Shift ile sürüklenen tek başına taşınır; kutuyu işaretleyince öbürü yine onun karşısına geçer.",
			"The left and the right picture are moved together: as far out and as high as one is, the other one is on the other side. Drag one with Shift held and it is moved alone; check this box and the other one stands opposite it again.")),
		default = true,
		get = function() return not db.sidesApart end,
		set = function(_, v)
			if locked() then return end
			db.sidesApart = not v
			if v then
				local at, other = db.picturePlaces[box.side], MIRROR[box.side]
				db.picturePlaces[other] = at and { x = -at.x, y = at.y } or nil
				db.pictureSizes[other] = db.pictureSizes[box.side]
			end
			ns.Core.changed()
		end,
		disabled = locked,
	}
end

-- What a bar docks to while it is dragged: the other bars, but for those that go with it, and the side pictures of the
-- group, if it is moved alone (they make room for the rows)
local function dockOf(box, w, h)
	local db, bars, with = ns.Core.db(), {}, {}
	for _, other in ipairs(mates(box)) do with[other] = true end
	for _, other in pairs(own) do
		if other ~= box and other.bar and other.wanted and not with[other] then
			local x, y, size = P.ownPlace(db, other.id, other.rule.position, other.nth)
			bars[#bars + 1] = { x, y, size }
		end
	end
	local single = box.alone or db.ownPlaces[box.id] ~= nil
	local dock = P.barDock(db, bars, single and db.overlayEnabled ~= false)
	for _, b in ipairs(dock.boxes) do b.l, b.r, b.b, b.t = b.l + w / 2, b.r + w / 2, b.b + h / 2, b.t + h / 2 end
	local _, _, size = P.ownPlace(db, box.id, box.rule.position, box.nth)
	dock.inset = box:GetWidth() / 2 - P.barHalf(size)
	return dock
end

local function addOwnBox(lib, picture)
	local box = CreateFrame("Frame", nil, UIParent)
	box:EnableMouse(false)
	if box.SetDontSavePosition then box:SetDontSavePosition(true) end
	box.id, box.home = picture.id, { point = "CENTER", x = 0, y = 0 }
	box.rule, box.nth, box.w, box.h = picture.rule, picture.nth, picture.w or 236, picture.h or 118
	box.bar, box.side, box.follow = picture.bar, picture.side, picture.follow
	placeOwnBox(box)
	lib:AddFrame(box, onOwnMoved, box.home, "Spell Forever: " .. T(L(picture.rule.nameTr, picture.rule.name)))
	ns.Snap.attach(lib, box, box.bar and function(w, h) return dockOf(box, w, h) end or nil)
	local settings = { ownSize(lib, box), lockAll(lib) }
	if box.bar then
		settings = { barSide(lib, box), ownSize(lib, box), linked(lib, box), lockAll(lib) }
	elseif MIRROR[box.side or ""] then
		settings = { ownSize(lib, box), mirrored(lib, box), lockAll(lib) }
	elseif not box.side then
		settings = { ownSize(lib, box), lockAll(lib) }
		if not picture.row then
			table.insert(settings, 2, frameArt(lib, box))
			table.insert(settings, 3, endEffect(lib))
		end
		if box.rule.kept then table.insert(settings, 4, keptInCombat(lib)) end
	end
	lib:AddFrameSettings(box, settings)
	if box.bar then
		lib:AddFrameSettingsButtons(box, { {
			text = T(L("Karakterin iki yanına diz", "Line up on both sides")),
			click = function()
				if locked() then return end
				ns.Bars.lineUp(ns.Core.db(), box.bar.side)
				ns.Core.changed()
			end,
		} })
	end
	lib:AddFrameSettingsButtons(box, { {
		text = T(L("Spell Forever ayarları", "Spell Forever settings")),
		click = function() ns.UI.openTab(box.side and 4 or box.bar and 5 or box.rule.custom and 3 or 1) end,
	} })
	-- What is in it goes with the mouse, and so do the boxes that are linked to it
	local sel = lib.frameSelections[box]
	local start = sel:GetScript("OnDragStart")
	sel:SetScript("OnDragStart", function(...)
		if locked() then return start(...) end
		box.alone = IsShiftKeyDown() or nil
		local with = mates(box)
		for _, other in ipairs(with) do _G.ForeverSnapFrames[other] = nil end -- (no magnets for what goes along)
		start(...)
		box.follow(box)
		for _, other in ipairs(with) do other.follow(other) end
		if with[1] then box:SetScript("OnUpdate", dragMates) end
	end)
	own[picture.id] = box
	return box
end

-- A box for the pictures of each side, for each buff's frame that can show and for each bar, while Edit Mode is open
syncOwn = function()
	if not lem then return end
	local db = ns.Core.db()
	for _, box in pairs(own) do box.wanted = false end
	local function want(picture)
		local box = own[picture.id] or addOwnBox(lem, picture)
		box.rule, box.nth, box.bar, box.follow, box.wanted = picture.rule, picture.nth, picture.bar, picture.follow, true
		box.w, box.h = picture.w or 236, picture.h or 118
		placeOwnBox(box)
	end
	if lem:IsInEditMode() and db.enabled ~= false then
		if db.overlayEnabled ~= false then
			local shown = P.sideOf(db, "BOTH")
			for _, side in ipairs(SIDES) do
				if shown == "BOTH" or side.id == shown or not MIRROR[side.id] then
					local upright = MIRROR[side.id] ~= nil
					want({ id = side.id, side = side.id, w = upright and 118 or 240, h = upright and 236 or 120,
						rule = { name = side.name, nameTr = side.nameTr, position = side.id },
						follow = function(box) ns.Overlay.follow(side.id, box) end })
				end
			end
			for _, picture in ipairs(ns.Core.ownPictures()) do
				picture.follow = function(box) ns.Overlay.follow(picture.id, box) end
				if picture.row then picture.w, picture.h = ns.RUNE_ROW.w, ns.RUNE_ROW.h end
				want(picture)
			end
		end
		local class, size = ns.Core.playerClass(), ns.SHIELD_BAR
		local function wantBar(id, name, nameTr, nth, bar)
			want({ id = id, nth = nth, w = size.w, h = size.h, rule = { name = name, nameTr = nameTr, position = bar.side }, bar = bar, follow = bar.follow })
		end
		if ns.Shield.enabled(db, class) then
			wantBar(size.id, size.name, size.nameTr, 1, {
				side = db.shieldSide, home = ns.DEFAULTS.shieldSide,
				setSide = function(v) ns.Shield.setSide(db, v) end,
				follow = ns.Shield.follow,
			})
		end
		for _, shown in ipairs(ns.Bars.shown(db, class) or {}) do
			wantBar(shown.id, shown.bar.name, shown.bar.nameTr, shown.nth, {
				side = shown.side, home = shown.bar.side or "RIGHT",
				setSide = function(v) ns.Bars.set(db, shown.bar, "side", v) end,
				follow = function(box) ns.Bars.follow(shown.id, box) end,
			})
		end
	end
	for _, box in pairs(own) do box:SetShown(box.wanted and not db.editLocked) end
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
			if box.parent.home then placeOwnBox(box.parent) end
		end)
		-- The frames that go with the group do so while it is dragged; their boxes come back when it is let go
		lib.frameSelections[group]:HookScript("OnDragStart", function()
			if locked() then return end
			ns.Camera.stopPreview()
			local db = ns.Core.db()
			for _, box in pairs(own) do
				if not box.placed then
					box:Hide()
				elseif db.editLocked and box.wanted then -- (it has a place of its own, and goes along all the same)
					local x, y = P.ownPlace(db, box.id, box.rule.position, box.nth)
					box:ClearAllPoints()
					box:SetPoint("CENTER", group, "CENTER", x - db.overlayOffsetX, y - db.overlayOffsetY)
					box.follow(box)
				end
			end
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
				places[name] = { x = from.x, y = from.y, strip = copyPlace(from.strip), own = from.own and copyPlaces(from.own), rows = from.rows and copyPlaces(from.rows),
					pictures = from.pictures and copyPlaces(from.pictures), apart = from.apart, side = from.side }
				if type(from.barSides) == "table" then
					places[name].barSides = {}
					for id, side in pairs(from.barSides) do places[name].barSides[id] = side end
				end
			end
		end)
		lib:RegisterCallback("rename", function(old, new)
			local places = ns.Core.db().overlayPlaces
			places[new], places[old] = places[old], nil
		end)
		lib:RegisterCallback("delete", function(name) ns.Core.db().overlayPlaces[name] = nil end)
		local function onOpen(on)
			ns.Core.setEditMode(on)
			syncOwn()
		end
		lib:RegisterCallback("enter", function() onOpen(true) end)
		lib:RegisterCallback("exit", function() onOpen(false) end)
	end)
	if not ok then ns.Core.log("ERROR (Edit Mode): " .. tostring(err)) end
end
