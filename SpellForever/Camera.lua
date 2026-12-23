local ADDON, ns = ...

-- The nearer the camera, the bigger the character: what stands around it on the screen (proc pictures, bars, the shield
-- bar) then grows with it and moves outward, from the middle of the group. From a distance everything is as Edit Mode
-- shows it, and while Edit Mode is open always.
local Camera = {}
ns.Camera = Camera

local MOST = 2.2        -- no bigger than this, so that nothing leaves the screen
local FIRST_PERSON = 1  -- nearer than this there is no character to make room for
local INDOORS = 1.3     -- at least this under a roof: walls push the camera nearer there, and the game does not tell
local PREVIEW = 4       -- seconds that Edit Mode shows what a setting does, after its last change
local EASE = 10         -- (a tenth of a second for most of the way)

local settings = {}
local parts = {}        -- the frames that hold it all
local view              -- stands in for UIParent as what a part with a place of its own is anchored to
local middle            -- stands in for the group's box as what the others are anchored to
local now, editing = 1, false
local lift = 0          -- how much higher it all is now: on a mount the character sits above the mount's body

local preview, previewUntil = nil, 0 -- "camera", "indoors" or "mount": what Edit Mode shows until then

local function atHome() return editing and GetTime() >= previewUntil end

-- `zoom`: how far the camera is (yards)
function Camera.growth(zoom, from, indoors)
	if type(zoom) ~= "number" or zoom < FIRST_PERSON then return 1 end
	return math.max(indoors and INDOORS or 1, math.min(MOST, from / zoom))
end

local function wanted()
	if atHome() or settings.cameraFollow == false or not GetCameraZoom then return 1 end
	local ok, zoom = pcall(GetCameraZoom)
	if not ok or ns.isSecret(zoom) then return 1 end
	local indoors = settings.cameraIndoors ~= false and (editing and preview == "indoors" or IsIndoors and IsIndoors())
	return Camera.growth(zoom, tonumber(settings.cameraFrom) or ns.DEFAULTS.cameraFrom, indoors)
end

local function wantedLift(scale)
	if atHome() or not (editing and preview == "mount" or IsMounted and IsMounted()) then return 0 end
	return (tonumber(settings.mountLift) or ns.DEFAULTS.mountLift) * scale
end

-- A part's scale also counts for how far it is from `view`: that is moved so that the middle of the group stays
local function apply(scale, up)
	if InCombatLockdown() then
		for _, f in ipairs(parts) do
			if f:IsProtected() then return end -- (a client that sees it another way: all of them after the fight)
		end
	end
	now, lift = scale, up
	view:ClearAllPoints()
	view:SetPoint("CENTER", UIParent, "CENTER", (settings.overlayOffsetX or 0) * (1 - scale), (settings.overlayOffsetY or 0) * (1 - scale) + up)
	if middle then
		middle:ClearAllPoints()
		middle:SetPoint("CENTER", ns.Overlay.group, "CENTER", 0, up)
	end
	for _, f in ipairs(parts) do f:SetScale(scale) end
end

local function tick(_, elapsed)
	local want = wanted()
	local up = wantedLift(want)
	if want == now and up == lift then return end
	local share = math.min(1, (elapsed or 0) * EASE)
	apply(math.abs(want - now) < 0.004 and want or now + (want - now) * share, math.abs(up - lift) < 0.5 and up or lift + (up - lift) * share)
end

function Camera.view()
	if not view then
		view = CreateFrame("Frame", "SpellForeverView", UIParent)
		view:SetSize(2, 2)
		view:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		view:EnableMouse(false)
		view:SetScript("OnUpdate", tick)
	end
	return view
end

-- The middle of the group, on the screen (Overlay.lua has made its box)
function Camera.middle()
	if not middle then
		middle = CreateFrame("Frame", "SpellForeverMiddle", UIParent)
		middle:SetSize(2, 2)
		middle:SetPoint("CENTER", ns.Overlay.group, "CENTER", 0, lift)
		middle:EnableMouse(false)
	end
	return middle
end

function Camera.add(f)
	Camera.view()
	parts[#parts + 1] = f
	if now ~= 1 and not (InCombatLockdown() and f:IsProtected()) then f:SetScale(now) end
end

function Camera.applySettings(s)
	settings = s
	Camera.view()
	local home = atHome()
	apply(home and 1 or now, home and 0 or lift)
end

function Camera.setEditMode(on)
	editing, previewUntil = on and true or false, 0
	Camera.view()
	if editing then apply(1, 0) end -- (at once: the boxes are where the pictures are)
end

-- A setting was changed in Edit Mode: for a few seconds all of it stands as it would with that, as if indoors or on a
-- mount where the setting is about those; then it goes back to its boxes.
function Camera.preview(what)
	if editing then preview, previewUntil = what, GetTime() + PREVIEW end
end

-- A box is dragged: back at once, for its pictures go with it
function Camera.stopPreview()
	if not editing or now == 1 and lift == 0 and atHome() then return end
	previewUntil = 0
	apply(1, 0)
end

-- For /sf debug
function Camera.state()
	local ok, zoom = pcall(GetCameraZoom or tostring)
	return ("zoom %s%s x%.2f"):format(ok and type(zoom) == "number" and not ns.isSecret(zoom) and ("%.1f"):format(zoom) or "?", IsIndoors and IsIndoors() and " indoors" or "", now)
end
