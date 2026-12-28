local ADDON, ns = ...

-- Main window in the Forever family style (matches PortalForever / TranslateForever):
-- Blizzard PortraitFrameTemplateNoCloseButton with circular medallion logo, InsetFrameTemplate,
-- native TabSystemTopButtonTemplate tabs (with fallback), UIPanelButtonTemplate controls,
-- draggable Minimap button, and Esc > Options > AddOns panel.
local UI = {}
ns.UI = UI

local Core, db
local P = ns.Parser
local T = ns.T
local L = ns.L

local main, minimapBtn, artPicker, previewBar, cursorStylePicker, cursorTrailPicker
local restoreMainAfterPreview = false
local restoreMainAfterPicker = false
local closingPreviewBarInternal = false
local closingArtPickerInternal = false
local selectTab = function() end
local selectedClass = "MAGE"
local rulePage = 1
local customPage = 1
local catcherPage = 1

local WIDTH, HEIGHT = 700, 500
local INSET_X, INSET_TOP, INSET_BOTTOM, PAGE_PAD = 12, 86, 14, 10
local PAGE_W = WIDTH - 2 * INSET_X - 2 * PAGE_PAD
local RULES_PER_PAGE = 5
local CATCHER_ROWS = 5
local CUSTOM_ROWS = 4
local STAT_ROWS = 10

local FONT = "Fonts\\ARIALN.TTF"
local WHITE8 = "Interface\\Buttons\\WHITE8X8"
local BACKDROP_THIN = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
	edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 16,
	insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local checks = {}
local steppers = {}
local ruleRows = {}
local classBtns = {}
local specSetBtns = {}
local specSetLbl
local cursorStyleCards = {}
local cursorTrailCards = {}
local cursorQuickBtns = {}
local cursorTrailLenBtns = {}
local cursorStyleCardPrev, cursorStyleCardName, cursorTrailCardPrev, cursorTrailCardName
local cursorColorBtns = {}
local glowStyleBtns = {}
local stripSizeBtns = {}
local procIconBtns = {}
local procIconHint
local sidePicturesBtn
local barRows = {}
local cursorSizeBtns = {}
local cursorModeBtns = {}
local langTrBtn, langEnBtn
local catcherRows = {}
local catcherPrevBtn, catcherNextBtn, catcherPageText
local customRows = {}
local customPageText, customPrevBtn, customNextBtn
local statRows = {}

local pageInfoText, prevPageBtn, nextPageBtn, previewBtn, masterBtn
local customAuraEdit, customGlowEdit, customNameEdit
local customArtIdx, customPosIdx = 1, 1
local customArtBtn, customPosBtn

-- ---------------------------------------------------------------------------------------------
-- Fonts & Standard Forever-Family Widget Helpers

local function translit(widget)
	local setText = widget.SetText
	widget.SetText = function(self, s) return setText(self, T(s)) end
	return widget
end

local function makeFont(name, size, r, g, b, flags)
	local f = CreateFont(name)
	f:SetFont(FONT, size, flags or "")
	f:SetTextColor(r, g, b)
	return f
end

local F_GOLD  = makeFont("SpellForeverFontGold",  13, 1, 0.82, 0)
local F_WHITE = makeFont("SpellForeverFontWhite", 13, 1, 1, 1)
local F_SMALL = makeFont("SpellForeverFontSmall", 12, 0.75, 0.75, 0.75)
local F_GRAY  = makeFont("SpellForeverFontGray",  13, 0.5, 0.5, 0.5)
local F_HEAD  = makeFont("SpellForeverFontHead",  14, 1, 0.82, 0)
local F_EARN  = makeFont("SpellForeverFontEarn",  16, 1, 0.82, 0)
local F_GREEN = makeFont("SpellForeverFontGreen", 13, 0.35, 1, 0.35)
local F_BTN_SM   = makeFont("SpellForeverFontBtnSm",  11, 1, 0.82, 0)
local F_BTN_SM_W = makeFont("SpellForeverFontBtnSmW", 11, 1, 1, 1)
local F_BTN_SM_G = makeFont("SpellForeverFontBtnSmG", 11, 0.5, 0.5, 0.5)

local function text(parent, fontObject, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFontObject(fontObject or F_WHITE)
	fs:SetJustifyH(justify or "LEFT")
	return translit(fs)
end

local function at(widget, parent, x, y)
	widget:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	return widget
end

local function label(parent, s, x, y, fontObject, justify)
	local fs = text(parent, fontObject or F_WHITE, justify)
	at(fs, parent, x, y)
	fs:SetText(s or "")
	return fs
end

local function clampButtonText(b)
	local fs = (b.GetFontString and b:GetFontString()) or b.Text
	if not fs or b._sfTextClamped then return end
	b._sfTextClamped = true
	fs:ClearAllPoints()
	fs:SetPoint("LEFT", b, "LEFT", 6, 0)
	fs:SetPoint("RIGHT", b, "RIGHT", -6, 0)
	if fs.SetJustifyH then fs:SetJustifyH("CENTER") end
	if fs.SetWordWrap then fs:SetWordWrap(false) end
	if fs.SetMaxLines then fs:SetMaxLines(1) end
end

local function button(parent, labelText, w, h, onClick, compact)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, h or 22)
	b:SetNormalFontObject(compact and F_BTN_SM or F_GOLD)
	b:SetHighlightFontObject(compact and F_BTN_SM_W or F_WHITE)
	b:SetDisabledFontObject(compact and F_BTN_SM_G or F_GRAY)
	local rawSetText = b.SetText
	b.SetText = function(self, s)
		local res = rawSetText(self, T(s))
		clampButtonText(self)
		return res
	end
	b:SetText(labelText or "")
	if onClick then b:SetScript("OnClick", onClick) end
	return b
end

local function setEnabled(b, on)
	if not b then return end
	if on then b:Enable() else b:Disable() end
end

local function setLockedHighlight(b, on)
	if not b then return end
	if on and b.LockHighlight then b:LockHighlight()
	elseif (not on) and b.UnlockHighlight then b:UnlockHighlight() end
end

local function check(parent, labelText, x, y, key, onChange)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(24, 24)
	at(c, parent, x, y)
	if c.text then c.text:SetText("") end
	if c.Text then c.Text:SetText("") end
	local t = text(c, F_WHITE)
	t:SetPoint("LEFT", c, "RIGHT", 2, 0)
	t:SetText(labelText)
	c:SetScript("OnClick", function(self)
		local v = self:GetChecked() and true or false
		if db and key then db[key] = v end
		if onChange then onChange(v) end
		Core.changed()
	end)
	c.load = function()
		if db and key then c:SetChecked(db[key] and true or false) end
	end
	checks[#checks + 1] = c
	return c
end

local function stepper(parent, titleStr, x, y, key, step, minV, maxV, fmtFn, boxX)
	label(parent, titleStr, x, y - 4)
	local minus = button(parent, "-", 26, 22)
	at(minus, parent, x + (boxX or 168), y)
	local value = text(parent, F_WHITE, "CENTER")
	value:SetPoint("LEFT", minus, "RIGHT", 0, 0)
	value:SetWidth(54)
	local plus = button(parent, "+", 26, 22)
	plus:SetPoint("LEFT", value, "RIGHT", 0, 0)

	local holder = {}
	holder.load = function()
		if not db then return end
		local v = type(db[key]) == "number" and db[key] or minV
		value:SetText(fmtFn and fmtFn(v) or tostring(v))
		setEnabled(minus, v > minV + 0.0001)
		setEnabled(plus, v < maxV - 0.0001)
	end
	local function nudge(delta)
		if not db then return end
		local v = (type(db[key]) == "number" and db[key] or minV) + delta
		v = math.max(minV, math.min(maxV, v))
		v = math.floor(v * 100 + 0.5) / 100
		db[key] = v
		holder.load()
		Core.changed()
	end
	minus:SetScript("OnClick", function() nudge(-step) end)
	plus:SetScript("OnClick", function() nudge(step) end)
	steppers[#steppers + 1] = holder
	return holder
end

local function rowFrame(parent, x, y, w, h)
	local f = CreateFrame("Frame", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(w, h)
	at(f, parent, x, y)
	if f.SetBackdrop then
		f:SetBackdrop(BACKDROP_THIN)
		f:SetBackdropColor(0.05, 0.05, 0.08, 0.72)
		f:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.75)
	end
	return f
end

local function nextInCatalog(catalog, currentId)
	for i = 1, #catalog do
		if catalog[i].id == currentId then
			return catalog[(i % #catalog) + 1].id
		end
	end
	return catalog[1].id
end

local function findRawRule(ruleId)
	if not ruleId then return nil end
	local raw = ns.RULE_BY_ID and ns.RULE_BY_ID[ruleId]
	if not raw and db and type(db.customRules) == "table" then
		for _, cr in ipairs(db.customRules) do
			if cr.id == ruleId then return cr end
		end
	end
	return raw
end

local function displayArtId(id)
	if ns.hasNativeBlizzOverlays and not ns.hasNativeBlizzOverlays() then
		local st = ns.ART_BY_ID and ns.ART_BY_ID[id]
		if st and st.fallback then return st.fallback end
	end
	return id
end

local function catalogName(catalog, id)
	local lookup = (catalog == ns.ART_STYLES) and displayArtId(id) or id
	for i = 1, #catalog do
		if catalog[i].id == lookup then
			return ns.isTr() and (catalog[i].nameTr or catalog[i].name) or catalog[i].name
		end
	end
	local st = catalog == ns.ART_STYLES and ns.ART_BY_ID[lookup] -- (one that is not among the cards)
	if st then return ns.isTr() and st.nameTr or st.name end
	return tostring(lookup or "")
end

local function artKindOf(artId)
	local st = ns.ART_BY_ID[artId]
	if st then return st.kind end
	if type(artId) == "string" and artId:sub(1, 6) == "crown_" then return "crown" end
	return "side"
end

local function indexOfId(catalog, id)
	for i = 1, #catalog do
		if catalog[i].id == id then return i end
	end
	return 1
end

local function tabTitles()
	return {
		L("Büyüler", "Spells"),
		L("Mouse HUD", "Mouse HUD"),
		L("Özel / Yakala", "Custom"),
		L("Görünüm", "Display"),
		L("Çubuklar", "Bars"),
		L("İstatistik", "Stats"),
		L("Ayarlar", "Settings"),
	}
end

-- ---------------------------------------------------------------------------------------------
-- Blizzard Portrait Chrome, Inset & TabSystem (identical to PortalForever)

local function highestLevel(frame, best)
	best = math.max(best or 0, frame:GetFrameLevel())
	if frame.GetChildren then
		for _, child in ipairs({ frame:GetChildren() }) do
			best = highestLevel(child, best)
		end
	end
	return best
end

local function raiseTitleButtons()
	if not (main and main.top and main.content) then return end
	local level = highestLevel(main.content) + 5
	main.top:SetFrameLevel(level)
	if main.close then main.close:SetFrameLevel(level + 2) end
end

local function makeChrome(frame)
	local ok, content = pcall(CreateFrame, "Frame", nil, frame, "PortraitFrameTemplateNoCloseButton")
	if ok and content then
		content:SetAllPoints(frame)
		if content.SetTitle then content:SetTitle("Spell Forever v" .. ns.VERSION) end
		if content.SetPortraitToAsset then pcall(content.SetPortraitToAsset, content, ns.LOGO) end
		return content
	end
	content = CreateFrame("Frame", nil, frame, BackdropTemplateMixin and "BackdropTemplate" or nil)
	content:SetAllPoints(frame)
	if content.SetBackdrop then
		content:SetBackdrop({
			bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 32, edgeSize = 32,
			insets = { left = 11, right = 12, top = 12, bottom = 11 },
		})
	end
	local fill = content:CreateTexture(nil, "BACKGROUND", nil, -8)
	fill:SetPoint("TOPLEFT", content, "TOPLEFT", 8, -8)
	fill:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -8, 8)
	if fill.SetColorTexture then fill:SetColorTexture(0.05, 0.05, 0.07, 0.94) end
	local t = text(content, F_HEAD, "CENTER")
	t:SetPoint("TOP", content, "TOP", 0, -14)
	t:SetText("Spell Forever v" .. ns.VERSION)
	return content
end

local function makeInset(content)
	local ok, inset = pcall(CreateFrame, "Frame", nil, content, "InsetFrameTemplate")
	if not (ok and inset) then
		inset = CreateFrame("Frame", nil, content)
		local bg = inset:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		if bg.SetColorTexture then bg:SetColorTexture(0, 0, 0, 0.5) end
	end
	inset:SetPoint("TOPLEFT", content, "TOPLEFT", INSET_X, -INSET_TOP)
	inset:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -INSET_X, INSET_BOTTOM)
	return inset
end

local function newPage(parent)
	local page = CreateFrame("Frame", nil, parent)
	page:SetPoint("TOPLEFT", parent, "TOPLEFT", PAGE_PAD, -PAGE_PAD)
	page:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -PAGE_PAD, PAGE_PAD)
	page:SetScript("OnShow", function() UI.refresh() end)
	return page
end

local function tabsFromTemplate(host, defs)
	local tabs = CreateFrame("Frame", nil, host, "TabSystemTemplate")
	tabs.tabTemplate = "TabSystemTopButtonTemplate"
	TabSystemMixin.OnLoad(tabs)
	tabs:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 18, 0)
	host.TabSystem = tabs
	Mixin(host, TabSystemOwnerMixin)
	TabSystemOwnerMixin.OnLoad(host)
	host:SetTabSystem(tabs)
	local ids = {}
	for i, d in ipairs(defs) do ids[i] = host:AddNamedTab(T(d.title), d.page) end
	host:SetTab(ids[1])
	selectTab = function(i) host:SetTab(ids[i]) end
end

local function tabsFallback(host, defs, parent)
	if host.TabSystem then host.TabSystem:Hide() end
	local function choose(i)
		for j, d in ipairs(defs) do
			d.page:SetShown(j == i)
			if d.button then d.button:SetAlpha(j == i and 1 or 0.65) end
		end
	end
	for i, d in ipairs(defs) do
		d.button = button(parent, d.title, 90, 22, function() choose(i) end)
		d.button:SetPoint("BOTTOMLEFT", host, "TOPLEFT", 8 + (i - 1) * 94, 3)
	end
	choose(1)
	selectTab = choose
end

-- ---------------------------------------------------------------------------------------------
-- Visual Overlay Picker Popup: the game's proc pictures, its frames for the buff's own icon, our own pictures

local pickerCtx = nil -- { title, icon, currentArt, canReset, group, onPick(artId, kind), onReset() }

local PICKER_GROUPS = {
	{ id = "native_side", tr = "Oyun İçi Yan", en = "WoW Side" },
	{ id = "native_top",  tr = "Oyun İçi Üst", en = "WoW Top" },
	{ id = "icon",        tr = "Buff İkonu",   en = "Buff Icon" },
	{ id = "custom_side", tr = "Özel Yan",     en = "Custom Side" },
	{ id = "custom_top",  tr = "Özel Üst",     en = "Custom Top" },
}
-- A tab shows all its pictures at once: 8 x 5 for the sides, 5 x 5 for the rest
local CARD = {
	side  = { cols = 8, stepX = 74,  w = 71,  h = 86, artW = 36,  artH = 72 },
	crown = { cols = 5, stepX = 118, w = 114, h = 86, artW = 124, artH = 62 },
}
local CARD_TOP, CARD_STEP_Y = -80, 90

local function artGroupOf(artId, preferHoriz)
	local st = ns.ART_BY_ID and ns.ART_BY_ID[artId]
	if st and st.group then
		if not ns.hasArt(st) then
			return (st.kind == "crown") and "custom_top" or "custom_side"
		end
		return st.group
	end
	local useNative = ns.hasNativeBlizzOverlays and ns.hasNativeBlizzOverlays()
	if preferHoriz then return useNative and "native_top" or "custom_top" end
	return useNative and "native_side" or "custom_side"
end

-- About 100 pictures: only those of the open tab are loaded, and none while the picker is closed
local function showPicture(card, on)
	if card.hasPicture == on then return end
	card.hasPicture = on
	card.picture:SetTexture(on and card.pictureFile or nil)
end

local function refreshArtPicker()
	if not (artPicker and pickerCtx) then return end
	local hasNative = ns.hasNativeBlizzOverlays and ns.hasNativeBlizzOverlays()
	local grp = pickerCtx.group or (hasNative and "native_side" or "custom_side")
	if not hasNative and (grp == "native_side" or grp == "native_top") then
		grp = (grp == "native_top") and "custom_top" or "custom_side"
		pickerCtx.group = grp
	end

	-- On Classic Era 1.15.9, resolve blizz_* currentArt to its custom .fallback ID so gold selection highlights cleanly!
	local matchArt = pickerCtx.currentArt
	if not hasNative and matchArt and ns.ART_BY_ID and ns.ART_BY_ID[matchArt] and ns.ART_BY_ID[matchArt].fallback then
		matchArt = ns.ART_BY_ID[matchArt].fallback
	end

	artPicker.title:SetText(L("Overlay Seç: ", "Pick Overlay: ") .. (pickerCtx.title or ""))
	for _, tb in ipairs(artPicker.tabBtns) do setLockedHighlight(tb, tb.groupId == grp) end
	artPicker.resetBtn:SetShown(pickerCtx.canReset == true)

	for _, card in ipairs(artPicker.allCards) do
		local show = (card.groupId == grp)
		card:SetShown(show)
		showPicture(card, show)
		if show and card.buffIcon then card.buffIcon:SetTexture(pickerCtx.icon or "Interface\\Icons\\INV_Misc_QuestionMark") end
		if show and card.SetBackdropBorderColor then
			local sel = (matchArt == card.artId)
			if sel then
				card:SetBackdropColor(0.16, 0.13, 0.05, 0.96)
				card:SetBackdropBorderColor(1, 0.84, 0.22, 1)
			else
				card:SetBackdropColor(0.05, 0.05, 0.08, 0.86)
				card:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.65)
			end
		end
	end
end

local function buildArtPicker()
	if artPicker then return artPicker end
	local f = CreateFrame("Frame", "SpellForeverArtPicker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(618, 540)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	f:SetScript("OnHide", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
		for _, card in ipairs(self.allCards) do showPicture(card, false) end
		if not closingArtPickerInternal and Core and Core.isPreviewActive and Core.isPreviewActive()
			and not (previewBar and previewBar:IsShown()) then
			Core.stopPreview()
		end
		if restoreMainAfterPicker and main and not (InCombatLockdown and InCombatLockdown()) then
			restoreMainAfterPicker = false
			main:Show()
		else
			restoreMainAfterPicker = false
		end
	end)
	if f.SetBackdrop then
		f:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 16, edgeSize = 24,
			insets = { left = 6, right = 6, top = 6, bottom = 6 },
		})
		f:SetBackdropColor(0.04, 0.04, 0.07, 0.96)
	end

	f.title = label(f, "", 16, -14, F_HEAD)
	f.title:SetWidth(460)
	if f.title.SetWordWrap then f.title:SetWordWrap(false) end
	local sub = label(f, L("Tıkla, ekranda hemen gör. Buff İkonu: buff'ın kendi ikonu, oyunun çerçevelerinde (üstte veya altta).",
		"Click one to see it on the screen. Buff Icon: the buff's own icon in the game's frames (top or bottom)."), 16, -32, F_SMALL)
	sub:SetWidth(586)

	local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
	if not (ok and close) then close = button(f, "X", 22, 20) end
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function() f:Hide() end)

	-- Pictures this client does not have are left out, and so is a tab without any
	local arts, counts = {}, {}
	for _, st in ipairs(ns.ART_STYLES) do
		if ns.hasArt(st) then
			arts[#arts + 1] = st
			counts[st.group] = (counts[st.group] or 0) + 1
		end
	end

	f.tabBtns = {}
	for _, g in ipairs(PICKER_GROUPS) do
		if counts[g.id] then
			local tb = button(f, L(g.tr, g.en) .. " (" .. counts[g.id] .. ")", 114, 22, function()
				if pickerCtx then pickerCtx.group = g.id; refreshArtPicker() end
			end, true)
			at(tb, f, 14 + #f.tabBtns * 118, -52)
			tb.groupId = g.id
			f.tabBtns[#f.tabBtns + 1] = tb
		end
	end

	f.resetBtn = button(f, L("Varsayılan", "Default"), 92, 22, function()
		if pickerCtx and pickerCtx.onReset then pickerCtx.onReset() end
	end, true)
	at(f.resetBtn, f, 488, -8)

	f.sideCards = {}
	f.crownCards = {}
	f.allCards = {}
	local idxByGroup = {}

	for _, st in ipairs(arts) do
		local gid, size = st.group, CARD[st.kind]
		local n = idxByGroup[gid] or 0
		idxByGroup[gid] = n + 1

		local card = CreateFrame("Button", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
		card:SetSize(size.w, size.h)
		at(card, f, 14 + (n % size.cols) * size.stepX, CARD_TOP - math.floor(n / size.cols) * CARD_STEP_Y)

		if card.SetBackdrop then
			card:SetBackdrop(BACKDROP_THIN)
			card:SetBackdropColor(0.05, 0.05, 0.08, 0.86)
			card:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.65)
		end

		-- (a wide picture is a little wider than its card: it is empty at both ends)
		local prev = card:CreateTexture(nil, "ARTWORK")
		prev:SetSize(size.artW, size.artH)
		prev:SetPoint("CENTER", card, "TOP", 0, -37)
		card.picture, card.pictureFile, card.hasPicture = prev, ns.resolveArtTexture(st.id, st.kind == "crown" and "TOP" or "LEFT"), false
		if st.icon then
			card.buffIcon = card:CreateTexture(nil, "BORDER")
			ns.placeBuffIcon(card.buffIcon, prev, size.artW)
		end

		-- The tab says whose picture it is, so the card does not repeat it; the whole name is in the tooltip
		local name = ns.isTr() and st.nameTr or st.name
		local lbl = text(card, F_SMALL, "CENTER")
		lbl:SetPoint("BOTTOM", card, "BOTTOM", 0, 2)
		lbl:SetSize(size.w - 4, 12)
		if lbl.SetWordWrap then lbl:SetWordWrap(false) end
		if lbl.SetMaxLines then lbl:SetMaxLines(1) end
		lbl:SetText((name:gsub("^WoW ", ""):gsub("^[^:]+: ", "")))
		card:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(T(name), 1, 0.82, 0)
			GameTooltip:Show()
		end)
		card:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

		card.artId = st.id
		card.groupId = gid
		card:SetScript("OnClick", function()
			if pickerCtx and pickerCtx.onPick then
				pickerCtx.currentArt = st.id
				pickerCtx.onPick(st.id, st.kind)
				refreshArtPicker()
			end
		end)

		f.allCards[#f.allCards + 1] = card
		if st.kind == "side" then
			f.sideCards[#f.sideCards + 1] = card
		else
			f.crownCards[#f.crownCards + 1] = card
		end
	end

	f:Hide()
	if UISpecialFrames then tinsert(UISpecialFrames, "SpellForeverArtPicker") end
	artPicker = f
	return f
end

local function openArtPickerWith(ctx)
	local f = buildArtPicker()
	pickerCtx = ctx
	-- Hide main window and dock picker to the right edge so the center character area stays 100% clear for live previews!
	if main and main:IsShown() then
		restoreMainAfterPicker = true
		main:Hide()
	end
	f:ClearAllPoints()
	f:SetPoint("RIGHT", UIParent, "RIGHT", -18, 0)
	refreshArtPicker()
	f:Show()
end

local function ensurePreviewBar()
	if previewBar then return previewBar end
	local b = CreateFrame("Frame", "SpellForeverPreviewBar", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	b:SetSize(332, 36)
	b:SetPoint("TOP", UIParent, "TOP", 0, -14)
	b:SetFrameStrata("DIALOG")
	b:SetToplevel(true)
	b:EnableMouse(true)
	if b.SetBackdrop then
		b:SetBackdrop(BACKDROP_THIN)
		b:SetBackdropColor(0.05, 0.06, 0.10, 0.94)
		b:SetBackdropBorderColor(0.85, 0.70, 0.25, 0.95)
	end

	local freezeBtn = button(b, L("Sabit (SS): AÇIK", "Freeze (SS): ON"), 144, 24, function()
		if Core and Core.togglePreviewFreeze then Core.togglePreviewFreeze() end
	end, true)
	freezeBtn:SetPoint("LEFT", b, "LEFT", 8, 0)
	b.freezeBtn = freezeBtn

	local btn = button(b, L("Bitir / Panele Dön", "Stop / Back to Panel"), 166, 24, function()
		Core.stopPreview()
	end, true)
	btn:SetPoint("LEFT", freezeBtn, "RIGHT", 6, 0)
	b.btn = btn

	b:SetScript("OnHide", function()
		if not closingPreviewBarInternal and Core and Core.isPreviewActive and Core.isPreviewActive() then
			Core.stopPreview()
		end
	end)
	b:Hide()
	if UISpecialFrames then tinsert(UISpecialFrames, "SpellForeverPreviewBar") end
	previewBar = b
	return b
end

function UI.refreshPreviewBar()
	if not (previewBar and Core) then return end
	local frozen = Core.isPreviewFrozen and Core.isPreviewFrozen() or false
	if previewBar.freezeBtn then
		previewBar.freezeBtn:SetText(frozen
			and L("Sabit (SS): AÇIK", "Freeze (SS): ON")
			or L("Sabitle (SS)", "Freeze (SS)"))
		setLockedHighlight(previewBar.freezeBtn, frozen)
	end
end

function UI.hideForPreview(labelText)
	if main and main:IsShown() then
		restoreMainAfterPreview = true
		main:Hide()
	end
	if artPicker and artPicker:IsShown() then
		restoreMainAfterPicker = false
		closingArtPickerInternal = true
		artPicker:Hide()
		closingArtPickerInternal = false
	end
	if cursorStylePicker and cursorStylePicker:IsShown() then cursorStylePicker:Hide() end
	if cursorTrailPicker and cursorTrailPicker:IsShown() then cursorTrailPicker:Hide() end
	local bar = ensurePreviewBar()
	bar.btn:SetText(labelText or L("Bitir / Panele Dön", "Stop / Back to Panel"))
	UI.refreshPreviewBar()
	bar:Show()
end

function UI.hideAllForScreenshot()
	if main and main:IsShown() then
		restoreMainAfterPreview = false
		main:Hide()
	end
	if artPicker and artPicker:IsShown() then
		restoreMainAfterPicker = false
		closingArtPickerInternal = true
		artPicker:Hide()
		closingArtPickerInternal = false
	end
	if cursorStylePicker and cursorStylePicker:IsShown() then cursorStylePicker:Hide() end
	if cursorTrailPicker and cursorTrailPicker:IsShown() then cursorTrailPicker:Hide() end
	if previewBar and previewBar:IsShown() then
		closingPreviewBarInternal = true
		previewBar:Hide()
		closingPreviewBarInternal = false
	end
end

function UI.cancelPreviewForCombat()
	restoreMainAfterPreview = false
	restoreMainAfterPicker = false
	if previewBar and previewBar:IsShown() then
		closingPreviewBarInternal = true
		previewBar:Hide()
		closingPreviewBarInternal = false
	end
	if artPicker and artPicker:IsShown() then
		closingArtPickerInternal = true
		artPicker:Hide()
		closingArtPickerInternal = false
	end
	if cursorStylePicker and cursorStylePicker:IsShown() then cursorStylePicker:Hide() end
	if cursorTrailPicker and cursorTrailPicker:IsShown() then cursorTrailPicker:Hide() end
end

function UI.onPreviewEnded()
	if previewBar and previewBar:IsShown() then
		closingPreviewBarInternal = true
		previewBar:Hide()
		closingPreviewBarInternal = false
	end
	local inCombat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
	if restoreMainAfterPreview and main and not inCombat then
		restoreMainAfterPreview = false
		main:Show()
	else
		restoreMainAfterPreview = false
	end
end

-- ---------------------------------------------------------------------------------------------
-- Page 1: Spells (Class Filter + Per-Rule Toggle / Art Picker / Slot / Sound / Test)

-- The rule's next slot. A side picture cannot go to the top or the bottom, so its partner takes over there, and back.
local function nextSlot(ruleId)
	local raw = findRawRule(ruleId)
	if not (raw and db) then return end
	local eff = P.effectiveRule(raw, db.rules and db.rules[ruleId])
	local patch = { position = nextInCatalog(ns.POSITIONS, eff.position) }
	local horiz = patch.position == "TOP" or patch.position == "BOTTOM"
	local kind = artKindOf(eff.art)
	if horiz and kind ~= "crown" then
		patch.art = ns.CROWN_FOR_ART[eff.art] or "crown_frostfire"
	elseif not horiz and patch.position ~= "NONE" and kind == "crown" then
		patch.art = ns.SIDE_FOR_CROWN[eff.art] or "arcane"
	end
	Core.setRuleOverrides(ruleId, patch)
end

local function rulesForSelectedClass()
	local out = {}
	for _, r in ipairs(ns.RULES) do
		if r.class == selectedClass and r.kept then out[#out + 1] = r end -- (first: it is no proc one would look for among them)
	end
	for _, r in ipairs(ns.RULES) do
		if r.class == selectedClass and not r.kept then out[#out + 1] = r end
	end
	if selectedClass == "ALL" and db and type(db.customRules) == "table" then
		for _, r in ipairs(db.customRules) do out[#out + 1] = r end
	end
	return out
end

-- The row under a paladin's Active Seal: when it is time to press it again, and the countdown to that on its button
local SEAL_TIME = {}
local SEAL_AGAIN = { 3, 5, 10 }
-- and the lock of its key until then: KeyLock.lua
local KEY_LOCK = {}

-- The row of a warrior's shout, a rogue's Slice and Dice, a shaman's totems (KeepUp.lua)
local function showKeepTip(row)
	local keep = row.keep
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(T(L("Geri sayım: " .. keep.nameTr, "Countdown: " .. keep.name)), 1, 0.82, 0)
	GameTooltip:AddLine(T(L("Açık olanın çubuktaki düğmesi, bekleme süresindeki bir büyü gibi sayar. Sayı bitince düğme parlar: şimdi yenile. Tuş kilitlenmez, sayarken basarsan yine atılır.",
		"The button of what is up counts down like a spell on cooldown. When the number is gone the button lights up: press it again now. No key is locked: a press while it counts casts all the same.")), 1, 1, 1, true)
	if keep.id == "totem" then
		GameTooltip:AddLine(T(L("Totemden uzaklaştıysan sayıya bakma, yeniden dik. Oyun dövüşte totemleri gizleyebilir: o zaman yıkılan bir totem de saymaya devam eder.",
			"If you have moved away from the totem, put it down again whatever the number says. The game can hide totems in a fight: then one that was destroyed goes on counting.")), 0.75, 0.75, 0.75, true)
	elseif keep.id == "slice" then
		GameTooltip:AddLine(T(L("Süre, harcadığın kombo puanına göre hesaplanır.", "The time follows the combo points you spent.")), 0.75, 0.75, 0.75, true)
	end
	GameTooltip:AddLine(T(L("Düğme: bitimine kaç saniye kala.", "The button: how many seconds before the end.")), 0.75, 0.75, 0.75, true)
	GameTooltip:Show()
end

local function keyLockState()
	if not db.sealLock then return L("Yalnız klavye tuşunda, fare tıklamasında değil.", "For its key only, not for mouse clicks.") end
	if ns.KeyLock.sealOff() then return L("Açık Mühür kapalı: kilit de kapalı.", "Active Seal is off, and so is the lock.") end
	if ns.KeyLock.broken then return L("Burada çalışmadı: tuş eskisi gibi atar.", "It did not work here: the key casts as before.") end
	local keys, without = ns.KeyLock.keys()
	if keys ~= "" then return L("Kilitli: ", "Locked: ") .. keys .. L(". Fareyle tıklayınca atar.", ". Mouse clicks still cast.") end
	return without > 0 and L("Mühür tuşu kilitlenemedi: eskisi gibi atar.", "The key could not be locked: it casts as before.")
		or L("Mühre bir tuş ata: fareyle kilit çalışmaz.", "Give the Seal a key: no lock for the mouse.")
end

local function nextValue(list, now)
	for i, v in ipairs(list) do if v == now then return list[i % #list + 1] end end
	return list[1]
end

local function showSealTimeTip(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(T(L("Mühür tuşunda geri sayım", "Countdown on the Seal's button")), 1, 0.82, 0)
	GameTooltip:AddLine(T(L("Açık olan mührün çubuktaki düğmesi, bekleme süresindeki bir büyü gibi sayar. Sayı bitince düğme ve çerçeve parlar: şimdi yenile. Aşağıdaki kilit kapalıysa, sayarken basınca mühür yine atılır ve mana gider.",
		"The button of the Seal that is on counts down like a spell on cooldown. When the number is gone the button and the frame light up: press it again now. Without the lock below, a press while it counts casts the Seal all the same, for its mana.")), 1, 1, 1, true)
	GameTooltip:AddLine(T(L("Düğme: mührün bitimine kaç saniye kala. Sayının kendisi oyunun bekleme süresi sayıları ayarını izler.",
		"The button: how many seconds before the Seal's end. The number follows the game's own option for cooldown numbers.")), 0.75, 0.75, 0.75, true)
	GameTooltip:Show()
end

local function showKeyLockTip(row)
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	GameTooltip:AddLine(T(L("Mühür açıkken tuşu kilitle", "Lock the key while the Seal is on")), 1, 0.82, 0)
	GameTooltip:AddLine(T(L("Mühür atılınca aynı tuş, bitimine seçtiğin kadar saniye kalana dek bir şey yapmaz. Çerçeve ve düğme de aynı anda parlar. Başarısız atış kilitlemez, başka bir mühre hemen geçebilirsin.",
		"Once the Seal is cast, its key does nothing until so many seconds before its end as you choose. The frame and the button light up at the same time. A cast that fails locks nothing, and another Seal can be cast at once.")), 1, 1, 1, true)
	GameTooltip:AddLine(T(L("Düğmeler: ne zaman açılacağı, kilitliyken yine de atmak için basılı tutulacak tuş, uyarı yazısı.",
		"The buttons: when it opens, the key to hold to cast all the same, and the warning.")), 1, 1, 1, true)
	GameTooltip:AddLine(T(L("Yalnız oyunun kendi çubuklarındaki tuşlarda çalışır: fareyle tıklamada ve makroda kilit yoktur. Dövüşte süreyi basıştan sonra farenin ilk kıpırtısıyla saymaya başlar. Mühür erken silinirse basılı tutulacak tuşu kullan.",
		"For keys on the game's own bars: a mouse click and a macro have no lock. In a fight it counts from the first move of the mouse after the press. If the Seal is dispelled, use the key to hold.")), 0.75, 0.75, 0.75, true)
	GameTooltip:Show()
end

local function refreshSpellsPage()
	if not db then return end
	if masterBtn then
		masterBtn:SetText(db.enabled
			and (L("Durum: ", "Status: ") .. "|cff00ff00" .. L("AÇIK", "ON") .. "|r")
			or (L("Durum: ", "Status: ") .. "|cffff4444" .. L("KAPALI", "OFF") .. "|r"))
	end
	if previewBtn then
		previewBtn:SetText(Core.isTestMode() and L("Önizlemeyi Durdur", "Stop Preview") or L("Canlı Önizle", "Live Preview"))
	end

	for _, cb in ipairs(classBtns) do
		setLockedHighlight(cb, cb.classId == selectedClass)
	end

	-- Spec Set buttons for the selected class (Mage: Frost / Fire / Arcane / Frostfire, etc.)
	local sets = ns.SPEC_SETS and ns.SPEC_SETS[selectedClass]
	local activeSet = db.activeSpecSet and db.activeSpecSet[selectedClass]
	if specSetLbl then specSetLbl:SetShown(sets ~= nil and #sets > 0) end
	for i, sb in ipairs(specSetBtns) do
		local s = sets and sets[i]
		if s then
			sb.specId = s.id
			sb:SetText(ns.isTr() and s.nameTr or s.name)
			setLockedHighlight(sb, activeSet == s.id)
			sb:Show()
		else
			sb.specId = nil
			sb:Hide()
		end
	end

	local list = rulesForSelectedClass()
	local rules = #list
	for i = 1, rules do -- (its time is set right under the Seal)
		if list[i].againRules then
			table.insert(list, i + 1, SEAL_TIME)
			if ns.KeyLock.supported() then table.insert(list, i + 2, KEY_LOCK) end
			break
		end
	end
	local keep = ns.KeepUp.of(selectedClass)
	if keep then table.insert(list, 1, keep) end
	local totalPages = math.max(1, math.ceil(#list / RULES_PER_PAGE))
	if rulePage > totalPages then rulePage = totalPages end
	if rulePage < 1 then rulePage = 1 end

	local startIdx = (rulePage - 1) * RULES_PER_PAGE
	for i = 1, RULES_PER_PAGE do
		local r = ruleRows[i]
		local raw = list[startIdx + i]
		r.seal = raw == SEAL_TIME
		r.lock = raw == KEY_LOCK
		r.keep = keep and raw == keep and keep or nil
		r.tBtn:SetShown(not (r.seal or r.lock or r.keep))
		r.posBtn:SetShown(not (r.seal or r.keep))
		r.sndBtn:SetShown(not (r.seal or r.keep))
		if r.keep then
			local opt = db.keepUp[keep.id]
			r.ruleId = nil
			r.icon:SetTexture(keep.icon)
			r.dot:SetVertexColor(1, 0.82, 0, 1)
			r.title:SetText(L("Geri sayım: " .. keep.nameTr, "Countdown: " .. keep.name))
			r.desc:SetText(L("Yeniden basma anına kadar sayar.", "Counts to the moment to press again."))
			r.chk:SetChecked(opt.on and true or false)
			r.artBtn:SetText(format(L("Bitime %d sn kala", "%d s before the end"), opt.again))
			r:Show()
		elseif r.lock then
			r.ruleId = nil
			r.icon:SetTexture("Interface\\Icons\\INV_Misc_Key_03")
			r.dot:SetVertexColor(1, 0.82, 0, 1)
			r.title:SetText(L("Mühür açıkken tuşu kilitle", "Lock the key while the Seal is on"))
			r.desc:SetText(keyLockState())
			r.chk:SetChecked(db.sealLock and true or false)
			r.artBtn:SetText(format(L("Açılış: son %d sn", "Opens: last %d s"), db.sealAgain))
			r.posBtn:SetText(db.sealLockKey:sub(1, 1) .. db.sealLockKey:sub(2):lower())
			r.sndBtn:SetText(db.sealLockWarn and L("Uyarı: var", "Warn: on") or L("Uyarı: yok", "Warn: off"))
			r:Show()
		elseif r.seal then
			r.ruleId = nil
			r.icon:SetTexture("Interface\\Icons\\INV_Misc_PocketWatch_01")
			r.dot:SetVertexColor(1, 0.82, 0, 1)
			r.title:SetText(L("Mühür tuşunda geri sayım", "Countdown on the Seal's button"))
			r.desc:SetText(L("Yeniden basma anına kadar sayar.", "Counts to the moment to press again."))
			r.chk:SetChecked(db.sealCountdown and true or false)
			r.artBtn:SetText(format(L("Bitime %d sn kala", "%d s before the end"), db.sealAgain))
			r:Show()
		elseif raw then
			local eff = P.effectiveRule(raw, db.rules and db.rules[raw.id])
			r.ruleId = raw.id
			r.icon:SetTexture(Core.getRuleIcon(eff))
			local c = eff.color or { 1, 0.82, 0 }
			r.dot:SetVertexColor(c[1], c[2], c[3], 1)
			r.title:SetText(ns.isTr() and eff.nameTr or eff.name)
			r.desc:SetText(ns.isTr() and eff.descTr or eff.desc)
			r.chk:SetChecked(eff.enabled and true or false)
			r.artBtn:SetText(catalogName(ns.ART_STYLES, eff.art))
			r.posBtn:SetText(catalogName(ns.POSITIONS, eff.position))
			r.sndBtn:SetText(catalogName(ns.SOUNDS, eff.sound))
			r:Show()
		else
			r.ruleId = nil
			r:Hide()
		end
	end

	if pageInfoText then
		pageInfoText:SetText(format(L("Sayfa %d / %d (%d kural)", "Page %d / %d (%d rules)"), rulePage, totalPages, rules))
	end
	setEnabled(prevPageBtn, rulePage > 1)
	setEnabled(nextPageBtn, rulePage < totalPages)
end

local function buildSpellsPage(p)
	masterBtn = button(p, "", 136, 22, function()
		db.enabled = not db.enabled
		Core.changed()
	end)
	at(masterBtn, p, 0, -2)

	previewBtn = button(p, L("Canlı Önizle", "Live Preview"), 126, 22, function()
		if Core.isTestMode() then
			Core.stopPreview()
		else
			if Core.setTestMode(true, selectedClass) then
				UI.hideForPreview(L("Bitir / Panele Dön", "Stop / Back to Panel"))
			end
		end
	end)
	previewBtn:SetPoint("LEFT", masterBtn, "RIGHT", 8, 0)

	local hintLbl = label(p, L("Sınıfı seçin, sonra büyünün görselini Görsel'e tıklayıp değiştirin.", "Pick a class, then click a spell's Skill Art to change its picture."), 278, -6, F_SMALL)
	hintLbl:SetWidth(374)
	if hintLbl.SetWordWrap then hintLbl:SetWordWrap(false) end

	-- 2 rows of 5 native Blizzard buttons for all 9 classes + Global
	for i, cinfo in ipairs(ns.CLASSES) do
		local col = (i - 1) % 5
		local rowIdx = math.floor((i - 1) / 5)
		local b = button(p, ns.isTr() and cinfo.nameTr or cinfo.name, 126, 22, function()
			selectedClass = cinfo.id
			rulePage = 1
			refreshSpellsPage()
		end)
		at(b, p, col * 132, -30 - rowIdx * 24)
		b.classId = cinfo.id
		classBtns[#classBtns + 1] = b
	end

	-- 1-Click Spec Set Theme Row (Art + Build Multi-Proc Colors + Build Glow Style for all 9 classes!)
	specSetLbl = label(p, L("Build Seti:", "Build Set:"), 4, -84, F_GOLD)
	for i = 1, 5 do
		local sb = button(p, "", 111, 22, function(self)
			if self.specId then
				Core.applySpecSet(selectedClass, self.specId)
				if Core.setTestMode(true, selectedClass) then
					UI.hideForPreview(L("Bitir / Panele Dön", "Stop / Back to Panel"))
				end
			end
		end)
		at(sb, p, 82 + (i - 1) * 115, -81)
		sb:Hide()
		specSetBtns[i] = sb
	end

	label(p, L("Büyü / Proc", "Spell / Proc"), 6, -110, F_SMALL)
	label(p, L("Görsel (Skill)", "Skill Art"), 286, -110, F_SMALL)
	label(p, L("Yer", "Slot"), 432, -110, F_SMALL)
	label(p, L("Ses", "Sound"), 520, -110, F_SMALL)
	label(p, L("Dene", "Test"), 608, -110, F_SMALL)

	for i = 1, RULES_PER_PAGE do
		local r = rowFrame(p, 0, -126 - (i - 1) * 42, PAGE_W, 38)
		local chk = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
		chk:SetSize(22, 22)
		chk:SetPoint("LEFT", r, "LEFT", 4, 0)
		if chk.text then chk.text:SetText("") end
		if chk.Text then chk.Text:SetText("") end
		chk:SetScript("OnClick", function(self)
			if r.keep then
				db.keepUp[r.keep.id].on = self:GetChecked() and true or false
				Core.changed()
			elseif r.lock then
				db.sealLock = self:GetChecked() and true or false
				Core.changed()
			elseif r.seal then
				db.sealCountdown = self:GetChecked() and true or false
				Core.changed()
			elseif r.ruleId then
				Core.setRuleOverride(r.ruleId, "enabled", self:GetChecked() and true or false)
			end
		end)
		r.chk = chk

		local dot = r:CreateTexture(nil, "ARTWORK")
		dot:SetSize(4, 26)
		dot:SetPoint("LEFT", chk, "RIGHT", 2, 0)
		dot:SetTexture(WHITE8)
		r.dot = dot

		local icon = r:CreateTexture(nil, "ARTWORK")
		icon:SetSize(26, 26)
		icon:SetPoint("LEFT", dot, "RIGHT", 6, 0)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.icon = icon

		local title = text(r, F_WHITE)
		title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, 1)
		title:SetSize(208, 14)
		if title.SetWordWrap then title:SetWordWrap(false) end
		if title.SetMaxLines then title:SetMaxLines(1) end
		r.title = title

		local desc = text(r, F_SMALL)
		desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
		desc:SetSize(208, 13)
		if desc.SetWordWrap then desc:SetWordWrap(false) end
		if desc.SetMaxLines then desc:SetMaxLines(1) end
		r.desc = desc

		r:EnableMouse(true)
		r:SetScript("OnEnter", function(self)
			if GameTooltip and self.keep then return showKeepTip(self) end
			if GameTooltip and self.lock then return showKeyLockTip(self) end
			if GameTooltip and self.seal then return showSealTimeTip(self) end
			if not (GameTooltip and self.ruleId) then return end
			local raw = findRawRule(self.ruleId)
			if not raw then return end
			local eff = P.effectiveRule(raw, db and db.rules and db.rules[self.ruleId])
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(T(ns.isTr() and eff.nameTr or eff.name), 1, 0.82, 0)
			GameTooltip:AddLine(T(ns.isTr() and eff.descTr or eff.desc), 1, 1, 1, true)
			GameTooltip:Show()
		end)
		r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

		-- Per-skill Visual Overlay Picker button (lets ANY class pick ANY picture!)
		local artBtn = button(r, "", 142, 22, function()
			if r.keep then
				local opt = db.keepUp[r.keep.id]
				opt.again = nextValue(SEAL_AGAIN, opt.again)
				Core.changed()
			elseif r.seal or r.lock then
				db.sealAgain = nextValue(SEAL_AGAIN, db.sealAgain)
				Core.changed()
			elseif r.ruleId then
				UI.openRuleArtPicker(r.ruleId)
			end
		end, true)
		artBtn:SetScript("OnEnter", function(self)
			if not GameTooltip then return end
			if r.keep then return showKeepTip(r) end
			if r.lock then return showKeyLockTip(r) end
			if r.seal then return showSealTimeTip(r) end
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:AddLine(T(L("Overlay Görseli Seç", "Pick Overlay Art")), 1, 0.82, 0)
			GameTooltip:AddLine(T(L("Oyunun proc görselleri, buff'ın kendi ikonu için çerçeveler ve bizim görsellerimiz.",
				"The game's proc pictures, frames for the buff's own icon, and our own pictures.")), 1, 1, 1, true)
			GameTooltip:Show()
		end)
		artBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		artBtn:SetPoint("LEFT", r, "LEFT", 282, 0)
		r.artBtn = artBtn

		local posBtn = button(r, "", 84, 22, function()
			if r.lock then
				db.sealLockKey = nextValue(ns.KeyLock.HOLD, db.sealLockKey)
				Core.changed()
			elseif r.ruleId then
				nextSlot(r.ruleId)
			end
		end, true)
		posBtn:SetPoint("LEFT", artBtn, "RIGHT", 4, 0)
		r.posBtn = posBtn

		local sndBtn = button(r, "", 82, 22, function()
			if r.lock then
				db.sealLockWarn = not db.sealLockWarn
				Core.changed()
			end
			if not r.ruleId then return end
			local raw = ns.RULE_BY_ID[r.ruleId]
			if not raw and db.customRules then
				for _, cr in ipairs(db.customRules) do if cr.id == r.ruleId then raw = cr; break end end
			end
			if not raw then return end
			local eff = P.effectiveRule(raw, db.rules and db.rules[r.ruleId])
			local nxt = nextInCatalog(ns.SOUNDS, eff.sound)
			if nxt ~= "none" and db and not db.soundEnabled then
				db.soundEnabled = true
			end
			Core.setRuleOverride(r.ruleId, "sound", nxt)
			Core.playSound(nxt, true)
		end, true)
		sndBtn:SetPoint("LEFT", posBtn, "RIGHT", 4, 0)
		r.sndBtn = sndBtn

		local tBtn = button(r, L("Test", "Test"), 48, 22, function()
			if r.ruleId and Core.previewRule(r.ruleId) ~= false then
				UI.hideForPreview(L("Bitir / Panele Dön", "Stop / Back to Panel"))
			end
		end, true)
		tBtn:SetPoint("LEFT", sndBtn, "RIGHT", 4, 0)
		r.tBtn = tBtn

		ruleRows[i] = r
	end

	prevPageBtn = button(p, "<", 28, 22, function()
		if rulePage > 1 then rulePage = rulePage - 1; refreshSpellsPage() end
	end)
	prevPageBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 2)

	pageInfoText = text(p, F_SMALL)
	pageInfoText:SetPoint("LEFT", prevPageBtn, "RIGHT", 10, 0)

	nextPageBtn = button(p, ">", 28, 22, function()
		rulePage = rulePage + 1
		refreshSpellsPage()
	end)
	nextPageBtn:SetPoint("LEFT", prevPageBtn, "RIGHT", 168, 0)
end

-- ---------------------------------------------------------------------------------------------
-- Page 2: Mouse HUD & Comet Sparkle Studio (14 Center Cores + 12 Shooting-Star Trails!)

local function activeCursorColor()
	local pClass = Core and Core.playerClass() or "MAGE"
	local preset = ns.CLASS_CURSOR_PRESETS[pClass] or ns.CLASS_CURSOR_PRESETS.MAGE
	if db and db.cursorColorMode == "class" then
		return preset.color
	end
	if db and type(db.cursorCustomColor) == "table" then
		return db.cursorCustomColor
	end
	return { 0.45, 0.88, 1.00 }
end

local function refreshCursorStylePicker()
	if not (cursorStylePicker and db) then return end
	local pClass = Core.playerClass()
	local preset = ns.CLASS_CURSOR_PRESETS[pClass] or ns.CLASS_CURSOR_PRESETS.MAGE
	local c = activeCursorColor()
	for _, card in ipairs(cursorStyleCards) do
		local isSel = (db.cursorStyle == card.styleId)
		if card.SetBackdropBorderColor then
			if isSel then
				card:SetBackdropColor(0.16, 0.13, 0.05, 0.96)
				card:SetBackdropBorderColor(1, 0.84, 0.22, 1)
			else
				card:SetBackdropColor(0.05, 0.05, 0.08, 0.86)
				card:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.65)
			end
		end
		local effStyle = (card.styleId == "class_auto") and preset.style
			or (card.styleId == "trail_only" and "comet_star") or card.styleId
		card.preview:SetTexture(ns.TEX["cursor_" .. effStyle] or ns.TEX.cursor_rune_ring)
		if card.styleId == "trail_only" then
			card.preview:SetVertexColor(c[1], c[2], c[3], 0.45)
		else
			card.preview:SetVertexColor(c[1], c[2], c[3], 1)
		end
	end
end

local function buildCursorStylePicker()
	if cursorStylePicker then return cursorStylePicker end
	local f = CreateFrame("Frame", "SpellForeverCursorStylePicker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(606, 408)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	if f.SetBackdrop then
		f:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 16, edgeSize = 24,
			insets = { left = 6, right = 6, top = 6, bottom = 6 },
		})
		f:SetBackdropColor(0.04, 0.04, 0.07, 0.96)
	end

	label(f, L("İmleç Halkası & Çekirdek Seç (14 Stil)", "Pick Cursor Ring & Core (14 Styles)"), 16, -14, F_HEAD)
	label(f, L("Herhangi bir karta tıkla — anında imlecinde canlı uygulanır!", "Click any card — applies live on your mouse cursor immediately!"), 16, -32, F_SMALL)
	local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
	if not (ok and close) then close = button(f, "X", 22, 20) end
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function() f:Hide() end)

	for i, st in ipairs(ns.CURSOR_STYLES) do
		local col = (i - 1) % 4
		local rowIdx = math.floor((i - 1) / 4)
		local card = CreateFrame("Button", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
		card:SetSize(138, 78)
		at(card, f, 14 + col * 146, -58 - rowIdx * 84)
		if card.SetBackdrop then
			card:SetBackdrop(BACKDROP_THIN)
			card:SetBackdropColor(0.05, 0.05, 0.08, 0.86)
			card:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.65)
		end
		local prev = card:CreateTexture(nil, "ARTWORK")
		prev:SetSize(46, 46)
		prev:SetPoint("TOP", card, "TOP", 0, -6)
		prev:SetBlendMode("ADD")
		card.preview = prev

		local lbl = text(card, F_SMALL, "CENTER")
		lbl:SetPoint("BOTTOM", card, "BOTTOM", 0, 5)
		lbl:SetSize(130, 14)
		if lbl.SetWordWrap then lbl:SetWordWrap(false) end
		if lbl.SetMaxLines then lbl:SetMaxLines(1) end
		lbl:SetText(ns.isTr() and st.nameTr or st.name)

		card.styleId = st.id
		card:SetScript("OnClick", function()
			db.cursorStyle = st.id
			Core.changed()
			refreshCursorStylePicker()
		end)
		cursorStyleCards[#cursorStyleCards + 1] = card
	end

	f:SetScript("OnHide", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
		if Core and Core.evaluate then Core.evaluate() end
	end)
	f:Hide()
	if UISpecialFrames then tinsert(UISpecialFrames, "SpellForeverCursorStylePicker") end
	cursorStylePicker = f
	return f
end

local function refreshCursorTrailPicker()
	if not (cursorTrailPicker and db) then return end
	local c = activeCursorColor()
	for _, card in ipairs(cursorTrailCards) do
		local isSel = (db.cursorTrail == card.trailId)
		if card.SetBackdropBorderColor then
			if isSel then
				card:SetBackdropColor(0.16, 0.13, 0.05, 0.96)
				card:SetBackdropBorderColor(1, 0.84, 0.22, 1)
			else
				card:SetBackdropColor(0.05, 0.05, 0.08, 0.86)
				card:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.65)
			end
		end
		local tr = ns.CURSOR_TRAIL_BY_ID and ns.CURSOR_TRAIL_BY_ID[card.trailId]
		if tr and tr.tex and ns.TEX[tr.tex] then
			card.preview:SetTexture(ns.TEX[tr.tex])
			if tr.color == "rainbow" then
				card.preview:SetVertexColor(1.0, 0.48, 0.88, 1)
			elseif type(tr.color) == "table" then
				card.preview:SetVertexColor(tr.color[1], tr.color[2], tr.color[3], 1)
			else
				card.preview:SetVertexColor(c[1], c[2], c[3], 1)
			end
			card.preview:Show()
		else
			card.preview:Hide()
		end
	end
end

local function buildCursorTrailPicker()
	if cursorTrailPicker then return cursorTrailPicker end
	local f = CreateFrame("Frame", "SpellForeverCursorTrailPicker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
	f:SetSize(606, 326)
	f:SetFrameStrata("DIALOG")
	f:SetToplevel(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self) self:StartMoving() end)
	f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
	if f.SetBackdrop then
		f:SetBackdrop({
			bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
			edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
			tile = true, tileSize = 16, edgeSize = 24,
			insets = { left = 6, right = 6, top = 6, bottom = 6 },
		})
		f:SetBackdropColor(0.04, 0.04, 0.07, 0.96)
	end

	label(f, L("Kuyruklu Yıldız & Parıltı İzi Seç (12 Efekt)", "Pick Comet & Sparkle Trail (12 Effects)"), 16, -14, F_HEAD)
	label(f, L("Tıklayıp fareni oynat — kuyruklu yıldız izi anında canlı görünür!", "Click and wave your mouse — comet sparkle trail updates live!"), 16, -32, F_SMALL)
	local ok, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
	if not (ok and close) then close = button(f, "X", 22, 20) end
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function() f:Hide() end)

	for i, tr in ipairs(ns.CURSOR_TRAILS) do
		local col = (i - 1) % 4
		local rowIdx = math.floor((i - 1) / 4)
		local card = CreateFrame("Button", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
		card:SetSize(138, 78)
		at(card, f, 14 + col * 146, -58 - rowIdx * 84)
		if card.SetBackdrop then
			card:SetBackdrop(BACKDROP_THIN)
			card:SetBackdropColor(0.05, 0.05, 0.08, 0.86)
			card:SetBackdropBorderColor(0.45, 0.38, 0.22, 0.65)
		end
		local prev = card:CreateTexture(nil, "ARTWORK")
		prev:SetSize(44, 44)
		prev:SetPoint("TOP", card, "TOP", 0, -8)
		prev:SetBlendMode("ADD")
		card.preview = prev

		local lbl = text(card, F_SMALL, "CENTER")
		lbl:SetPoint("BOTTOM", card, "BOTTOM", 0, 5)
		lbl:SetSize(130, 14)
		if lbl.SetWordWrap then lbl:SetWordWrap(false) end
		if lbl.SetMaxLines then lbl:SetMaxLines(1) end
		lbl:SetText(ns.isTr() and tr.nameTr or tr.name)

		card.trailId = tr.id
		card:SetScript("OnClick", function()
			db.cursorTrail = tr.id
			Core.changed()
			refreshCursorTrailPicker()
		end)
		cursorTrailCards[#cursorTrailCards + 1] = card
	end

	f:SetScript("OnHide", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
		if Core and Core.evaluate then Core.evaluate() end
	end)
	f:Hide()
	if UISpecialFrames then tinsert(UISpecialFrames, "SpellForeverCursorTrailPicker") end
	cursorTrailPicker = f
	return f
end

local function refreshMousePage()
	if not db then return end
	local pClass = Core.playerClass()
	local preset = ns.CLASS_CURSOR_PRESETS[pClass] or ns.CLASS_CURSOR_PRESETS.MAGE
	local c = activeCursorColor()

	if cursorStyleCardPrev then
		local effStyle = (db.cursorStyle == "class_auto") and preset.style
			or (db.cursorStyle == "trail_only" and "comet_star") or (db.cursorStyle or "comet_star")
		cursorStyleCardPrev:SetTexture(ns.TEX["cursor_" .. effStyle] or ns.TEX.cursor_comet_star)
		cursorStyleCardPrev:SetVertexColor(c[1], c[2], c[3], db.cursorStyle == "trail_only" and 0.45 or 1)
	end
	if cursorStyleCardName then
		cursorStyleCardName:SetText(catalogName(ns.CURSOR_STYLES, db.cursorStyle or "comet_star"))
	end

	local trDef = ns.CURSOR_TRAIL_BY_ID and ns.CURSOR_TRAIL_BY_ID[db.cursorTrail or "comet_star"]
	if cursorTrailCardPrev then
		if trDef and trDef.tex and ns.TEX[trDef.tex] then
			cursorTrailCardPrev:SetTexture(ns.TEX[trDef.tex])
			if trDef.color == "rainbow" then
				cursorTrailCardPrev:SetVertexColor(1.0, 0.48, 0.88, 1)
			elseif type(trDef.color) == "table" then
				cursorTrailCardPrev:SetVertexColor(trDef.color[1], trDef.color[2], trDef.color[3], 1)
			else
				cursorTrailCardPrev:SetVertexColor(c[1], c[2], c[3], 1)
			end
			cursorTrailCardPrev:Show()
		else
			cursorTrailCardPrev:Hide()
		end
	end
	if cursorTrailCardName then
		cursorTrailCardName:SetText(catalogName(ns.CURSOR_TRAILS, db.cursorTrail or "comet_star"))
	end

	for _, b in ipairs(cursorQuickBtns) do setLockedHighlight(b, db.cursorTrail == b.valId) end
	for _, b in ipairs(cursorTrailLenBtns) do setLockedHighlight(b, (db.cursorTrailLength or "medium") == b.valId) end
	for _, b in ipairs(cursorSizeBtns) do setLockedHighlight(b, db.cursorSize == b.valId) end
	for _, b in ipairs(cursorModeBtns) do setLockedHighlight(b, db.cursorMode == b.valId) end
	for _, b in ipairs(cursorColorBtns) do
		local isSel = false
		if b.mode == "class" then
			isSel = (db.cursorColorMode == "class")
		elseif db.cursorColorMode ~= "class" and type(db.cursorCustomColor) == "table" then
			local col = b.color
			isSel = math.abs(db.cursorCustomColor[1] - col[1]) < 0.02
				and math.abs(db.cursorCustomColor[2] - col[2]) < 0.02
				and math.abs(db.cursorCustomColor[3] - col[3]) < 0.02
		end
		setLockedHighlight(b, isSel)
	end
	if cursorStylePicker and cursorStylePicker:IsShown() then refreshCursorStylePicker() end
	if cursorTrailPicker and cursorTrailPicker:IsShown() then refreshCursorTrailPicker() end
end

local function buildMousePage(p)
	check(p, L("Mouse HUD Aktif", "Enable Mouse HUD"), 0, -2, "cursorEnabled")
	check(p, L("İmleç Ucunda Parıltı Çekirdeği (Kuyruklu Yıldız Başı)", "Sparkle Comet Head on cursor tip"), 186, -2, "cursorSparkleCore")

	-- Two visual gallery cards side-by-side: 14 Center Ring/Core Styles + 12 Comet/Sparkle Trails!
	local styleCard = rowFrame(p, 0, -30, 322, 60)
	local sPrev = styleCard:CreateTexture(nil, "ARTWORK")
	sPrev:SetSize(44, 44)
	sPrev:SetPoint("LEFT", styleCard, "LEFT", 8, 0)
	sPrev:SetBlendMode("ADD")
	cursorStyleCardPrev = sPrev

	local sHdr = label(styleCard, L("İmleç Halkası / Çekirdek", "Cursor Ring / Core"), 60, -8, F_SMALL)
	sHdr:SetWidth(140)
	cursorStyleCardName = text(styleCard, F_GOLD)
	cursorStyleCardName:SetPoint("TOPLEFT", sHdr, "BOTTOMLEFT", 0, -4)
	cursorStyleCardName:SetSize(142, 16)
	if cursorStyleCardName.SetWordWrap then cursorStyleCardName:SetWordWrap(false) end

	local pickStyleBtn = button(styleCard, L("14 Stil Seç...", "14 Styles..."), 104, 24, function()
		if cursorTrailPicker then cursorTrailPicker:Hide() end
		local f = buildCursorStylePicker()
		f:ClearAllPoints()
		f:SetPoint("CENTER", main, "CENTER", 0, 0)
		refreshCursorStylePicker()
		f:Show()
	end, true)
	pickStyleBtn:SetPoint("RIGHT", styleCard, "RIGHT", -8, 0)

	local trailCard = rowFrame(p, 334, -30, 322, 60)
	local tPrev = trailCard:CreateTexture(nil, "ARTWORK")
	tPrev:SetSize(42, 42)
	tPrev:SetPoint("LEFT", trailCard, "LEFT", 8, 0)
	tPrev:SetBlendMode("ADD")
	cursorTrailCardPrev = tPrev

	local tHdr = label(trailCard, L("Kuyruklu Yıldız / Parıltı İzi", "Comet / Sparkle Trail"), 60, -8, F_SMALL)
	tHdr:SetWidth(144)
	cursorTrailCardName = text(trailCard, F_GOLD)
	cursorTrailCardName:SetPoint("TOPLEFT", tHdr, "BOTTOMLEFT", 0, -4)
	cursorTrailCardName:SetSize(144, 16)
	if cursorTrailCardName.SetWordWrap then cursorTrailCardName:SetWordWrap(false) end

	local pickTrailBtn = button(trailCard, L("12 İz Seç...", "12 Trails..."), 104, 24, function()
		if cursorStylePicker then cursorStylePicker:Hide() end
		local f = buildCursorTrailPicker()
		f:ClearAllPoints()
		f:SetPoint("CENTER", main, "CENTER", 0, 0)
		refreshCursorTrailPicker()
		f:Show()
	end, true)
	pickTrailBtn:SetPoint("RIGHT", trailCard, "RIGHT", -8, 0)

	-- Quick 1-click Comet Trail presets right on the tab
	label(p, L("Hızlı İz", "Quick Trail"), 4, -104, F_SMALL)
	local quickList = {
		{ id = "comet_star",     tr = "Kuyruklu",  en = "Starlight" },
		{ id = "rainbow_comet",  tr = "Gökkuşağı", en = "Rainbow" },
		{ id = "fire_ember",     tr = "Anka Ateşi",en = "Phoenix" },
		{ id = "frost_crystals", tr = "Buz İzi",   en = "Frost" },
		{ id = "sparkle_dust",   tr = "Parıltı",   en = "Stardust" },
		{ id = "off",            tr = "Kapalı",    en = "Off" },
	}
	for i, q in ipairs(quickList) do
		local qb = button(p, L(q.tr, q.en), 92, 22, function()
			db.cursorTrail = q.id
			Core.changed()
		end, true)
		at(qb, p, 72 + (i - 1) * 97, -100)
		qb.valId = q.id
		cursorQuickBtns[#cursorQuickBtns + 1] = qb
	end

	label(p, L("Kuyruk", "Length"), 4, -134, F_SMALL)
	for i, tl in ipairs(ns.CURSOR_TRAIL_LENGTHS) do
		local lb = button(p, ns.isTr() and tl.nameTr or tl.name, 114, 22, function()
			db.cursorTrailLength = tl.id
			Core.changed()
		end, true)
		at(lb, p, 72 + (i - 1) * 120, -130)
		lb.valId = tl.id
		cursorTrailLenBtns[#cursorTrailLenBtns + 1] = lb
	end

	label(p, L("Renk", "Color"), 4, -164, F_SMALL)
	local clsBtn = button(p, L("Sınıf", "Class"), 62, 22, function()
		db.cursorColorMode = "class"
		Core.changed()
	end, true)
	at(clsBtn, p, 72, -160)
	clsBtn.mode = "class"
	cursorColorBtns[#cursorColorBtns + 1] = clsBtn

	for i, cp in ipairs(ns.COLOR_PRESETS) do
		local sb = button(p, cp.name, 60, 22, function()
			db.cursorColorMode = "custom"
			db.cursorCustomColor = { cp.color[1], cp.color[2], cp.color[3] }
			Core.changed()
		end, true)
		at(sb, p, 140 + (i - 1) * 64, -160)
		local bar = sb:CreateTexture(nil, "OVERLAY")
		bar:SetPoint("BOTTOMLEFT", sb, "BOTTOMLEFT", 4, 2)
		bar:SetPoint("BOTTOMRIGHT", sb, "BOTTOMRIGHT", -4, 2)
		bar:SetHeight(2)
		bar:SetTexture(WHITE8)
		bar:SetVertexColor(cp.color[1], cp.color[2], cp.color[3], 0.95)
		sb.mode = "custom"
		sb.color = cp.color
		cursorColorBtns[#cursorColorBtns + 1] = sb
	end

	label(p, L("Boyut", "Size"), 4, -194, F_SMALL)
	for i, sz in ipairs(ns.CURSOR_SIZES) do
		local b = button(p, ns.isTr() and sz.nameTr or sz.name, 114, 22, function()
			db.cursorSize = sz.id
			Core.changed()
		end, true)
		at(b, p, 72 + (i - 1) * 120, -190)
		b.valId = sz.id
		cursorSizeBtns[#cursorSizeBtns + 1] = b
	end

	label(p, L("Görünüm", "Show"), 4, -224, F_SMALL)
	for i, md in ipairs(ns.CURSOR_MODES) do
		local b = button(p, ns.isTr() and md.nameTr or md.name, 146, 22, function()
			db.cursorMode = md.id
			Core.changed()
		end, true)
		at(b, p, 72 + (i - 1) * 152, -220)
		b.valId = md.id
		cursorModeBtns[#cursorModeBtns + 1] = b
	end

	check(p, L("Proc tetiklenince renk & parlama tepkisi", "Flare into active proc color & pulse"), 0, -252, "cursorProcReact")
	check(p, L("Yumuşak dönüş animasyonu", "Smooth spin animation"), 334, -252, "cursorSpin")
	check(p, L("İç GCD / Cast ilerleme halkası", "Inner circular GCD / Cast sweep"), 0, -278, "cursorGcd")

	stepper(p, L("Saydamlık", "Opacity"), 334, -280, "cursorAlpha", 0.05, 0.25, 1.0, function(v)
		return format("%d%%", math.floor(v * 100 + 0.5))
	end, 92)

	check(p, L("Sağ tık / sürükleme / haritada gizle", "Hide on Mouselook, Drag & Map"), 0, -304, "cursorHideOnMouselook")
	check(p, L("Savaş dışı hareketsizken kıs & sol", "Soft OOC & Idle Fade"), 334, -304, "cursorIdleFade")

	local hwNote = label(p, L(
		"Not: WoW eldiven imlecini tamamen silmeye izin vermez; efektler tüm pencerelerin üstünde ama Tooltip altında (FULLSCREEN) çalışır.",
		"Note: WoW prevents hiding the OS gauntlet cursor; effects layer cleanly above panels & pickers while staying under Tooltips (FULLSCREEN)."), 2, -334, F_SMALL)
	hwNote:SetWidth(PAGE_W - 4)
	hwNote:SetJustifyH("LEFT")

	p:HookScript("OnShow", function() if Core and Core.evaluate then Core.evaluate() end end)
	p:HookScript("OnHide", function()
		if cursorStylePicker then cursorStylePicker:Hide() end
		if cursorTrailPicker then cursorTrailPicker:Hide() end
		if Core and Core.evaluate then Core.evaluate() end
	end)
end

-- ---------------------------------------------------------------------------------------------
-- Page 3: Custom Rule Builder & Live Buff Catcher

local function durationText(seconds)
	if not seconds or seconds <= 0 then return "" end
	if seconds <= 180 then return format(" (%ds)", math.floor(seconds + 0.5)) end
	if seconds < 5400 then return format(L(" (%d dk)", " (%dm)"), math.floor(seconds / 60 + 0.5)) end
	return format(L(" (%d sa)", " (%dh)"), math.floor(seconds / 3600 + 0.5))
end

local function refreshCustomPage()
	if not db then return end
	local recent = Core.recentAuras()
	local pages = math.max(1, math.ceil(#recent / CATCHER_ROWS))
	catcherPage = math.max(1, math.min(catcherPage, pages))
	catcherPageText:SetText(format("%d / %d", catcherPage, pages))
	catcherPageText:SetShown(pages > 1)
	catcherPrevBtn:SetShown(pages > 1)
	catcherNextBtn:SetShown(pages > 1)
	setEnabled(catcherPrevBtn, catcherPage > 1)
	setEnabled(catcherNextBtn, catcherPage < pages)
	for i = 1, CATCHER_ROWS do
		local row = catcherRows[i]
		local a = recent[(catcherPage - 1) * CATCHER_ROWS + i]
		if a then
			row.entry = a
			row.icon:SetTexture(a.icon)
			local idTxt = a.spellId and (" #" .. a.spellId) or ""
			row.text:SetText(a.name .. idTxt .. durationText(a.duration))
			row:Show()
		else
			row.entry = nil
			row:Hide()
		end
	end

	local customs = db.customRules or {}
	local totalPages = math.max(1, math.ceil(#customs / CUSTOM_ROWS))
	if customPage > totalPages then customPage = totalPages end
	if customPage < 1 then customPage = 1 end
	local startIdx = (customPage - 1) * CUSTOM_ROWS
	for i = 1, CUSTOM_ROWS do
		local row = customRows[i]
		local r = customs[startIdx + i]
		if r then
			local eff = P.effectiveRule(r, db.rules and db.rules[r.id])
			row.ruleId = r.id
			row.icon:SetTexture(Core.getRuleIcon(eff))
			row.text:SetText(eff.name)
			row.artBtn:SetText(catalogName(ns.ART_STYLES, eff.art))
			row.posBtn:SetText(catalogName(ns.POSITIONS, eff.position))
			row:Show()
		else
			row.ruleId = nil
			row:Hide()
		end
	end
	if customPageText then
		customPageText:SetText(format(L("%d / %d (%d)", "%d / %d (%d)"), customPage, totalPages, #customs))
		local multi = #customs > CUSTOM_ROWS
		if customPrevBtn then customPrevBtn:SetShown(multi); setEnabled(customPrevBtn, customPage > 1) end
		if customNextBtn then customNextBtn:SetShown(multi); setEnabled(customNextBtn, customPage < totalPages) end
		customPageText:SetShown(multi)
	end
end

local function buildCustomPage(p)
	label(p, L("Canlı Buff Yakalayıcı", "Live Buff Catcher"), 0, -2, F_HEAD)
	label(p, L("Önce üzerinizdeki buff'lar, sonra son görülenler:", "On you now, then the last ones seen:"), 0, -20, F_SMALL)

	local function turnPage(by)
		catcherPage = catcherPage + by
		refreshCustomPage()
	end
	catcherPrevBtn = button(p, "<", 24, 18, function() turnPage(-1) end, true)
	at(catcherPrevBtn, p, 228, 0)
	catcherPageText = text(p, F_SMALL)
	catcherPageText:SetPoint("LEFT", catcherPrevBtn, "RIGHT", 6, 0)
	catcherNextBtn = button(p, ">", 24, 18, function() turnPage(1) end, true)
	catcherNextBtn:SetPoint("LEFT", catcherPrevBtn, "RIGHT", 44, 0)

	for i = 1, CATCHER_ROWS do
		local r = rowFrame(p, 0, -40 - (i - 1) * 34, 320, 30)
		r:EnableMouseWheel(true)
		r:SetScript("OnMouseWheel", function(_, delta) turnPage(delta > 0 and -1 or 1) end)
		local icon = r:CreateTexture(nil, "ARTWORK")
		icon:SetSize(22, 22)
		icon:SetPoint("LEFT", r, "LEFT", 6, 0)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.icon = icon

		local fs = text(r, F_WHITE)
		fs:SetPoint("LEFT", icon, "RIGHT", 6, 0)
		fs:SetSize(212, 16)
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		if fs.SetMaxLines then fs:SetMaxLines(1) end
		r.text = fs

		local addBtn = button(r, L("+ Ekle", "+ Add"), 62, 20, function()
			if not r.entry then return end
			local e = r.entry
			customPage = math.huge -- show the new rule: it is the last one
			Core.addCustomRule({
				name = e.name,
				spellId = e.spellId,
				auraName = e.name,
				icon = e.icon,
				trigger = e.trigger or "buff",
				class = Core.playerClass(),
				art = ns.ART_STYLES[customArtIdx].id,
				position = ns.POSITIONS[customPosIdx].id,
			})
			ns.Print(L("Özel kural eklendi: ", "Custom rule added: ") .. e.name)
		end, true)
		addBtn:SetPoint("RIGHT", r, "RIGHT", -5, 0)
		catcherRows[i] = r
	end

	label(p, L("Manuel Özel Büyü / Trinket", "Add Custom Spell / Trinket"), 336, -2, F_HEAD)
	label(p, L("Görünen ad:", "Display name:"), 336, -24, F_SMALL)
	customNameEdit = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
	customNameEdit:SetSize(314, 20)
	at(customNameEdit, p, 340, -40)
	customNameEdit:SetAutoFocus(false)
	customNameEdit:SetFontObject(F_WHITE)

	label(p, L("Buff adı veya Spell ID (ör: 48108, Hot Streak):", "Aura name or Spell ID (e.g. 48108, Hot Streak):"), 336, -66, F_SMALL)
	customAuraEdit = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
	customAuraEdit:SetSize(314, 20)
	at(customAuraEdit, p, 340, -82)
	customAuraEdit:SetAutoFocus(false)
	customAuraEdit:SetFontObject(F_WHITE)

	label(p, L("Parlatılacak aksiyon büyüsü (opsiyonel):", "Action bar spell to glow (optional):"), 336, -108, F_SMALL)
	customGlowEdit = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
	customGlowEdit:SetSize(314, 20)
	at(customGlowEdit, p, 340, -124)
	customGlowEdit:SetAutoFocus(false)
	customGlowEdit:SetFontObject(F_WHITE)

	local function doSaveCustom()
		local auraRaw = strtrim(customAuraEdit:GetText() or "")
		if auraRaw == "" then
			ns.Print(L("Lütfen bir buff adı veya Spell ID girin.", "Please enter a buff name or Spell ID."))
			return
		end
		customPage = math.huge
		Core.addCustomRule({
			name = strtrim(customNameEdit:GetText() or ""),
			auraInput = auraRaw,
			glowInput = strtrim(customGlowEdit:GetText() or ""),
			art = ns.ART_STYLES[customArtIdx].id,
			position = ns.POSITIONS[customPosIdx].id,
			class = "ALL",
		})
		customNameEdit:SetText("")
		customAuraEdit:SetText("")
		customGlowEdit:SetText("")
		customNameEdit:ClearFocus()
		customAuraEdit:ClearFocus()
		customGlowEdit:ClearFocus()
	end

	customNameEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	customNameEdit:SetScript("OnEnterPressed", function() customAuraEdit:SetFocus() end)
	customNameEdit:SetScript("OnTabPressed", function() customAuraEdit:SetFocus() end)
	customAuraEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	customAuraEdit:SetScript("OnEnterPressed", function() customGlowEdit:SetFocus() end)
	customAuraEdit:SetScript("OnTabPressed", function() customGlowEdit:SetFocus() end)
	customGlowEdit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
	customGlowEdit:SetScript("OnEnterPressed", doSaveCustom)
	customGlowEdit:SetScript("OnTabPressed", function() customNameEdit:SetFocus() end)

	customArtIdx = indexOfId(ns.ART_STYLES, displayArtId(ns.ART_STYLES[customArtIdx].id))
	customArtBtn = button(p, L("Görsel: ", "Art: ") .. catalogName(ns.ART_STYLES, ns.ART_STYLES[customArtIdx].id), 154, 22, function()
		local curArt = displayArtId(ns.ART_STYLES[customArtIdx].id)
		openArtPickerWith({
			title = L("Özel Kural", "Custom Rule"),
			currentArt = curArt,
			group = artGroupOf(curArt, artKindOf(curArt) == "crown"),
			canReset = false,
			onPick = function(artId, kind)
				customArtIdx = indexOfId(ns.ART_STYLES, artId)
				local curPos = ns.POSITIONS[customPosIdx].id
				if kind == "crown" and curPos ~= "TOP" and curPos ~= "BOTTOM" then
					customPosIdx = indexOfId(ns.POSITIONS, "TOP")
				elseif kind == "side" and (curPos == "TOP" or curPos == "BOTTOM" or curPos == "NONE") then
					customPosIdx = indexOfId(ns.POSITIONS, "BOTH")
				end
				customArtBtn:SetText(L("Görsel: ", "Art: ") .. catalogName(ns.ART_STYLES, artId))
				customPosBtn:SetText(L("Yer: ", "Slot: ") .. catalogName(ns.POSITIONS, ns.POSITIONS[customPosIdx].id))
			end,
		})
	end, true)
	at(customArtBtn, p, 336, -152)

	customPosBtn = button(p, L("Yer: ", "Slot: ") .. catalogName(ns.POSITIONS, ns.POSITIONS[customPosIdx].id), 158, 22, function()
		customPosIdx = (customPosIdx % #ns.POSITIONS) + 1
		local nextPos = ns.POSITIONS[customPosIdx].id
		local curArt = ns.ART_STYLES[customArtIdx].id
		local curKind = artKindOf(curArt)
		if (nextPos == "TOP" or nextPos == "BOTTOM") and curKind ~= "crown" then
			local mapped = displayArtId((ns.CROWN_FOR_ART and ns.CROWN_FOR_ART[curArt]) or "blizz_top_rime")
			customArtIdx = indexOfId(ns.ART_STYLES, mapped)
		elseif nextPos ~= "TOP" and nextPos ~= "BOTTOM" and nextPos ~= "NONE" and curKind == "crown" then
			local mapped = displayArtId((ns.SIDE_FOR_CROWN and ns.SIDE_FOR_CROWN[curArt]) or "blizz_arcane")
			customArtIdx = indexOfId(ns.ART_STYLES, mapped)
		end
		customArtBtn:SetText(L("Görsel: ", "Art: ") .. catalogName(ns.ART_STYLES, ns.ART_STYLES[customArtIdx].id))
		customPosBtn:SetText(L("Yer: ", "Slot: ") .. catalogName(ns.POSITIONS, nextPos))
	end, true)
	customPosBtn:SetPoint("LEFT", customArtBtn, "RIGHT", 6, 0)

	local saveBtn = button(p, L("Özel Kuralı Kaydet", "Save Custom Rule"), 318, 24, doSaveCustom)
	at(saveBtn, p, 336, -182)

	label(p, L("Ekli Özel Kurallar", "Saved Custom Rules"), 0, -216, F_HEAD)
	customPrevBtn = button(p, "<", 24, 18, function()
		if customPage > 1 then customPage = customPage - 1; refreshCustomPage() end
	end, true)
	at(customPrevBtn, p, 176, -214)
	customPrevBtn:Hide()
	customPageText = text(p, F_SMALL)
	customPageText:SetPoint("LEFT", customPrevBtn, "RIGHT", 6, 0)
	customPageText:Hide()
	customNextBtn = button(p, ">", 24, 18, function()
		customPage = customPage + 1
		refreshCustomPage()
	end, true)
	customNextBtn:SetPoint("LEFT", customPrevBtn, "RIGHT", 68, 0)
	customNextBtn:Hide()

	for i = 1, CUSTOM_ROWS do
		local r = rowFrame(p, 0, -236 - (i - 1) * 34, PAGE_W, 30)
		local icon = r:CreateTexture(nil, "ARTWORK")
		icon:SetSize(20, 20)
		icon:SetPoint("LEFT", r, "LEFT", 6, 0)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		r.icon = icon

		local fs = text(r, F_WHITE)
		fs:SetPoint("LEFT", icon, "RIGHT", 8, 0)
		fs:SetSize(PAGE_W - 400, 16)
		if fs.SetWordWrap then fs:SetWordWrap(false) end
		if fs.SetMaxLines then fs:SetMaxLines(1) end
		r.text = fs

		local tBtn = button(r, L("Test", "Test"), 54, 20, function()
			if r.ruleId and Core.previewRule(r.ruleId) ~= false then
				UI.hideForPreview(L("Bitir / Panele Dön", "Stop / Back to Panel"))
			end
		end, true)
		tBtn:SetPoint("RIGHT", r, "RIGHT", -66, 0)

		r.posBtn = button(r, "", 84, 20, function()
			if r.ruleId then nextSlot(r.ruleId) end
		end, true)
		r.posBtn:SetPoint("RIGHT", tBtn, "LEFT", -6, 0)

		r.artBtn = button(r, "", 142, 20, function()
			if r.ruleId then UI.openRuleArtPicker(r.ruleId) end
		end, true)
		r.artBtn:SetPoint("RIGHT", r.posBtn, "LEFT", -6, 0)

		local delBtn = button(r, L("Sil", "Del"), 54, 20, function()
			if r.ruleId then Core.removeCustomRule(r.ruleId) end
		end, true)
		delBtn:SetPoint("RIGHT", r, "RIGHT", -6, 0)
		customRows[i] = r
	end

	p:HookScript("OnHide", function()
		if customNameEdit and customNameEdit.ClearFocus then customNameEdit:ClearFocus() end
		if customAuraEdit and customAuraEdit.ClearFocus then customAuraEdit:ClearFocus() end
		if customGlowEdit and customGlowEdit.ClearFocus then customGlowEdit:ClearFocus() end
	end)
end

-- ---------------------------------------------------------------------------------------------
-- Page 4: Display, Overlays, Action Bar Glow & Proc Strip

local function refreshDisplayPage()
	if not db then return end
	for _, b in ipairs(glowStyleBtns) do setLockedHighlight(b, db.glowStyle == b.valId) end
	local icons = Core.procIcons()
	for _, b in ipairs(procIconBtns) do setLockedHighlight(b, (C_CooldownViewer and db.procIcons or icons) == b.valId) end
	for _, b in ipairs(stripSizeBtns) do
		setLockedHighlight(b, db.stripSize == b.valId)
		b:SetShown(icons == "own")
	end
	local hint = ""
	if icons == "game" then
		hint = L("Yerleri ve boyutları: Esc > Edit Mode, Cooldown Manager'ın takip edilen buff'ları.",
			"Their place and size: Esc > Edit Mode, the tracked buffs of the Cooldown Manager.")
	elseif icons == "own" then
		hint = (C_CooldownViewer and db.procIcons == "game")
			and L("Oyunun Cooldown Manager'ı kapalı: şimdilik bizim çubuk.", "The game's Cooldown Manager is off: our strip for now.")
			or L("Çubuk boyutu", "Strip size")
	end
	procIconHint:SetText(hint)
	sidePicturesBtn:SetText(db.sidePictures == "LEFT" and L("Yalnız solda", "Left only") or db.sidePictures == "RIGHT" and L("Yalnız sağda", "Right only")
		or L("İki yanda", "Both sides"))
end

local function buildDisplayPage(p)
	label(p, L("Merkez Ekran Overlay", "Center-Screen Overlays"), 0, -2, F_HEAD)
	check(p, L("Ekran Yayları", "Show Overlays"), 0, -20, "overlayEnabled")
	check(p, L("Eriyen Süre Efekti", "Draining Timer Arc"), 142, -20, "overlayDrain")
	check(p, L("Süre Sayacı", "Countdown"), 312, -20, "showTimer")
	check(p, L("Yük", "Stacks"), 442, -20, "showStacks")
	check(p, L("Tuş", "Key"), 540, -20, "showKeybind")

	stepper(p, L("Ölçek", "Scale"), 4, -48, "overlayScale", 0.1, 0.5, 1.8, function(v)
		return format("%d%%", math.floor(v * 100 + 0.5))
	end, 140)
	stepper(p, L("Saydamlık", "Opacity"), 336, -48, "overlayAlpha", 0.05, 0.30, 1.0, function(v)
		return format("%d%%", math.floor(v * 100 + 0.5))
	end, 140)
	stepper(p, L("Yay Açıklığı", "Arc Spread"), 4, -76, "overlaySpread", 10, 90, 320, nil, 140)
	stepper(p, L("Acil Uyarı", "Urgency Flash"), 336, -76, "urgencySeconds", 0.5, 0.5, 6.0, function(v)
		return format("%.1fs", v)
	end, 140)
	stepper(p, L("Süre Yazı Boyutu", "Timer Size"), 4, -104, "timerSize", 2, 14, 40, function(v)
		return format("%dpx", math.floor(v + 0.5))
	end, 140)
	label(p, L("Yan Görseller", "Side Pictures"), 336, -108)
	sidePicturesBtn = button(p, "", 106, 22, function()
		db.sidePictures = db.sidePictures == "BOTH" and "LEFT" or db.sidePictures == "LEFT" and "RIGHT" or "BOTH"
		Core.changed()
	end)
	at(sidePicturesBtn, p, 476, -104)
	label(p, L("Taşımak için: Esc > Edit Mode. Her görselin ve çubuğun kutusu var.",
		"To move them: Esc > Edit Mode, each picture and bar has a box."), 4, -132, F_GOLD)
	check(p, L("Hepsini kilitle", "Lock together"), 472, -127, "editLocked")

	label(p, L("Aksiyon Barı Parlama Stili (Sıfır-Taint)", "Action Bar Glow Style (Zero-Taint)"), 0, -156, F_HEAD)
	check(p, L("Butonları Parlat (Tüm Barlar)", "Glow Action Buttons"), 0, -174, "glowEnabled")
	check(p, L("Çoklu Proc Noktaları (2-3 Proc)", "Multi-Proc Pips (2-3 Procs)"), 240, -174, "glowPips")
	local scanBarsBtn = button(p, L("Barları Tara", "Rescan Bars"), 102, 20, function()
		if Core and Core.rescanActionBars then Core.rescanActionBars() end
	end, true)
	at(scanBarsBtn, p, PAGE_W - 104, -174)
	for i, gs in ipairs(ns.GLOW_STYLES) do
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local b = button(p, ns.isTr() and gs.nameTr or gs.name, 212, 22, function()
			db.glowStyle = gs.id
			Core.changed()
		end)
		at(b, p, col * 220, -200 - row * 26)
		b.valId = gs.id
		glowStyleBtns[#glowStyleBtns + 1] = b
	end

	label(p, L("Proc İkonları", "Proc Icons"), 0, -260, F_HEAD)
	local choices = { { "own", L("Spell Forever çubuğu", "Spell Forever strip") }, { "off", L("Kapalı", "Off") } }
	if C_CooldownViewer then table.insert(choices, 1, { "game", L("Oyunun kendi ikonları", "The game's own icons") }) end
	for i, c in ipairs(choices) do
		local b = button(p, c[2], 212, 22, function()
			db.procIcons = c[1]
			Core.changed()
		end)
		at(b, p, (i - 1) * 220, -278)
		b.valId = c[1]
		procIconBtns[i] = b
	end

	procIconHint = label(p, "", 4, -311)
	for i, ss in ipairs(ns.STRIP_SIZES) do
		local b = button(p, ns.isTr() and ss.nameTr or ss.name, 96, 22, function()
			db.stripSize = ss.id
			Core.changed()
		end)
		at(b, p, 344 + (i - 1) * 102, -306)
		b.valId = ss.id
		stripSizeBtns[#stripSizeBtns + 1] = b
	end
end

-- ---------------------------------------------------------------------------------------------
-- Page 5: Bars - the shield bar and the bars of single buffs of the player's own class

-- What a row sets: { title, desc, icon, isOn, setOn, art, setArt (nil: the first one again), side, setSide }
local function barItems()
	local cls, list = Core.playerClass(), {}
	if ns.Shield.supported() then
		list[1] = {
			title = L(ns.SHIELD_BAR.nameTr, ns.SHIELD_BAR.name),
			desc = L("Üzerindeki kalkanlardan ne kadar kaldı.", "How much is left of the absorb shields on you."),
			icon = Core.getRuleIcon({ iconSpellId = ns.SHIELD_BAR.icons[cls] or ns.SHIELD_BAR.icons.ALL }),
			isOn = function() return ns.Shield.enabled(db, cls) end,
			setOn = function(v) db.shieldClasses[cls] = v end,
			art = function() return ns.Shield.art(db, cls) end,
			setArt = function(art) db.shieldArt[cls] = art end,
			side = function() return db.shieldSide end,
			setSide = function(v) ns.Shield.setSide(db, v) end,
		}
	end
	for _, bar in ipairs(ns.Bars.of(cls) or {}) do
		list[#list + 1] = {
			title = L(bar.nameTr, bar.name), desc = L(bar.descTr, bar.desc), icon = ns.Bars.icon(bar),
			isOn = function() return ns.Bars.enabled(db, bar) end,
			setOn = function(v) ns.Bars.set(db, bar, "on", v) end,
			art = function() return ns.Bars.art(db, bar) end,
			setArt = function(art) ns.Bars.set(db, bar, "art", art) end,
			side = function() return ns.Bars.side(db, bar) end,
			setSide = function(v) ns.Bars.set(db, bar, "side", v) end,
		}
	end
	return list
end

local barIconsBox, barTimeBox
local function refreshBarsPage()
	if barIconsBox then -- (where the game shows the icons itself, there are only the seconds to choose)
		barIconsBox:SetShown(Core.procIcons() ~= "game")
		barTimeBox:SetShown(Core.procIcons() == "game")
	end
	if not db then return end
	for _, r in ipairs(barRows) do
		local item = r.item
		local on = item.isOn() and true or false
		r.chk:SetChecked(on)
		r.icon:SetDesaturated(not on)
		r.artBtn:SetText(catalogName(ns.ART_STYLES, item.art()))
		r.sideBtn:SetText(item.side() == "RIGHT" and L("Sağda", "Right") or L("Solda", "Left"))
		setEnabled(r.artBtn, on)
		setEnabled(r.sideBtn, on)
	end
end

local function pickBarArt(item)
	local function use(artId)
		item.setArt(artId)
		Core.changed()
		Core.setTestMode(true)
	end
	local c = { title = item.title, icon = item.icon, currentArt = item.art(), group = artGroupOf(item.art(), false), canReset = true }
	c.onPick = function(artId, kind)
		-- The bars are upright: for a picture of the top, its partner for the sides
		if kind == "crown" then
			local st = ns.ART_BY_ID[artId]
			artId = ns.SIDE_FOR_CROWN[artId] or (st and st.pair) or artId
			c.currentArt, c.group = artId, artGroupOf(artId, false)
		end
		use(artId)
	end
	c.onReset = function()
		use(nil)
		c.currentArt, c.group = item.art(), artGroupOf(item.art(), false)
		refreshArtPicker()
	end
	openArtPickerWith(c)
end

local function buildBarsPage(p)
	label(p, L("Karakterinin yanındaki çubuklar", "The bars next to your character"), 0, -2, F_HEAD)
	check(p, L("Sayılar", "Numbers"), 0, -20, "shieldText")
	barIconsBox = check(p, L("Süreli buff ikonları", "Buff icons with time"), 130, -20, "barIcons")
	barTimeBox = check(p, L("Altında süre", "Time under them"), 130, -20, "barTime")
	at(button(p, L("Karakterin iki yanına diz", "Line up on both sides"), 190, 22, function()
		if InCombatLockdown() then return end
		ns.Bars.lineUp(db, db.shieldSide)
		Core.changed()
	end), p, PAGE_W - 324, -20)
	at(button(p, L("Canlı Önizle", "Live Preview"), 126, 22, function()
		if Core.setTestMode(true) then UI.hideForPreview(L("Bitir / Panele Dön", "Stop / Back to Panel")) end
	end), p, PAGE_W - 126, -20)

	local items = barItems()
	if #items == 0 then
		label(p, L("Bu sınıf için bir çubuk yok.", "There is no bar for this class."), 4, -60)
		return
	end
	label(p, L("Çubuk", "Bar"), 6, -50, F_SMALL)
	label(p, L("Görsel", "Art"), 408, -50, F_SMALL)
	label(p, L("Taraf", "Side"), 558, -50, F_SMALL)
	for i, item in ipairs(items) do
		local r = rowFrame(p, 0, -66 - (i - 1) * 42, PAGE_W, 38)
		r.item = item
		local chk = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
		chk:SetSize(22, 22)
		chk:SetPoint("LEFT", r, "LEFT", 4, 0)
		if chk.text then chk.text:SetText("") end
		if chk.Text then chk.Text:SetText("") end
		chk:SetScript("OnClick", function(self)
			item.setOn(self:GetChecked() and true or false)
			Core.changed()
		end)
		r.chk = chk

		local icon = r:CreateTexture(nil, "ARTWORK")
		icon:SetSize(26, 26)
		icon:SetPoint("LEFT", chk, "RIGHT", 6, 0)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		icon:SetTexture(item.icon)
		r.icon = icon

		local title = text(r, F_WHITE)
		title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 6, 1)
		title:SetSize(330, 14)
		title:SetText(item.title)
		local desc = text(r, F_SMALL)
		desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
		desc:SetSize(330, 13)
		if desc.SetWordWrap then desc:SetWordWrap(false) end
		desc:SetText(item.desc)

		r.artBtn = button(r, "", 142, 22, function() pickBarArt(item) end, true)
		r.artBtn:SetPoint("LEFT", r, "LEFT", 404, 0)
		r.sideBtn = button(r, "", 92, 22, function()
			item.setSide(item.side() == "RIGHT" and "LEFT" or "RIGHT")
			Core.changed()
		end, true)
		r.sideBtn:SetPoint("LEFT", r.artBtn, "RIGHT", 6, 0)
		barRows[i] = r
	end
	label(p, L("Taşımak için: Esc > Edit Mode, sonra çubuğun kutusuna tıkla.", "To move them: Esc > Edit Mode, then click a bar's box."),
		4, -72 - #items * 42, F_GOLD)
	label(p, L("Bir çubuğu sürükleyince yanındakiler de gelir; Shift basılıyken yalnız o taşınır.",
		"Drag a bar and the others of its side come along; with Shift held it is moved alone."), 4, -90 - #items * 42, F_SMALL)
end

-- ---------------------------------------------------------------------------------------------
-- Page 6: Session Proc Analytics

local function refreshStatsPage()
	local summary = P.summarizeStats(Core.sessionStats())
	for i = 1, STAT_ROWS do
		local r = statRows[i]
		local s = summary[i]
		if s then
			r.name:SetText(s.name)
			r.fired:SetText(tostring(s.fired))
			r.used:SetText(tostring(s.used))
			r.exp:SetText(tostring(s.expired))
			r.rate:SetText(format("%d%%", s.useRatePct))
			r.react:SetText(s.avgReaction > 0 and format("%.2fs", s.avgReaction) or "-")
			r:Show()
		else
			r:Hide()
		end
	end
end

local function buildStatsPage(p)
	label(p, L("Oturum Proc & Tepki İstatistikleri", "Session Proc & Reaction Analytics"), 0, -2, F_HEAD)
	label(p, L("Büyü / Proc", "Spell / Proc"), 8, -26, F_GOLD)
	label(p, L("Tetik", "Fired"), 290, -26, F_GOLD)
	label(p, L("Kullan.", "Used"), 358, -26, F_GOLD)
	label(p, L("Bitti", "Expired"), 428, -26, F_GOLD)
	label(p, L("Verim", "Use %"), 500, -26, F_GOLD)
	label(p, L("Ort. Tepki", "Avg React"), 572, -26, F_GOLD)

	for i = 1, STAT_ROWS do
		local r = rowFrame(p, 0, -44 - (i - 1) * 29, PAGE_W, 25)
		r.name  = label(r, "", 8, -5, F_WHITE)
		r.name:SetSize(274, 15)
		if r.name.SetWordWrap then r.name:SetWordWrap(false) end
		if r.name.SetMaxLines then r.name:SetMaxLines(1) end
		r.fired = label(r, "", 288, -5, F_WHITE)
		r.used  = label(r, "", 356, -5, F_GREEN)
		r.exp   = label(r, "", 426, -5, F_GRAY)
		r.rate  = label(r, "", 498, -5, F_GOLD)
		r.react = label(r, "", 570, -5, F_WHITE)
		r:Hide()
		statRows[i] = r
	end

	local clr = button(p, L("İstatistikleri Sıfırla", "Reset Session Stats"), 160, 22, function()
		Core.resetStats()
	end)
	clr:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 0, 2)
end

-- ---------------------------------------------------------------------------------------------
-- Page 7: General Settings & Language (matches PortalForever Settings layout)

local function buildSettingsPage(p)
	label(p, L("Genel Ayarlar", "General Settings"), 0, -2, F_HEAD)
	check(p, L("Spell Forever Aktif", "Enable Spell Forever"), 0, -24, "enabled")
	check(p, L("Sadece Savaşta Göster (Combat Only)", "Show Only in Combat"), 0, -50, "combatOnly")
	check(p, L("Grup / Raid Burst Auralarını da Göster (Bloodlust, Heroism vb.)", "Also Track Party/Raid Burst Buffs (Bloodlust, Heroism, custom)"), 0, -76, "showBurst")
	check(p, L("Ekstra Proc Sesleri (kapalı = oyunun orijinal sesleri)", "Extra Proc Sound Alerts (off = original game sounds)"), 0, -102, "soundEnabled")
	stepper(p, L("Ses Bekleme Süresi", "Sound Throttle"), 4, -132, "soundThrottle", 0.2, 0.2, 5.0, function(v)
		return format("%.1fs", v)
	end, 168)
	check(p, L("Minimap Butonunu Göster", "Show Minimap Button"), 0, -162, "minimapShown", function(v)
		if minimapBtn then if v then minimapBtn:Show() else minimapBtn:Hide() end end
	end)
	check(p, L("Gerçek Türkçe Harfler (ş ğ ı — özel yazı tipleri için)", "Native Turkish Letters (for custom fonts)"), 0, -188, "realLetters", function(v)
		ns.realLetters = v
		ns.setBindingNames()
	end)

	label(p, L("Dil / Language", "Language / Dil"), 0, -224, F_HEAD)
	langTrBtn = button(p, "Türkçe", 104, 22, function()
		db.lang, ns.lang = "tr", "tr"
		ns.setBindingNames()
		Core.showReloadPopup()
	end)
	at(langTrBtn, p, 0, -246)
	langEnBtn = button(p, "English", 104, 22, function()
		db.lang, ns.lang = "en", "en"
		ns.setBindingNames()
		Core.showReloadPopup()
	end)
	langEnBtn:SetPoint("LEFT", langTrBtn, "RIGHT", 8, 0)

	label(p, L("Komutlar & Tuş Atama", "Commands & Key Bindings"), 0, -284, F_HEAD)
	local note = label(p, L("Komutlar: /sf (pencere), /sf test (önizleme), /sf ss (temiz ekran görüntüsü), /sf scan (barları tara), /sf mouse (mouse HUD), /sf harf, /sf log\nTuş Atama: Esc > Key Bindings > Spell Forever. Sıfır-taint tasarım: savaşta kilitlenmez.",
		"Commands: /sf (window), /sf test (preview), /sf ss (clean screenshot), /sf scan (rescan bars), /sf mouse (mouse HUD), /sf harf, /sf log\nKey Bindings: Esc > Key Bindings > Spell Forever. Zero-taint design: combat-lockdown safe."), 0, -304, F_SMALL)
	note:SetWidth(PAGE_W)
	note:SetJustifyH("LEFT")
end

-- ---------------------------------------------------------------------------------------------
-- Main Window Builder (PortalForever PortraitFrame Architecture)

local function buildMainWindow()
	main = CreateFrame("Frame", "SpellForeverMain", UIParent)
	main:SetSize(WIDTH, HEIGHT)
	main:SetToplevel(true)
	main:EnableMouse(true)
	main:SetMovable(true)
	main:SetClampedToScreen(true)
	main:SetFrameStrata("MEDIUM")
	main:Hide()

	local pos = (db and db.mainPos) or ns.DEFAULTS.mainPos
	main:SetPoint(pos.point or "CENTER", UIParent, pos.relPoint or "CENTER", pos.x or 0, pos.y or 40)

	local content = makeChrome(main)

	-- Drag by the Blizzard title bar
	local drag = CreateFrame("Frame", nil, main)
	drag:SetPoint("TOPLEFT", main, "TOPLEFT", 60, 0)
	drag:SetPoint("TOPRIGHT", main, "TOPRIGHT", -30, 0)
	drag:SetHeight(28)
	drag:SetFrameLevel(content:GetFrameLevel() + 5)
	drag:EnableMouse(true)
	drag:RegisterForDrag("LeftButton")
	drag:SetScript("OnDragStart", function() main:StartMoving() end)
	drag:SetScript("OnDragStop", function()
		main:StopMovingOrSizing()
		if main.SetUserPlaced then main:SetUserPlaced(false) end
		if db then
			local pt, _, rel, x, y = main:GetPoint(1)
			db.mainPos = { point = pt or "CENTER", relPoint = rel or "CENTER", x = math.floor((x or 0) + 0.5), y = math.floor((y or 0) + 0.5) }
		end
	end)

	local top = CreateFrame("Frame", nil, main)
	top:SetAllPoints(main)
	top:SetFrameLevel(content:GetFrameLevel() + 6)

	local ok, close = pcall(CreateFrame, "Button", "SpellForeverMainClose", top, "UIPanelCloseButton")
	if not (ok and close) then close = button(top, "X", 24, 22) end
	close:SetSize(19, 19)
	close:ClearAllPoints()
	close:SetPoint("TOPRIGHT", main, "TOPRIGHT", -4, -1)
	close:SetScript("OnClick", function() main:Hide() end)
	close:Show()
	main.top, main.close, main.content = top, close, content

	local inset = makeInset(content)
	local titles = tabTitles()
	local pages = {}
	for i = 1, #titles do pages[i] = newPage(inset) end
	buildSpellsPage(pages[1])
	buildMousePage(pages[2])
	buildCustomPage(pages[3])
	buildDisplayPage(pages[4])
	buildBarsPage(pages[5])
	buildStatsPage(pages[6])
	buildSettingsPage(pages[7])
	main.pages = pages

	local defs = {}
	for i, page in ipairs(pages) do defs[i] = { title = titles[i], page = page } end
	local okTabs = TabSystemMixin and TabSystemOwnerMixin and Mixin and pcall(tabsFromTemplate, inset, defs)
	if not okTabs then tabsFallback(inset, defs, top) end

	raiseTitleButtons()
	main:SetScript("OnShow", function()
		raiseTitleButtons()
		UI.loadControls()
		UI.refresh()
	end)
	main:SetScript("OnHide", function(self)
		if self.StopMovingOrSizing then self:StopMovingOrSizing() end
		if customNameEdit and customNameEdit.ClearFocus then customNameEdit:ClearFocus() end
		if customAuraEdit and customAuraEdit.ClearFocus then customAuraEdit:ClearFocus() end
		if customGlowEdit and customGlowEdit.ClearFocus then customGlowEdit:ClearFocus() end
		if not restoreMainAfterPicker and artPicker then
			closingArtPickerInternal = true
			artPicker:Hide()
			closingArtPickerInternal = false
		end
		if cursorStylePicker then cursorStylePicker:Hide() end
		if cursorTrailPicker then cursorTrailPicker:Hide() end
		if Core and Core.evaluate then Core.evaluate() end
	end)
	if UISpecialFrames then tinsert(UISpecialFrames, "SpellForeverMain") end
end

-- ---------------------------------------------------------------------------------------------
-- Draggable Minimap Button & Esc > Options > AddOns Panel (matches PortalForever)

-- Which quarters of the minimap are round, for addons that change its shape: bottom right, bottom left, top right, top left
local MINIMAP_ROUND = {
	ROUND = { true, true, true, true }, SQUARE = {},
	["CORNER-TOPLEFT"] = { [4] = true }, ["CORNER-TOPRIGHT"] = { [3] = true },
	["CORNER-BOTTOMLEFT"] = { [2] = true }, ["CORNER-BOTTOMRIGHT"] = { [1] = true },
	["SIDE-LEFT"] = { [2] = true, [4] = true }, ["SIDE-RIGHT"] = { [1] = true, [3] = true },
	["SIDE-TOP"] = { [3] = true, [4] = true }, ["SIDE-BOTTOM"] = { [1] = true, [2] = true },
	["TRICORNER-TOPLEFT"] = { [2] = true, [3] = true, [4] = true }, ["TRICORNER-TOPRIGHT"] = { [1] = true, [3] = true, [4] = true },
	["TRICORNER-BOTTOMLEFT"] = { [1] = true, [2] = true, [4] = true }, ["TRICORNER-BOTTOMRIGHT"] = { [1] = true, [2] = true, [3] = true },
}

local function positionMinimapButton()
	if not (minimapBtn and Minimap) then return end
	local angle = math.rad((db and db.minimapAngle) or 142)
	local mw = (Minimap.GetWidth and Minimap:GetWidth()) or 144
	local r = math.max(76, mw * 0.5 + 8)
	local x, y = math.cos(angle), math.sin(angle)
	local round = MINIMAP_ROUND[GetMinimapShape and GetMinimapShape() or "ROUND"] or MINIMAP_ROUND.ROUND
	if round[1 + (x < 0 and 1 or 0) + (y > 0 and 2 or 0)] then
		x, y = x * r, y * r
	else -- along the edges of a square corner
		local diagonal = r * math.sqrt(2) - 10
		x, y = math.max(-r, math.min(x * diagonal, r)), math.max(-r, math.min(y * diagonal, r))
	end
	minimapBtn:ClearAllPoints()
	minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

local function buildMinimapButton()
	if not Minimap then return end
	minimapBtn = CreateFrame("Button", "SpellForeverMinimapButton", Minimap)
	minimapBtn:SetSize(30, 30)
	minimapBtn:SetFrameStrata("MEDIUM")
	minimapBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	minimapBtn:RegisterForDrag("LeftButton")

	local icon = minimapBtn:CreateTexture(nil, "ARTWORK")
	icon:SetSize(24, 24)
	icon:SetPoint("CENTER", minimapBtn, "CENTER", 0, 0)
	icon:SetTexture(ns.LOGO)

	local border = minimapBtn:CreateTexture(nil, "OVERLAY")
	border:SetSize(52, 52)
	border:SetPoint("TOPLEFT", minimapBtn, "TOPLEFT", -1, 1)
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	minimapBtn:SetScript("OnClick", function(_, btn)
		if btn == "RightButton" then
			Core.togglePreview()
		elseif IsShiftKeyDown() then
			if GameTooltip then GameTooltip:Hide() end
			UI.showMinimapButton(false)
		else
			UI.toggle()
		end
	end)
	minimapBtn:SetScript("OnDragStart", function(self)
		if GameTooltip then GameTooltip:Hide() end
		self:SetScript("OnUpdate", function()
			if not (GetCursorPosition and Minimap.GetCenter) then return end
			local mx, my = Minimap:GetCenter()
			local cx, cy = GetCursorPosition()
			local sc = (Minimap.GetEffectiveScale and Minimap:GetEffectiveScale()) or 1
			if mx and my and cx and cy and sc > 0 then
				local atan2 = math.atan2 or math.atan
				db.minimapAngle = math.deg(atan2(cy / sc - my, cx / sc - mx))
				positionMinimapButton()
			end
		end)
	end)
	minimapBtn:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	minimapBtn:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
	minimapBtn:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Spell Forever v" .. ns.VERSION, 1, 0.82, 0)
		GameTooltip:AddLine(T(L("Sol tık: Pencereyi aç / kapat", "Left-click: Open / close window")), 1, 1, 1)
		GameTooltip:AddLine(T(L("Sağ tık: Canlı önizleme aç / kapat", "Right-click: Toggle live preview")), 0.75, 0.90, 1)
		GameTooltip:AddLine(T(L("Shift + sol tık: Bu butonu gizle", "Shift + left-click: Hide this button")), 1, 1, 1)
		GameTooltip:AddLine(T(L("Sürükle: Yerini değiştir", "Drag: Move it")), 0.8, 0.8, 0.8)
		GameTooltip:Show()
	end)
	minimapBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

	if Minimap.HookScript then Minimap:HookScript("OnSizeChanged", positionMinimapButton) end
	positionMinimapButton()
	if db and db.minimapShown == false then minimapBtn:Hide() else minimapBtn:Show() end
end

local function buildOptionsPanel()
	if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) and not InterfaceOptions_AddCategory then
		return
	end
	local panel = CreateFrame("Frame")
	panel.name = "Spell Forever"

	local logo = panel:CreateTexture(nil, "ARTWORK")
	logo:SetSize(96, 96)
	logo:SetPoint("TOPLEFT", 16, -16)
	logo:SetTexture(ns.LOGO)

	local title = text(panel, F_EARN)
	title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 16, -8)
	title:SetText("Spell Forever  v" .. ns.VERSION)

	local about = text(panel, F_WHITE)
	about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
	about:SetWidth(460)
	about:SetJustifyH("LEFT")
	about:SetText(L("Mage ve tüm sınıflar için gelişmiş Spell Activation Overlay, Kuyruklu Yıldız Mouse HUD ve sıfır-taint aksiyon barı parlatma. ",
		"Advanced Spell Activation Overlay, Comet Sparkle Mouse HUD and zero-taint action bar glows for Mage and all classes. ")
		.. L("Bütün ayarlar addonun kendi penceresinde.", "All settings are in the addon's own window."))

	local function open(tabIdx)
		if not (InCombatLockdown and InCombatLockdown()) then
			if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then pcall(HideUIPanel, SettingsPanel) end
			if InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() and HideUIPanel then pcall(HideUIPanel, InterfaceOptionsFrame) end
		end
		UI.openTab(tabIdx)
	end
	local tabs = {
		{ L("Büyüler", "Spells"), 1 },
		{ L("Mouse HUD", "Mouse HUD"), 2 },
		{ L("Özel / Yakala", "Custom"), 3 },
		{ L("Görünüm", "Display"), 4 },
		{ L("Çubuklar", "Bars"), 5 },
		{ L("İstatistik", "Stats"), 6 },
		{ L("Ayarlar", "Settings"), 7 },
	}
	for i, t in ipairs(tabs) do
		local b = button(panel, t[1], 120, 24, function() open(t[2]) end)
		b:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", (i - 1) % 4 * 130, -24 - math.floor((i - 1) / 4) * 32)
	end

	local help = text(panel, F_SMALL)
	help:SetPoint("TOPLEFT", logo, "BOTTOMLEFT", 0, -100)
	help:SetWidth(560)
	help:SetJustifyH("LEFT")
	help:SetText(L("Komutlar: /sf (pencere), /sf test (önizleme), /sf ss (temiz ekran görüntüsü), /sf scan (barları tara), /sf mouse (mouse HUD), /sf help.\n",
		"Commands: /sf (window), /sf test (preview), /sf ss (clean screenshot), /sf scan (rescan bars), /sf mouse (mouse HUD), /sf help.\n")
		.. L("Tuş atama: Esc > Key Bindings > Spell Forever.", "Key binding: Esc > Key Bindings > Spell Forever."))

	if Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory then
		local ok, cat = pcall(Settings.RegisterCanvasLayoutCategory, panel, "Spell Forever")
		if ok and cat then pcall(Settings.RegisterAddOnCategory, cat) end
	elseif InterfaceOptions_AddCategory then
		pcall(InterfaceOptions_AddCategory, panel)
	end
end

-- ---------------------------------------------------------------------------------------------
-- Public UI API

function UI.init()
	Core = ns.Core
	db = Core.db()
	selectedClass = Core.playerClass() or "MAGE"
	buildMainWindow()
	buildMinimapButton()
	buildOptionsPanel()
end

-- Shift + left click on the minimap button, and /sf minimap
function UI.showMinimapButton(on)
	db.minimapShown = on and true or false
	if minimapBtn then minimapBtn:SetShown(db.minimapShown) end
	UI.refresh() -- the box in the settings follows
	ns.Print(on and L("Minimap butonu görünüyor.", "The minimap button is shown.")
		or L("Minimap butonu gizlendi. Geri getirmek için: /sf minimap ya da Ayarlar sekmesi.",
			"The minimap button is hidden. To bring it back: /sf minimap or the Settings tab."))
end

function UI.loadControls()
	for _, c in ipairs(checks) do c.load() end
	for _, s in ipairs(steppers) do s.load() end
end

function UI.restoreMainPosition()
	if not main then return end
	local pos = (db and db.mainPos) or ns.DEFAULTS.mainPos
	main:ClearAllPoints()
	main:SetPoint(pos.point or "CENTER", UIParent, pos.relPoint or "CENTER", pos.x or 0, pos.y or 40)
end

function UI.refresh()
	if not (main and main:IsShown() and db) then return end
	UI.loadControls()
	local p = main.pages
	if p[1]:IsShown() then refreshSpellsPage()
	elseif p[2]:IsShown() then refreshMousePage()
	elseif p[3]:IsShown() then refreshCustomPage()
	elseif p[4]:IsShown() then refreshDisplayPage()
	elseif p[5]:IsShown() then refreshBarsPage()
	elseif p[6]:IsShown() then refreshStatsPage()
	elseif p[7]:IsShown() then
		setLockedHighlight(langTrBtn, db.lang == "tr")
		setLockedHighlight(langEnBtn, db.lang ~= "tr")
	end
end

function UI.toggle()
	if not main then return end
	if main:IsShown() then
		main:Hide()
	else
		restoreMainAfterPreview = false
		restoreMainAfterPicker = false
		if artPicker and artPicker:IsShown() then
			closingArtPickerInternal = true
			artPicker:Hide()
			closingArtPickerInternal = false
		end
		if cursorStylePicker and cursorStylePicker:IsShown() then cursorStylePicker:Hide() end
		if cursorTrailPicker and cursorTrailPicker:IsShown() then cursorTrailPicker:Hide() end
		if Core and Core.isPreviewActive and Core.isPreviewActive() then
			Core.stopPreview()
		elseif previewBar and previewBar:IsShown() then
			closingPreviewBarInternal = true
			previewBar:Hide()
			closingPreviewBarInternal = false
		end
		main:Show()
	end
end

function UI.openRuleArtPicker(ruleId)
	local raw = findRawRule(ruleId)
	if not (raw and db) then return end
	local eff = P.effectiveRule(raw, db.rules and db.rules[ruleId])
	local isHoriz = (eff.position == "TOP" or eff.position == "BOTTOM")
	openArtPickerWith({
		title = ns.isTr() and eff.nameTr or eff.name,
		icon = Core.getRuleIcon(eff),
		currentArt = eff.art,
		group = artGroupOf(eff.art, isHoriz),
		canReset = not raw.custom,
		onPick = function(artId, kind)
			local cur = P.effectiveRule(raw, db.rules and db.rules[ruleId])
			local patch = { art = artId }
			if kind == "crown" and cur.position ~= "TOP" and cur.position ~= "BOTTOM" then
				patch.position = "TOP"
			elseif kind == "side" and (cur.position == "TOP" or cur.position == "BOTTOM" or cur.position == "NONE") then
				patch.position = "BOTH"
			end
			Core.setRuleOverrides(ruleId, patch, true)
			Core.changed()
			Core.previewRule(ruleId)
		end,
		onReset = function()
			Core.clearRuleOverride(ruleId, "art", true)
			Core.clearRuleOverride(ruleId, "position", true)
			Core.changed()
			if pickerCtx then
				pickerCtx.currentArt = raw.art
				pickerCtx.group = artGroupOf(raw.art, raw.position == "TOP" or raw.position == "BOTTOM")
				refreshArtPicker()
			end
			Core.previewRule(ruleId)
		end,
	})
end

function UI.isMouseTabOpen()
	if cursorStylePicker and cursorStylePicker:IsShown() then return true end
	if cursorTrailPicker and cursorTrailPicker:IsShown() then return true end
	return main and main:IsShown() and main.pages and main.pages[2] and main.pages[2]:IsShown() or false
end

function UI.openTab(idx)
	if not main then return end
	restoreMainAfterPreview = false
	restoreMainAfterPicker = false
	if artPicker and artPicker:IsShown() then
		closingArtPickerInternal = true
		artPicker:Hide()
		closingArtPickerInternal = false
	end
	if cursorStylePicker and cursorStylePicker:IsShown() then cursorStylePicker:Hide() end
	if cursorTrailPicker and cursorTrailPicker:IsShown() then cursorTrailPicker:Hide() end
	if Core and Core.isPreviewActive and Core.isPreviewActive() then
		Core.stopPreview()
	end
	main:Show()
	selectTab(idx or 1)
end
