local ADDON, ns = ...
local P = ns.Parser
local T = ns.T
local L = ns.L

-- Center-screen Spell Activation Overlay renderer (Left, Right, Top, Bottom sculpted energy arcs)
-- + crisp pixel-preset Draggable Active Proc Strip (Small / Medium / Large, no blurry SetScale).
local Overlay = {}
ns.Overlay = Overlay

local FONT = "Fonts\\ARIALN.TTF"
local NUM_FONT = "Fonts\\FRIZQT__.TTF"
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local ROUND_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local STRIP_MAX = 6

local group           -- the box around the whole group: all of it hangs from here, Edit Mode moves this one frame
local root            -- non-secure center overlay anchor (in the middle of the group)
local slotFrames = {} -- LEFT, RIGHT, TOP, BOTTOM, and those in ownFrames
local ownFrames = {}  -- [rule id] = the game's frame with that buff's icon in it: a place and a size of its own
local strip           -- active proc strip
local stripSlots = {} -- 1..STRIP_MAX

local activeSlots = {}
local activeList = {}
local currentSettings = {}
local animTime = 0
local slotBirth = {}  -- [slotKey] = { id, t } for crisp pop-in animation
local textGrow = 1    -- the group's size as the countdowns see it (Parser.overlaySize)
local pendingPlace = false -- a place or size set in a fight, for after it
local placeX, placeY = 0, 0 -- where the group was last put
local editing = false -- the game's Edit Mode is open

local function makeFont(name, size, r, g, b, flags, fontFile, shX, shY)
	local f = CreateFont(name)
	f:SetFont(fontFile or FONT, size, flags or "THICKOUTLINE")
	f:SetTextColor(r, g, b)
	if f.SetShadowColor then f:SetShadowColor(0, 0, 0, 1) end
	if f.SetShadowOffset then f:SetShadowOffset(shX or 2, shY or -2) end
	return f
end

local F_TIMER     = makeFont("SpellForeverOvTimer", 22, 1, 0.96, 0.78, "THICKOUTLINE", NUM_FONT, 2, -2)
local F_TIMER_URG = makeFont("SpellForeverOvTimerUrg", 25, 1, 0.25, 0.18, "THICKOUTLINE", NUM_FONT, 2, -2)
local F_STACK     = makeFont("SpellForeverOvStack", 15, 1, 0.88, 0.20, "THICKOUTLINE", NUM_FONT, 1, -1)
local F_KEY       = makeFont("SpellForeverOvKey", 12, 0.94, 0.98, 1, "OUTLINE", NUM_FONT, 1, -1)
local F_HINT      = makeFont("SpellForeverOvHint", 12, 1, 0.86, 0.30, "OUTLINE", FONT, 1, -1)
local F_STRIP_T   = makeFont("SpellForeverStripTimer", 14, 1, 1, 1, "OUTLINE", NUM_FONT, 1, -1)
local F_STRIP_K   = makeFont("SpellForeverStripKey", 9, 0.92, 0.97, 1, "OUTLINE", FONT, 1, -1)
local F_STRIP_S   = makeFont("SpellForeverStripStack", 10, 1, 0.88, 0.20, "OUTLINE", NUM_FONT, 1, -1)

local capSize, capSizeBig = 24, 38 -- the little button behind a key: beside a countdown, and where there is none

local function applyTimerFonts(settings)
	local s = settings or currentSettings
	local _, grow = P.overlaySize(s)
	local sz = math.max(14, math.min(40, math.floor((s.timerSize or 22) + 0.5)))
	local function px(v) return math.max(5, math.floor(v * grow + 0.5)) end
	F_TIMER:SetFont(NUM_FONT, px(sz), "THICKOUTLINE")
	F_TIMER_URG:SetFont(NUM_FONT, px(sz + 3), "THICKOUTLINE")
	F_STACK:SetFont(NUM_FONT, px(math.max(12, math.floor(sz * 0.68 + 0.5))), "THICKOUTLINE")
	F_KEY:SetFont(NUM_FONT, px(math.max(10, math.floor(sz * 0.55 + 0.5))), "OUTLINE")
	capSize, capSizeBig = px(sz * 1.1), px(sz * 1.75)
	F_HINT:SetFont(FONT, px(12), "OUTLINE")
	return px(sz)
end

local function formatOverlayTimer(rem)
	local raw = P.formatTimer(rem)
	return raw ~= "" and (raw .. "s") or ""
end

-- Strict aspect-ratio safety across all pictures (shared with Data.lua):
-- LEFT / RIGHT (1:2 vertical slots) ONLY use vertical Arc_*.tga textures (never squish a 2:1 crown sideways!).
-- TOP / BOTTOM (2:1 horizontal slots) ONLY use horizontal Crown_*.tga textures.
local CROWN_FOR_ART = ns.CROWN_FOR_ART or {}
local SIDE_FOR_CROWN = ns.SIDE_FOR_CROWN or {}

local SLOT_KEYS = {
	"LEFT_1", "RIGHT_1",
	"LEFT_2", "RIGHT_2",
	"LEFT_3", "RIGHT_3",
	"TOP_1", "TOP_2",
	"BOTTOM_1", "BOTTOM_2",
	-- (rule.quiet: Parser.quietPlace)
	"LEFT_Q1", "RIGHT_Q1", "LEFT_Q2", "RIGHT_Q2",
	"TOP_Q1", "TOP_Q2", "BOTTOM_Q1", "BOTTOM_Q2",
}
-- Alternate BOTH-pair badge sides across layers so concurrent side procs never collide:
--   Layer 1 -> LEFT_1,  Layer 2 -> RIGHT_2,  Layer 3 -> LEFT_3
local RENDER_ORDER = {
	"LEFT_1", "RIGHT_2", "LEFT_3",
	"TOP_1", "TOP_2",
	"BOTTOM_1", "BOTTOM_2",
	"RIGHT_1", "LEFT_2", "RIGHT_3",
	"LEFT_Q1", "LEFT_Q2", "RIGHT_Q1", "RIGHT_Q2",
	"TOP_Q1", "TOP_Q2", "BOTTOM_Q1", "BOTTOM_Q2",
}

local function slotKind(slotKey)
	if slotKey:sub(1, 4) == "LEFT" then return "LEFT", tonumber(slotKey:sub(6)) or 1 end
	if slotKey:sub(1, 5) == "RIGHT" then return "RIGHT", tonumber(slotKey:sub(7)) or 1 end
	if slotKey:sub(1, 3) == "TOP" then return "TOP", tonumber(slotKey:sub(5)) or 1 end
	return "BOTTOM", tonumber(slotKey:sub(8)) or 1
end

local function texForArt(art, slotKey)
	local side = slotKind(slotKey)
	if ns.resolveArtTexture then
		return ns.resolveArtTexture(art, side)
	end
	if side == "TOP" or side == "BOTTOM" then
		local ck = CROWN_FOR_ART[art] or "crown_frostfire"
		return ns.TEX[ck] or ns.TEX.crown_frostfire
	end
	local sk = SIDE_FOR_CROWN[art] or art
	return ns.TEX[sk] or ns.TEX.arcane
end

-- `own`: the id of the rule whose icon it holds, for a picture with a place of its own
local function createSlotFrame(slotKey, own)
	local side, layer = slotKind(slotKey)
	local f = CreateFrame("Frame", nil, root)
	f:EnableMouse(false)
	local isHoriz = (side == "TOP" or side == "BOTTOM")
	f.isHoriz = isHoriz
	f.slotKey = not own and slotKey or nil
	f.own = own
	f.side = side
	f.layer = layer
	f.quiet = slotKey:find("_Q", 1, true) ~= nil
	f:SetSize(isHoriz and 244 or 122, isHoriz and 122 or 244)

	-- Faint full-length silhouette behind the draining active energy arc (visible during timed drain)
	local ghostTex = f:CreateTexture(nil, "BACKGROUND")
	ghostTex:SetAllPoints(f)
	ghostTex:SetBlendMode("BLEND")
	if side == "RIGHT" then
		ghostTex:SetTexCoord(1, 0, 0, 1)
	elseif side == "BOTTOM" then
		ghostTex:SetTexCoord(0, 1, 1, 0)
	end
	ghostTex:Hide()
	f.ghostTex = ghostTex

	-- The buff's own icon, behind the hole of its frame
	if own then
		f.buffIcon = f:CreateTexture(nil, "BORDER")
		local ok, cd = pcall(ns.newIconSwipe, f)
		f.swipe = ok and cd or nil
		f:SetFrameStrata(ns.ICON_FRAME_STRATA)
	end

	-- Primary active energy arc (drains smoothly as remaining duration shrinks!)
	local tex = f:CreateTexture(nil, "ARTWORK")
	tex:SetAllPoints(f)
	tex:SetBlendMode("BLEND")
	if side == "RIGHT" then
		tex:SetTexCoord(1, 0, 0, 1)
	elseif side == "BOTTOM" then
		tex:SetTexCoord(0, 1, 1, 0)
	end
	f.tex = tex

	-- Secondary bright pulse layer (follows the exact same drain clip as tex!)
	local pulseTex = f:CreateTexture(nil, "OVERLAY")
	pulseTex:SetAllPoints(tex)
	pulseTex:SetBlendMode("ADD")
	if side == "RIGHT" then
		pulseTex:SetTexCoord(1, 0, 0, 1)
	elseif side == "BOTTOM" then
		pulseTex:SetTexCoord(0, 1, 1, 0)
	end
	f.pulseTex = pulseTex

	-- Soft feathered drain mask (eliminates harsh rectangular clip edges on side arcs & top crowns!)
	if f.CreateMaskTexture and ns.TEX then
		local mask = f:CreateMaskTexture()
		if mask then
			local mTex = isHoriz and ns.TEX.mask_h or ns.TEX.mask_v
			if mTex then
				pcall(mask.SetTexture, mask, mTex, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			end
			mask:SetAllPoints(f)
			mask:Hide()
			f.drainMask = mask
			f.maskAttached = false
		end
	end

	-- Clean floating text badge (crisp countdown + tight dark Timer_Pill halo + optional keybind / stance hint)
	local badge = CreateFrame("Frame", nil, f)
	badge:EnableMouse(false)
	badge:SetFrameLevel(f:GetFrameLevel() + 10)
	f.badge = badge -- (its place: layoutBadge)

	local timer = badge:CreateFontString(nil, "OVERLAY")
	timer:SetFontObject(F_TIMER)
	timer:SetPoint("CENTER", badge, "CENTER", 0, 0)
	badge.timer = timer

	local timerBg = badge:CreateTexture(nil, "BACKGROUND")
	timerBg:SetTexture(ns.TEX and ns.TEX.timer_pill or WHITE8)
	timerBg:SetVertexColor(1, 1, 1, 0.80)
	timerBg:Hide()
	badge.timerBg = timerBg

	local stack = badge:CreateFontString(nil, "OVERLAY")
	stack:SetFontObject(F_STACK)
	badge.stack = stack

	local key = badge:CreateFontString(nil, "OVERLAY")
	key:SetFontObject(F_KEY)
	badge.key = key

	-- The action button it is bound to, small: the game's frame with the spell in it, so that the key does not read as a
	-- number of seconds. A client without the frame has the key in brackets.
	local atlases = _G.C_Texture
	local function has(name) return atlases and atlases.GetAtlasInfo and atlases.GetAtlasInfo(name) and name end
	local rim = has("UI-HUD-ActionBar-IconFrame-c60") or has("UI-HUD-ActionBar-IconFrame")
	if rim then
		local cap = badge:CreateTexture(nil, "ARTWORK", nil, 2)
		cap:SetAtlas(rim, false)
		cap:Hide()
		local icon = badge:CreateTexture(nil, "ARTWORK", nil, 1)
		icon:SetPoint("TOPLEFT", cap, "TOPLEFT", 1, -1)
		icon:SetPoint("BOTTOMRIGHT", cap, "BOTTOMRIGHT", -1, 1)
		icon:SetTexCoord(0.10, 0.90, 0.10, 0.90)
		icon:Hide()
		-- (the frame's corners are cut off: the game's own mask cuts the icon with them)
		if badge.CreateMaskTexture and icon.AddMaskTexture and has("UI-HUD-ActionBar-IconFrame-Mask") then
			local mask = badge:CreateMaskTexture()
			mask:SetAtlas("UI-HUD-ActionBar-IconFrame-Mask", false)
			mask:SetPoint("CENTER", cap, "CENTER", 0, 0)
			icon:AddMaskTexture(mask)
			badge.capMask = mask
		end
		badge.cap, badge.capIcon = cap, icon
		-- Its cooldown, with the game's own number: in a fight only the game knows the seconds
		local okCd, cd = pcall(ns.newIconSwipe, badge)
		if okCd and cd then
			cd:SetReverse(false)
			cd:SetDrawEdge(false)
			cd:SetHideCountdownNumbers(false)
			cd:SetPoint("TOPLEFT", cap, "TOPLEFT", 3, -3)
			cd:SetPoint("BOTTOMRIGHT", cap, "BOTTOMRIGHT", -3, 3)
			cd:Hide()
			badge.capWait = cd
			local above = CreateFrame("Frame", nil, badge) -- (the key is not under the shadow)
			above:EnableMouse(false)
			above:SetAllPoints(badge)
			above:SetFrameLevel(cd:GetFrameLevel() + 2)
			key:SetParent(above)
		end
	end

	local hint = badge:CreateFontString(nil, "OVERLAY")
	hint:SetFontObject(F_HINT)
	badge.hint = hint

	-- (what its end draws on: ns.drawEnd)
	f.ending = { frame = f, tex = f.tex, icon = f.buffIcon, upright = own ~= nil }
	f:Hide()
	return f
end

-- Stacks, key and stance hint: around the countdown, or around the badge's middle when there is none. A key that stands
-- alone there (`keyAlone`) is as big as a countdown.
local function layoutLabels(badge, hasTimer, keyAlone)
	local stack, key, hint, g = badge.stack, badge.key, badge.hint, textGrow
	badge.hasTimer, badge.keyAlone = hasTimer, keyAlone
	stack:ClearAllPoints()
	key:ClearAllPoints()
	hint:ClearAllPoints()
	local cap = badge.cap
	if cap then
		local size, on = keyAlone and capSizeBig or capSize, (key:GetText() or "") ~= ""
		key:SetFontObject(keyAlone and F_TIMER or F_KEY)
		if keyAlone and (key:GetStringWidth() or 0) > size - 6 then key:SetFontObject(F_STACK) end -- (a long one, SF10)
		cap:SetSize(size, size)
		if badge.capMask then badge.capMask:SetSize(size * 64 / 45, size * 64 / 45) end -- (its hole is 45 of 64)
		cap:SetShown(on)
		badge.capIcon:SetShown(on)
		cap:ClearAllPoints()
		key:SetPoint("CENTER", cap, "CENTER", 0, 0)
	else
		key:SetFontObject(keyAlone and F_TIMER or F_KEY)
	end
	local at, gap = cap or key, cap and 12 or 4 -- (what stands in its place)
	badge.timerBg:ClearAllPoints()
	badge.timerBg:SetPoint("TOPLEFT", badge.timer, "TOPLEFT", -10 * g, 4 * g)
	badge.timerBg:SetPoint("BOTTOMRIGHT", badge.timer, "BOTTOMRIGHT", 10 * g, -4 * g)
	if hasTimer then
		stack:SetPoint("BOTTOM", badge.timer, "TOP", 0, 2 * g)
		at:SetPoint("LEFT", badge.timer, "RIGHT", gap * g, 0)
		hint:SetPoint("TOP", badge.timer, "BOTTOM", 0, -2 * g)
	elseif keyAlone then
		stack:SetPoint("BOTTOM", at, "TOP", 0, 2 * g)
		at:SetPoint("CENTER", badge, "CENTER", 0, 0)
		hint:SetPoint("TOP", at, "BOTTOM", 0, -2 * g)
	else
		stack:SetPoint("BOTTOM", badge, "CENTER", 0, 2 * g)
		at:SetPoint("CENTER", badge, "CENTER", 0, 0)
		hint:SetPoint("TOP", badge, "CENTER", 0, -8 * g)
	end
end

-- The spell cools down (`id`, else nil): the little button is grey under the game's countdown and the key goes into its
-- corner, as on the action bar
local function showWait(badge, id)
	local cd, key = badge.capWait, badge.key
	if not cd then return end
	local run = id and ns.cooldownRun or 0
	if badge.waitId == id and badge.waitRun == run then return end
	local was = badge.waitId
	badge.waitId, badge.waitRun = id, run
	if id and badge.cap:IsShown() then
		local set = false
		if C_Spell and C_Spell.GetSpellCooldownDuration and cd.SetCooldownFromDurationObject then
			local ok, left = pcall(C_Spell.GetSpellCooldownDuration, id, true) -- (true: without the global one)
			set = ok and left ~= nil and pcall(cd.SetCooldownFromDurationObject, cd, left)
		end
		if not set and C_Spell and C_Spell.GetSpellCooldown then
			local ok, info = pcall(C_Spell.GetSpellCooldown, id)
			set = ok and type(info) == "table" and pcall(cd.SetCooldown, cd, info.startTime, info.duration)
		elseif not set and _G.GetSpellCooldown then
			local ok, start, length = pcall(_G.GetSpellCooldown, id)
			set = ok and pcall(cd.SetCooldown, cd, start, length)
		end
		local number = cd.GetCountdownFontString and cd:GetCountdownFontString()
		if number then number:SetFontObject(badge.keyAlone and F_TIMER or F_KEY) end
		cd:SetShown(set and true or false)
		badge.capIcon:SetDesaturated(true)
		key:SetFontObject(F_KEY)
		key:ClearAllPoints()
		key:SetPoint("TOPRIGHT", badge.cap, "TOPRIGHT", -1, 1)
		key:SetShown(badge.keyAlone and true or false) -- (no room for both on the small one)
	else
		cd:Hide()
		badge.capIcon:SetDesaturated(false)
		key:Show()
		if was then layoutLabels(badge, badge.hasTimer, badge.keyAlone) end
	end
end

-- The badge sits over the outer edge of its picture, in the group's size
local function layoutBadge(f)
	local badge, side, g = f.badge, f.side, textGrow
	local out = (f.layer >= 2) and 12 * g or 0
	badge:SetSize(120 * g, 28 * g)
	badge:ClearAllPoints()
	if f.quiet then
		badge:SetPoint("TOP", f, "BOTTOM", 0, 14 * g)
	elseif side == "LEFT" then
		badge:SetPoint("TOP", f, "BOTTOM", -out, 14 * g)
	elseif side == "RIGHT" then
		badge:SetPoint("TOP", f, "BOTTOM", out, 14 * g)
	elseif side == "TOP" then
		badge:SetPoint("BOTTOM", f, "TOP", 0, -18 * g)
	else
		badge:SetPoint("TOP", f, "BOTTOM", 0, 18 * g)
	end
	if badge.hasTimer == nil then badge.hasTimer = not f.own end
	layoutLabels(badge, badge.hasTimer, badge.keyAlone)
end

local function placeGroup(x, y)
	placeX, placeY = x, y
	group:ClearAllPoints()
	group:SetPoint("CENTER", UIParent, "CENTER", x, y)
end

-- Where Parser.ownPlace says. One that was never moved hangs from the group, and goes with it while it is dragged.
local function placeOwn(f)
	local s = currentSettings
	local id = f.twinOf or f.own
	local x, y, size, placed = P.ownPlace(s, id, f.side, ns.Core.ownRank(id))
	if f.twinOf then x = P.twinPlace(s, x, size) end
	local w, h = math.floor(236 * size + 0.5), math.floor(118 * size + 0.5)
	f:SetSize(w, h)
	f.baseW, f.baseH = w, h
	f:ClearAllPoints()
	local rule = ns.RULE_BY_ID and ns.RULE_BY_ID[f.own]
	if rule and rule.kept then -- (it stands still when the camera comes near: AuraEngine.lua, placeKept)
		if f:GetParent() ~= UIParent then
			f:SetParent(UIParent)
			f:SetFrameStrata(ns.ICON_FRAME_STRATA)
		end
		if placed then
			f:SetPoint("CENTER", UIParent, "CENTER", x, y)
		else
			f:SetPoint("CENTER", group, "CENTER", x - (s.overlayOffsetX or 0), y - (s.overlayOffsetY or 0))
		end
	elseif placed then
		f:SetPoint("CENTER", ns.Camera.view(), "CENTER", x, y)
	else
		f:SetPoint("CENTER", ns.Camera.middle(), "CENTER", x - (s.overlayOffsetX or 0), y - (s.overlayOffsetY or 0))
	end
	ns.placeBuffIcon(f.buffIcon, f, w)
	layoutBadge(f)
	local scale = size / P.overlaySize(s)
	f.badge:SetScale(scale) -- (its texts have the group's size)
	-- The countdown stands in the icon, over the game's cooldown shadow
	f.ending.w, f.ending.h = w, h
	f.badge.timer:ClearAllPoints()
	f.badge.timer:SetPoint("CENTER", f, "CENTER", 2.5 * w / 256 / scale, -1.5 * w / 256 / scale)
	f.timeSize = ns.iconTimeSize(s, w) / scale
	if f.swipe then ns.placeIconSwipe(f.swipe, f, w) end
end

-- The countdown of a frame: in its icon the seconds alone, rounded up as the game does; else beside its picture
local function writeTimer(f, rem, urgent, on)
	local text = ""
	if on and f.own then
		text = type(rem) == "number" and rem > 0 and (rem < 100 and format("%d", math.ceil(rem)) or format("%dm", math.floor(rem / 60 + 0.5))) or ""
	elseif on then
		text = formatOverlayTimer(rem)
	end
	if f._lastTimerStr == text and f._lastUrg == urgent then return text end
	f._lastTimerStr, f._lastUrg = text, urgent
	local timer = f.badge.timer
	timer:SetFontObject(urgent and F_TIMER_URG or F_TIMER)
	if f.own then timer:SetFont(NUM_FONT, f.timeSize, "THICKOUTLINE") end
	timer:SetText(text)
	f.badge.timerBg:SetShown(text ~= "" and not f.own)
	return text
end

local function ownFrame(id, side, twinOf)
	local f = ownFrames[id]
	if not f then
		f = createSlotFrame("TOP_1", id)
		f.twinOf = twinOf
		ownFrames[id], slotFrames[id] = f, f
		f.side = nil
	end
	if f.side ~= side then
		f.side = side -- (the countdown is on its outer edge)
		placeOwn(f)
	end
	return f
end

-- The box is there in Edit Mode only (else other addons' frames would snap to something nobody sees), and only while
-- there are pictures to move
local function showBox()
	group:SetShown(editing and currentSettings.enabled ~= false and currentSettings.overlayEnabled ~= false)
end

-- The pictures of one side: the first one with its middle at x, y from the middle of `frame`, the others further out (side
-- pictures 76 px and 10% taller each, crowns 74 px, so the countdowns never collide)
local function placeSide(side, frame, x, y, scale)
	local upright = side == "LEFT" or side == "RIGHT"
	local out = (side == "LEFT" or side == "BOTTOM") and -1 or 1
	local gap, first = math.floor((upright and 76 or 74) * scale + 0.5), nil
	for k = 1, upright and 3 or 2 do
		local mult = 1 + (k - 1) * 0.10
		local w = math.floor((upright and 118 or 240) * scale * mult + 0.5)
		local h = math.floor((upright and 236 or 120) * scale * mult + 0.5)
		local f, deep = slotFrames[side .. "_" .. k], upright and w or h
		first = first or deep
		local away = out * ((k - 1) * gap + (deep - first) / 2)
		f:SetSize(w, h)
		f.baseW, f.baseH = w, h
		f:ClearAllPoints()
		f:SetPoint("CENTER", frame, "CENTER", x + (upright and away or 0), y + (upright and 0 or away))
		f.badge:SetScale(scale / P.overlaySize(currentSettings)) -- (its texts have the group's size)
	end
	for k = 1, 2 do
		local f = slotFrames[side .. "_Q" .. k]
		local homeX, homeY = P.picturePlace(currentSettings, side)
		local qx, qy, w, h = P.quietPlace(side, homeX, homeY, scale, k - 1)
		f:SetSize(w, h)
		f.baseW, f.baseH = w, h
		f:ClearAllPoints()
		f:SetPoint("CENTER", frame, "CENTER", x + qx - homeX, y + qy - homeY)
		f.badge:SetScale(scale / P.overlaySize(currentSettings))
	end
end

-- Places the whole group: each side where it was put (Parser.picturePlace), from the group's one place and in its size
local function positionSlots(settings)
	if not root then return end
	local s = settings or currentSettings
	local _, grow = P.overlaySize(s)
	textGrow = grow
	local timerPx = applyTimerFonts(s)

	placeGroup(s.overlayOffsetX or 0, s.overlayOffsetY or 0)
	for _, side in ipairs({ "LEFT", "RIGHT", "TOP", "BOTTOM" }) do placeSide(side, root, P.picturePlace(s, side)) end
	for _, key in ipairs(SLOT_KEYS) do layoutBadge(slotFrames[key]) end
	for _, f in pairs(ownFrames) do placeOwn(f) end

	-- The box is around the four pictures that Edit Mode shows: where they stand at first, or, when it is the only box, where
	-- they are. Outer rings come out of it.
	local w, h = 0, 0
	for _, side in ipairs({ "LEFT", "RIGHT", "TOP", "BOTTOM" }) do
		local x, y = (s.editLocked and P.picturePlace or P.pictureHome)(s, side)
		local f = slotFrames[side .. "_1"]
		w, h = math.max(w, math.abs(x) + f.baseW / 2), math.max(h, math.abs(y) + f.baseH / 2)
	end
	group:SetSize(2 * w, 2 * h + timerPx)
	showBox()
end

-- ---------------------------------------------------------------------------------------------
-- Crisp pixel-preset Active Proc Strip (Small / Medium / Large, never blurred via SetScale)

local function stripPreset(sizeId)
	for _, p in ipairs(ns.STRIP_SIZES) do
		if p.id == sizeId then return p end
	end
	return ns.STRIP_SIZES[2]
end

local function createStripSlot(index)
	local btn = CreateFrame("Frame", nil, strip, BackdropTemplateMixin and "BackdropTemplate" or nil)
	btn:EnableMouse(false)

	local bg = btn:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints(btn)
	bg:SetTexture(WHITE8)
	bg:SetVertexColor(0.05, 0.06, 0.10, 0.90)
	btn.bg = bg

	local icon = btn:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", btn, "TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 5)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	btn.icon = icon

	-- School-colored border lines (crisp 2px frame)
	local rim = {}
	for k = 1, 4 do
		local t = btn:CreateTexture(nil, "OVERLAY")
		t:SetTexture(WHITE8)
		rim[k] = t
	end
	rim[1]:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
	rim[1]:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
	rim[1]:SetHeight(2)
	rim[2]:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
	rim[2]:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
	rim[2]:SetHeight(2)
	rim[3]:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)
	rim[3]:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 0)
	rim[3]:SetWidth(2)
	rim[4]:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, 0)
	rim[4]:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", 0, 0)
	rim[4]:SetWidth(2)
	btn.rim = rim

	-- Micro remaining-time bar along bottom of tile
	local barBg = btn:CreateTexture(nil, "ARTWORK")
	barBg:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 2, 2)
	barBg:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 2)
	barBg:SetHeight(3)
	barBg:SetTexture(WHITE8)
	barBg:SetVertexColor(0.10, 0.10, 0.14, 0.95)
	btn.barBg = barBg

	local barFill = btn:CreateTexture(nil, "OVERLAY")
	barFill:SetPoint("BOTTOMLEFT", barBg, "BOTTOMLEFT", 0, 0)
	barFill:SetHeight(3)
	barFill:SetTexture(WHITE8)
	btn.barFill = barFill

	-- Subtle dark center scrim so bold countdown numerals pop cleanly even over bright ice/holy icons
	local scrim = btn:CreateTexture(nil, "ARTWORK", nil, 2)
	scrim:SetPoint("TOPLEFT", icon, "TOPLEFT", 0, 0)
	scrim:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 0, 0)
	scrim:SetTexture(WHITE8)
	scrim:SetVertexColor(0, 0, 0, 0.38)
	scrim:Hide()
	btn.scrim = scrim

	local timer = btn:CreateFontString(nil, "OVERLAY")
	timer:SetFontObject(F_STRIP_T)
	timer:SetPoint("CENTER", icon, "CENTER", 0, 0)
	btn.timer = timer

	local key = btn:CreateFontString(nil, "OVERLAY")
	key:SetFontObject(F_STRIP_K)
	key:SetPoint("TOPLEFT", icon, "TOPLEFT", 1, -1)
	btn.key = key

	local stack = btn:CreateFontString(nil, "OVERLAY")
	stack:SetFontObject(F_STRIP_S)
	stack:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 0)
	btn.stack = stack

	btn:Hide()
	return btn
end

function Overlay.layoutStrip(settings)
	if not strip then return end
	local s = settings or currentSettings
	local preset = stripPreset(s.stripSize)
	local sz, pad = preset.icon, preset.pad

	strip:SetSize(STRIP_MAX * (sz + pad) + pad, sz + pad * 2)
	F_STRIP_T:SetFont(NUM_FONT, preset.font + 1, "OUTLINE")
	F_STRIP_K:SetFont(FONT, math.max(9, preset.font - 4), "OUTLINE")
	F_STRIP_S:SetFont(NUM_FONT, math.max(10, preset.font - 3), "OUTLINE")

	for i = 1, STRIP_MAX do
		local slot = stripSlots[i]
		slot:SetSize(sz, sz)
		slot:ClearAllPoints()
		slot:SetPoint("LEFT", strip, "LEFT", pad + (i - 1) * (sz + pad), 0)
	end
end

function Overlay.restoreStripPosition(pos)
	if not strip then return end
	local p = type(pos) == "table" and pos or ns.DEFAULTS.stripPos
	strip:ClearAllPoints()
	strip:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 0, p.y or -135)
end

-- ---------------------------------------------------------------------------------------------
-- Animation OnUpdate (only active while overlays or strip items are showing -> 0 CPU when idle!)

local function setMaskAttached(f, want)
	local mask = f.drainMask
	if not mask then return false end
	if want then
		if not f.maskAttached then
			if f.tex.AddMaskTexture then pcall(f.tex.AddMaskTexture, f.tex, mask) end
			if f.pulseTex.AddMaskTexture then pcall(f.pulseTex.AddMaskTexture, f.pulseTex, mask) end
			f.maskAttached = true
		end
		mask:Show()
		return true
	else
		if f.maskAttached then
			if f.tex.RemoveMaskTexture then pcall(f.tex.RemoveMaskTexture, f.tex, mask) end
			if f.pulseTex.RemoveMaskTexture then pcall(f.pulseTex.RemoveMaskTexture, f.pulseTex, mask) end
			f.maskAttached = false
		end
		mask:Hide()
		return false
	end
end

-- Smoothly clips the primary glowing arc proportionally to remaining duration (`frac` in [0.05..1.0]),
-- preferring soft-feathered MaskTexture (no sharp guillotine line!) with TexCoord fallback.
local function applyDrainClip(f, frac, useDrain)
	local side = f.side or "LEFT"
	local fullW = f.baseW or (f.isHoriz and 240 or 118)
	local fullH = f.baseH or (f.isHoriz and 120 or 236)
	local u0, u1 = (side == "RIGHT") and 1 or 0, (side == "RIGHT") and 0 or 1
	local flipped = side == "BOTTOM" and not f.own
	local v0, v1 = flipped and 1 or 0, flipped and 0 or 1

	if not useDrain or not frac or frac >= 0.995 then
		setMaskAttached(f, false)
		f.ghostTex:Hide()
		if not f._drainClean or f._drainSide ~= side or f._drainFlip ~= flipped then
			f.tex:ClearAllPoints()
			f.tex:SetAllPoints(f)
			f.tex:SetTexCoord(u0, u1, v0, v1)
			f.pulseTex:SetTexCoord(u0, u1, v0, v1)
			f._drainClean = true
			f._drainSide = side
			f._drainFlip = flipped
		end
		return
	end

	f._drainClean = false
	local p = math.max(0.14, math.min(1.0, frac))
	f.ghostTex:Show()

	-- Preferred path: feathered MaskTexture keeps tex at 100% full coords and fades the drain edge organically!
	if f.drainMask and f.tex.AddMaskTexture then
		if f._drainSide ~= side or f._drainFlip ~= flipped then
			f.tex:ClearAllPoints()
			f.tex:SetAllPoints(f)
			f.tex:SetTexCoord(u0, u1, v0, v1)
			f.pulseTex:SetTexCoord(u0, u1, v0, v1)
			f._drainSide = side
			f._drainFlip = flipped
		end
		setMaskAttached(f, true)
		local mask = f.drainMask
		mask:ClearAllPoints()
		if not f.isHoriz then
			local clipH = math.max(12, fullH * p)
			mask:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
			mask:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
			mask:SetHeight(clipH)
		else
			local clipW = math.max(24, fullW * p)
			mask:SetPoint("TOP", f, "TOP", 0, 0)
			mask:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
			mask:SetWidth(clipW)
		end
		return
	end

	-- Fallback path (minimal environments without CreateMaskTexture): direct TexCoord clip
	f.tex:ClearAllPoints()
	if not f.isHoriz then
		local clipH = math.max(4, fullH * p)
		f.tex:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
		f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
		f.tex:SetHeight(clipH)
		local vTop = 1.0 - p
		f.tex:SetTexCoord(u0, u1, vTop, 1)
		f.pulseTex:SetTexCoord(u0, u1, vTop, 1)
	else
		local clipW = math.max(8, fullW * p)
		f.tex:SetPoint("TOP", f, "TOP", 0, 0)
		f.tex:SetPoint("BOTTOM", f, "BOTTOM", 0, 0)
		f.tex:SetWidth(clipW)
		local uLeft = 0.5 - p * 0.5
		local uRight = 0.5 + p * 0.5
		f.tex:SetTexCoord(uLeft, uRight, v0, v1)
		f.pulseTex:SetTexCoord(uLeft, uRight, v0, v1)
	end
end

-- A picture that goes fades out instead of vanishing at once; a frame with an icon goes with the player's effect
local showing = false -- the last render had something to show
local stillOn = {}     -- [rule id] of every proc that is on now
local examplesNow = false

-- Only a proc that is over fades: an example, or a picture that only moves or changes, goes at once

local function leave(f)
	if f:IsShown() and not f.leaving then
		f.leaving = GetTime()
		if f.own then
			f.badge:Hide()
			if f.swipe then f.swipe:Hide() end
		end
	end
end

local function stay(f)
	if f.leaving then ns.clearEnd(f.ending) end
	f.leaving, f.comesBack = nil, nil
	f:SetAlpha(1)
end

local function gone(f)
	f:Hide()
	stay(f)
end

local function dismiss(f)
	if f.actId and not f.example and not stillOn[f.actId] then leave(f) else gone(f) end
end

-- Whether one is still fading
local function fadeLeaving(now)
	local any = false
	for _, f in pairs(slotFrames) do
		if f.leaving then
			if f:IsShown() and ns.drawEnd(f.ending, now - f.leaving, currentSettings.endEffect) then
				any = true
			elseif f.comesBack and f:IsShown() then
				stay(f) -- (it was only shown in Edit Mode how it goes)
				f.badge:Show()
				f._swipeEnd = nil
			else
				gone(f)
			end
		end
	end
	return any
end

local function onOverlayUpdate(_, elapsed)
	animTime = animTime + (elapsed or 0.016)
	local s = currentSettings
	local baseAlpha = s.overlayAlpha or 0.90
	local now = GetTime()
	local urgency = s.urgencySeconds or 2.5
	local useDrain = s.overlayDrain ~= false
	if not fadeLeaving(now) and not showing then
		root:SetScript("OnUpdate", nil)
		return
	end

	for slotKey, act in pairs(activeSlots) do
		local f = slotFrames[slotKey]
		if f and f:IsShown() and not f.leaving then
			local birth = slotBirth[act.id] or slotBirth[slotKey]
			local age = birth and (now - birth.t) or 1.0
			local rem = act.remaining or 0
			local frac = nil
			local noTimer = (act.rule and act.rule.noTimer == true)
			if act._expires and not act.frozen then
				rem = math.max(0, act._expires - now)
				if act.loopDrain and act.duration and act.duration > 0 and rem <= 0.05 then
					act._expires = now + act.duration
					rem = act.duration
				end
				act.remaining = rem
				act.urgent = rem > 0 and rem <= urgency
				if act.duration and act.duration > 0 then
					frac = rem / act.duration
				end
			end

			local isSpentDim = (act.spentRight == true and act.at == "BOTH" and f.side == "RIGHT")
			-- (a frame with an icon in it stays whole to the end: it is a thing, not a glow)
			local slotDrain = (not isSpentDim) and (not act.noDrain) and (not noTimer) and (not f.own) and useDrain
			applyDrainClip(f, slotDrain and frac or nil, slotDrain)

			-- Crisp pop-in alpha + vibrant breathing pulse (spent stack dims softly into desaturated ghost!)
			if isSpentDim then
				if f.tex.SetDesaturated then f.tex:SetDesaturated(true) end
				f.tex:SetVertexColor(0.78, 0.88, 1.0, baseAlpha * 0.34)
				f.pulseTex:SetVertexColor(1, 1, 1, 0)
			else
				if f.tex.SetDesaturated then f.tex:SetDesaturated(false) end
				local speed = act.urgent and 3.8 or 1.55
				local pulse = f.pressAgain and 0.90 or 0.90 + 0.10 * math.sin(animTime * speed)
				local fadeIn = math.max(0.20, math.min(1.0, age / 0.30))
				local stackBoost = (act.stacks and act.stacks > 1) and math.min(0.14, (act.stacks - 1) * 0.05) or 0
				local alpha = math.min(1.0, (baseAlpha + stackBoost) * pulse * fadeIn)
				-- Preserve full multi-color native/hand-painted art (1, 1, 1) with silky breathing shimmer
				-- Too far from the target: red and faint, like the game's button (Core.lua, markRange)
				local far = f.far or 0
				if act.far then far = math.min(1, far + (elapsed or 0) * 6) else far = math.max(0, far - (elapsed or 0) * 6) end
				f.far = far
				alpha = alpha * (1 - 0.40 * far)
				-- The spell cools down: the picture steps back until it is ready
				local wait = f.wait or 0
				if act.wait then wait = math.min(1, wait + (elapsed or 0) * 5) else wait = math.max(0, wait - (elapsed or 0) * 8) end
				f.wait = wait
				alpha = alpha * (1 - 0.82 * wait)
				showWait(f.badge, act.wait)
				f.tex:SetVertexColor(1, 1 - 0.72 * far, 1 - 0.76 * far, alpha)
				f.ghostTex:SetVertexColor(1, 1 - 0.72 * far, 1 - 0.76 * far, alpha * 0.22)
				if f.badge.cap then f.badge.capIcon:SetVertexColor(1, 1 - 0.72 * far, 1 - 0.76 * far) end
				if f.buffIcon then f.buffIcon:SetAlpha(alpha) end
				f.pulseTex:SetVertexColor(1, 0.98, 0.94, math.max(0, (pulse - 0.86) * 0.36 * fadeIn * (1 - far) * (1 - wait)))
			end

			-- A buff you keep up: calm while there is time, and lit when it is time to press it again
			local again = f.pressAgain ~= nil and rem > 0 and rem <= f.pressAgain
			if f.call then f.call:SetShown(again) end

			-- The game's cooldown shadow over the icon
			if f.swipe then
				local on = useDrain and not noTimer and not f.quiet and act.duration and act.duration > 0 and rem > 0
				local ends = on and (act._expires or "still") or false
				if f._swipeEnd ~= ends then
					f._swipeEnd = ends
					if on then
						f.swipe:SetCooldown(now + rem - act.duration, act.duration)
						if act._expires then f.swipe:Resume() else f.swipe:Pause() end -- (an example stands still)
					end
					f.swipe:SetShown(on and true or false)
				end
			end

			-- Live countdown tick between events (works even when duration == 0!)
			if f.badge:IsShown() and (not noTimer) and (not f.quiet) and act._expires then
				if s.showTimer ~= false then writeTimer(f, rem, act.urgent or again, true) end
			end
		end
	end

	-- Live progress bar & timer updates on Active Proc Strip
	if strip and strip:IsShown() then
		local preset = stripPreset(s.stripSize)
		local innerW = math.max(4, preset.icon - 4)
		for i = 1, math.min(#activeList, STRIP_MAX) do
			local act = activeList[i]
			local slot = stripSlots[i]
			if slot and slot:IsShown() and act._expires and not act.frozen then
				local rem = math.max(0, act._expires - now)
				if act.loopDrain and act.duration and act.duration > 0 and rem <= 0.05 then
					act._expires = now + act.duration
					rem = act.duration
				end
				if act.duration and act.duration > 0 then
					local frac = act.noDrain and 1.0 or math.max(0, math.min(1, rem / act.duration))
					slot.barFill:SetWidth(math.max(1, innerW * frac))
				end
				if s.showTimer ~= false and not (act.rule and act.rule.noTimer) then
					local tStr = P.formatTimer(rem)
					if slot._lastTimerStr ~= tStr then
						slot._lastTimerStr = tStr
						slot.timer:SetText(tStr)
						if slot.scrim then slot.scrim:SetShown(tStr ~= "") end
					end
					local urgent = rem > 0 and rem <= urgency
					if slot._lastUrg ~= urgent then
						slot._lastUrg = urgent
						if urgent then slot.timer:SetTextColor(1, 0.28, 0.22) else slot.timer:SetTextColor(1, 1, 1) end
					end
				end
			end
		end
	end
end

-- ---------------------------------------------------------------------------------------------
-- Initialization & Public Render API

function Overlay.init()
	if root then return end

	-- Only a place: `root` hangs from it but is not its child, so the box can hide without the pictures
	group = CreateFrame("Frame", "SpellForeverOverlayGroup", UIParent)
	group:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	group:EnableMouse(false)
	if group.SetDontSavePosition then group:SetDontSavePosition(true) end
	Overlay.group = group

	root = CreateFrame("Frame", "SpellForeverOverlayRoot", UIParent)
	root:SetSize(4, 4)
	root:SetPoint("CENTER", ns.Camera.middle(), "CENTER", 0, 0)
	root:SetFrameStrata("MEDIUM")
	root:EnableMouse(false)
	ns.Camera.add(root)

	for _, key in ipairs(SLOT_KEYS) do
		slotFrames[key] = createSlotFrame(key)
	end
	positionSlots(currentSettings)

	-- Active Proc Strip: never takes a click; it is moved by its box in Edit Mode (EditMode.lua)
	strip = CreateFrame("Frame", "SpellForeverProcStrip", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	strip:SetFrameStrata("MEDIUM")
	strip:SetClampedToScreen(true)
	strip:EnableMouse(false)
	if strip.SetDontSavePosition then strip:SetDontSavePosition(true) end
	strip:SetScript("OnHide", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
	end)

	for i = 1, STRIP_MAX do
		stripSlots[i] = createStripSlot(i)
	end
	strip:Hide()
	Overlay.strip = strip
end

local function inLockdown()
	return InCombatLockdown and InCombatLockdown() or false
end

function Overlay.applySettings(settings)
	local placed = root ~= nil and next(currentSettings) ~= nil
	currentSettings = settings or {}
	if not root then Overlay.init() end
	-- The game's own half of the group (AuraEngine) cannot be moved in a fight, so this half waits with it: the two
	-- never stand apart.
	if placed and inLockdown() and ns.AuraEngine and ns.AuraEngine.isActive() then
		pendingPlace = true
	else
		pendingPlace = false
		positionSlots(currentSettings)
	end
	Overlay.layoutStrip(currentSettings)
	if currentSettings.stripPos then
		Overlay.restoreStripPosition(currentSettings.stripPos)
	end
end

function Overlay.setEditMode(on)
	editing = on and true or false
	if group then showBox() end
end

-- Back to its place, after something moved the group without saving it
function Overlay.putBack()
	if group then placeGroup(placeX, placeY) end
end

-- Its box in Edit Mode is dragged, and the picture (`id`: a side, or the rule of a frame with an icon) goes with it
function Overlay.follow(id, box)
	ns.Camera.stopPreview()
	if slotFrames[id .. "_1"] then
		placeSide(id, box, 0, 0, select(3, P.picturePlace(currentSettings, id)))
	elseif ownFrames[id] then
		ownFrames[id]:ClearAllPoints()
		ownFrames[id]:SetPoint("CENTER", box, "CENTER", 0, 0)
		local twin = ownFrames[id .. "#2"]
		if twin then gone(twin) end -- (it is on the other side again when the box is let go)
	end
end

-- One activation's picture, with its countdown and labels, in the frame `f`
local function showPicture(slotKey, f, act, now, keybindFn, badgedRule)
	activeSlots[slotKey] = act
	if f.comesBack and f.actId == act.id then badgedRule[act.id] = true return end
	local texPath = texForArt(act.art, f.slotKey or act.position)
	f.ghostTex:SetTexture(texPath)
	f.tex:SetTexture(texPath)
	f.pulseTex:SetTexture(texPath)
	f.tex:SetVertexColor(1, 1, 1, currentSettings.overlayAlpha or 0.88)
	if f.own then
		-- A row of runes: no picture, no icon, no text
		local row = ns.isRuneRow(act.art, f.side)
		f.quiet, f.ending.upright = row, not row
		f.buffIcon:SetTexture(not row and (act.icon or "Interface\\Icons\\INV_Misc_QuestionMark") or nil)
		local kept = ns.RULE_BY_ID[act.id] and ns.RULE_BY_ID[act.id].kept
		if not kept then f:SetFrameStrata(row and "MEDIUM" or ns.ICON_FRAME_STRATA) end
		if row then
			f.runes = f.runes or ns.newRuneRow(f)
			local rule = act.rule or ns.RULE_BY_ID[act.id]
			f.runes.bar:SetMinMaxValues(0, ns.placeRuneRow(f.runes, f.baseW, rule and rule.maxStacks))
			f.runes.bar:SetValue(act.rule and math.max(1, act.stacks or 0) or 3) -- (an example of Edit Mode: three)
			f.runes:SetAlpha(currentSettings.overlayAlpha or 0.88)
		end
		if f.runes then f.runes:SetShown(row) end
		local again = not row and act.rule and act.rule.pressAgain
		if again then
			f.call = f.call or ns.newCall(f)
			ns.placeCall(f.call, texPath, f.baseW, f.baseH, again, act.rule.estDuration)
		end
		f.pressAgain = again or nil
		if f.call then f.call:SetShown(false) end -- (the countdown shows it)
	end

	-- Key pop-in age by act.id (not slotKey) so shifting LEFT_2 -> LEFT_1 never dips an already-active proc to 20% opacity!
	if not slotBirth[act.id] then
		slotBirth[act.id] = { id = act.id, t = now }
	end
	f._lastTimerStr, f._swipeEnd = nil, nil

	-- Show clean text badge once per unique activation (never attach splitByStacks badge onto dimmed RIGHT ghost!)
	local skipDimRight = (act.rule and act.rule.splitByStacks == true and act.at == "BOTH" and f.side == "RIGHT")
	if (not badgedRule[act.id]) and (not skipDimRight) then
		badgedRule[act.id] = true
		local noTimer = f.quiet or (act.rule and act.rule.noTimer == true)
		local tStr = writeTimer(f, act.remaining, act.urgent, currentSettings.showTimer ~= false and not noTimer)

		local stStr = ""
		if currentSettings.showStacks ~= false and act.stacks and act.stacks > 0 and not (f.own and f.quiet) then
			if act.maxStacks and act.maxStacks > 1 then
				stStr = format("%d/%d", act.stacks, act.maxStacks)
			elseif act.stacks > 1 then
				stStr = format("x%d", act.stacks)
			end
		end
		f.badge.stack:SetText(stStr)

		local kb, toPress
		if currentSettings.showKeybind ~= false and keybindFn and not f.quiet then kb, toPress = keybindFn(act) end
		kb = kb or ""
		if f.badge.cap then f.badge.capIcon:SetTexture(toPress or act.icon or "Interface\\Icons\\INV_Misc_QuestionMark") end
		local keyAlone = kb ~= "" and tStr == "" and not f.own
		local kbStr = kb ~= "" and not f.badge.cap and ("[" .. kb .. "]") or kb
		f.badge.key:SetText(kbStr)

		local hint = act.stanceHint and T(ns.isTr() and (act.stanceHintTr or act.stanceHint) or act.stanceHint) or ""
		local hintStr = hint ~= "" and ("(" .. hint .. ")") or ""
		f.badge.hint:SetText(hintStr)

		-- Re-anchor badge sub-labels cleanly when timer is hidden or has no duration (Execute, Combo Points, etc.)
		layoutLabels(f.badge, tStr ~= "" and not f.own, keyAlone)
		f.badge.waitRun = nil
		showWait(f.badge, act.wait)
		f.badge:SetShown(tStr ~= "" or stStr ~= "" or kbStr ~= "" or hintStr ~= "")
	else
		f.badge:Hide()
	end
	stay(f)
	if f.actId ~= act.id or not f:IsShown() then f.far, f.wait = act.far and 1 or 0, act.wait and 1 or 0 end -- (no change of colour as it comes)
	f.actId, f.example = act.id, examplesNow
	f:Show()
end

-- In Edit Mode: how the frames with an icon go, and there they are again
function Overlay.previewEnd()
	if not editing then return end
	for _, f in pairs(ownFrames) do
		if f:IsShown() then
			stay(f)
			leave(f)
			f.comesBack = true
		end
	end
end

local function hideOwnFrames(all)
	for id, f in pairs(ownFrames) do
		if all or not activeSlots[id] then
			slotBirth[id] = nil
			if all then gone(f) else dismiss(f) end
		end
	end
end

-- Renders the assigned screen overlays and the active proc strip. `examples`: what the overlays show instead of the
-- activations, and in `examples.strip` what the strip shows (Edit Mode).
function Overlay.render(activations, settings, keybindFn, isTestMode, examples)
	if not root then Overlay.init() end
	currentSettings = settings or currentSettings
	if pendingPlace and not inLockdown() then
		pendingPlace = false
		positionSlots(currentSettings)
	end
	activeList = activations or {}
	local pictures = examples or activeList
	local tiles = examples and examples.strip or P.procsOf(activeList)
	examplesNow = examples ~= nil or isTestMode == true -- (a preview goes at once too)
	wipe(stillOn)
	for i = 1, #activeList do stillOn[activeList[i].id] = true end
	local now = GetTime()

	-- Attach live expiry timestamp for smooth 60fps countdown ticks between events (unless frozen for screenshots!)
	for i = 1, #activeList do
		local act = activeList[i]
		if (not act.frozen) and act.remaining and act.remaining > 0 then
			act._expires = now + act.remaining
		else
			act._expires = nil
		end
	end

	-- 1. Center-screen sculpted arcs
	wipe(activeSlots)
	local anyVisual = false
	if currentSettings.overlayEnabled ~= false and #pictures > 0 then
		for i = 1, #pictures do pictures[i].at = P.sideOf(currentSettings, pictures[i].position) end
		local assigned = P.assignSlots(pictures, ns.isIconFrame)
		local badgedRule = {}
		for i = 1, #pictures do
			local act = pictures[i]
			if act.showOverlay and ns.isIconFrame(act.art, act.position) then
				anyVisual = true
				for n, one in ipairs(act.each or { act }) do
					local id = n == 1 and act.id or act.id .. "#2"
					if one ~= act then -- (one of two, with a time of its own)
						one.id = id
						one._expires = not act.frozen and (one.remaining or 0) > 0 and now + one.remaining or nil
						setmetatable(one, { __index = act })
					end
					showPicture(id, ownFrame(id, act.position, n > 1 and act.id or nil), one, now, keybindFn, badgedRule)
				end
			end
		end
		hideOwnFrames()

		-- Order matters: badge attaches once per unique activation (alternating LEFT_1 / RIGHT_2 / LEFT_3 so side procs never collide!)
		for _, slotKey in ipairs(RENDER_ORDER) do
			local act = assigned[slotKey]
			local f = slotFrames[slotKey]
			if act then
				anyVisual = true
				showPicture(slotKey, f, act, now, keybindFn, badgedRule)
			else
				dismiss(f)
			end
		end
		-- Prune slotBirth entries for rules that are no longer shown in any slot
		for id in pairs(slotBirth) do
			if not badgedRule[id] and not activeSlots[id] then
				slotBirth[id] = nil
			end
		end
	else
		local off = currentSettings.overlayEnabled == false -- (the last proc is over: it fades like the others)
		for _, slotKey in ipairs(SLOT_KEYS) do
			if off then gone(slotFrames[slotKey]) else dismiss(slotFrames[slotKey]) end
		end
		wipe(slotBirth)
		hideOwnFrames(off)
	end

	-- 2. Active Proc Strip
	-- In Edit Mode it is always there, or its box would come and go
	local showStrip = ns.Core.procIcons() == "own"
		and (#tiles > 0 or isTestMode or (editing and currentSettings.enabled ~= false))
	if showStrip then
		local count = math.min(#tiles, STRIP_MAX)
		local preset = stripPreset(currentSettings.stripSize)
		local innerW = math.max(4, preset.icon - 4)
		local stripW = strip:GetWidth() or (STRIP_MAX * preset.icon + (STRIP_MAX - 1) * preset.pad + 10)
		local activeW = count > 0 and (count * preset.icon + (count - 1) * preset.pad) or 0
		local align = currentSettings.stripAlign
		local startX = (align == "LEFT") and preset.pad or (align == "RIGHT") and (stripW - activeW - preset.pad)
			or math.max(5, math.floor((stripW - activeW) * 0.5))
		for i = 1, STRIP_MAX do
			local slot = stripSlots[i]
			local act = tiles[i]
			if i <= count and act then
				anyVisual = true
				slot:ClearAllPoints()
				slot:SetPoint("LEFT", strip, "LEFT", startX + (i - 1) * (preset.icon + preset.pad), 0)
				slot.icon:SetTexture(act.icon)
				local c = act.color
				for k = 1, 4 do slot.rim[k]:SetVertexColor(c[1], c[2], c[3], 0.95) end
				slot.barFill:SetVertexColor(c[1], c[2], c[3], 1)

				if act.duration and act.duration > 0 and act.remaining and act.remaining > 0 then
					local frac = act.noDrain and 1.0 or math.max(0, math.min(1, act.remaining / act.duration))
					slot.barBg:Show()
					slot.barFill:Show()
					slot.barFill:SetWidth(math.max(1, innerW * frac))
				else
					slot.barBg:Hide()
					slot.barFill:Hide()
				end

				local noTimer = (act.rule and act.rule.noTimer == true)
				local tStr = (currentSettings.showTimer ~= false and not noTimer) and P.formatTimer(act.remaining) or ""
				slot.timer:SetText(tStr)
				if slot.scrim then slot.scrim:SetShown(tStr ~= "") end
				if act.urgent then slot.timer:SetTextColor(1, 0.28, 0.20) else slot.timer:SetTextColor(1, 1, 1) end
				slot._lastTimerStr, slot._lastUrg = nil, nil

				local kb = (currentSettings.showKeybind ~= false and keybindFn) and keybindFn(act) or ""
				slot.key:SetText(kb)

				local stStr = ""
				if currentSettings.showStacks ~= false and act.stacks and act.stacks > 1 then
					stStr = format("%d", act.stacks)
				end
				slot.stack:SetText(stStr)
				slot:Show()
			else
				slot:Hide()
			end
		end
		strip:Show()
	else
		strip:Hide()
	end

	-- Only run OnUpdate when visuals are on screen, or fading out
	showing = anyVisual
	if anyVisual or fadeLeaving(now) then
		root:SetScript("OnUpdate", onOverlayUpdate)
		onOverlayUpdate(root, 0)
	else
		root:SetScript("OnUpdate", nil)
	end
end

function Overlay.getVisibleSlotCount()
	local n = 0
	for _, key in ipairs(SLOT_KEYS) do
		if slotFrames[key] and slotFrames[key]:IsShown() and not slotFrames[key].leaving then n = n + 1 end
	end
	for _, f in pairs(ownFrames) do
		if f:IsShown() and not f.leaving then n = n + 1 end
	end
	return n
end

function Overlay.isStripShown()
	return strip and strip:IsShown() or false
end
