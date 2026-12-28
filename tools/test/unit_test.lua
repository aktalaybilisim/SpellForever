-- Unit tests for Spell Forever pure modules (Data.lua + Parser.lua).
local dir = "%DIR%"
local ns = {}

-- WoW Lua 5.1 standard helpers (fengari runs Lua 5.3)
tinsert, tremove = table.insert, table.remove
unpack = unpack or table.unpack
format = string.format
strmatch, strfind, strsub, strlower, strupper = string.match, string.find, string.sub, string.lower, string.upper
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (tostring(s):gsub("^%s+", ""):gsub("%s+$", "")) end
function strsplit(sep, s, max)
	local out, n, i = {}, 0, 1
	while true do
		if max and n >= max - 1 then out[#out + 1] = s:sub(i); break end
		local a, b = s:find(sep, i, true)
		if not a then out[#out + 1] = s:sub(i); break end
		out[#out + 1] = s:sub(i, a - 1)
		n, i = n + 1, b + 1
	end
	return unpack(out)
end
function strjoin(sep, ...) return table.concat({ ... }, sep) end

assert(loadfile(dir .. "/Data.lua"))("SpellForever", ns)
assert(loadfile(dir .. "/Parser.lua"))("SpellForever", ns)

local P = ns.Parser
local bad = 0
local function case(got, want, what)
	local ok = got == want
	if not ok then bad = bad + 1 end
	print(string.format("%s %-48s -> %s%s", ok and "ok  " or "FAIL", what, tostring(got),
		ok and "" or ("   (expected " .. tostring(want) .. ")")))
end

-- 1. Turkish font transliteration
ns.realLetters = false
case(ns.T("Savaşta büyü ışığı"), "Savasta büyü isigi", "Turkish transliteration replaces ş/ğ/ı")
ns.realLetters = true
case(ns.T("Savaşta"), "Savaşta", "realLetters=true preserves Turkish glyphs")
ns.realLetters = false

-- 2. Keybind shortening & timer formatting
case(P.shortenKeybind("SHIFT-Q"), "S-Q", "shorten SHIFT-Q")
case(P.shortenKeybind("CTRL-BUTTON4"), "C-M4", "shorten CTRL-BUTTON4")
case(P.shortenKeybind("MOUSEWHEELDOWN"), "MWD", "shorten MOUSEWHEELDOWN")
case(P.shortenKeybind("BACKSPACE"), "BS", "shorten BACKSPACE -> BS (not BACKSPC!)")
case(P.shortenKeybind("●"), "", "ignore WoW range dot")
case(P.formatTimer(4.24), "4.2", "formatTimer under 10s uses 1 decimal")
case(P.formatTimer(9.96), "10", "formatTimer rounds 9.96 cleanly to 10 (not 10.0)")
case(P.formatTimer(12.6), "13", "formatTimer >=10s rounds whole seconds")
case(P.formatTimer(0), "", "formatTimer 0 returns empty")

-- 3. Escape stripping & custom input parser
case(P.stripEscapes("|cff69ccf0|Hspell:48108|h[Hot Streak]|h|r"), "[Hot Streak]", "stripEscapes cleans spell link")
local ids, names = P.parseCustomInput("48108, Hot Streak; 12536")
case(#ids, 2, "parseCustomInput extracts 2 numeric IDs")
case(ids[1], 48108, "parseCustomInput first ID")
case(names[1], "Hot Streak", "parseCustomInput extracts name")
local ids2, names2 = P.parseCustomInput("#48108, |Hspell:12536|h[Clearcasting]|h, inf")
case(#ids2, 2, "parseCustomInput handles #id and spell links cleanly")
case(names2[1], "inf", "parseCustomInput does not treat 'inf' as a numeric spell ID")
local fofRule = ns.RULE_BY_ID["mage_fingers_of_frost"]
case(P.matchesGlowSpell(fofRule, nil, "Cone of Cold(Rank 5)"), true, "matchesGlowSpell strips Classic/Forever (Rank X) suffix")
case(P.matchesGlowSpell(fofRule, nil, "!Ice Lance()"), true, "matchesGlowSpell strips ! prefix and empty () suffix")

-- 4. Mage procs & smart non-overlapping slot assignment
local mageState = {
	now = 1000,
	inCombat = true,
	playerClass = "MAGE",
	playerBuffs = {
		{ spellId = 48108, name = "Hot Streak", stacks = 0, duration = 10, expirationTime = 1006.5 },
		{ spellId = 999999, name = "Clearcasting", stacks = 0, duration = 15, expirationTime = 1002.0 }, -- custom Forever ID!
		{ spellId = 44544, name = "Fingers of Frost", stacks = 2, duration = 15, expirationTime = 1010.0 },
	},
	playerDebuffs = {},
	targetDebuffs = {
		{ spellId = 122, name = "Frost Nova", stacks = 0, duration = 8, expirationTime = 1005.0 },
	},
	targetExists = true,
	targetHostile = true,
	targetDead = false,
}
local acts = P.evaluateRules(ns.RULES, {}, mageState, ns.DEFAULTS)
case(#acts, 4, "Mage evaluates 4 simultaneous procs (incl. custom ID by name)")
case(acts[1].id, "mage_hot_streak", "Hot Streak sorts highest priority (100)")
case(acts[2].id, "mage_fingers_of_frost", "Fingers of Frost second (98)")
case(acts[2].stacks, 2, "Fingers of Frost preserves 2 stacks")
case(acts[3].id, "mage_shatter_frozen", "Frostbite / Frozen Target fires on target debuff (96)")
case(acts[4].id, "mage_clearcasting", "Clearcasting matched by name even with custom ID")
case(acts[4].urgent, true, "Clearcasting with 2.0s left flagged urgent")

local slots = P.assignSlots(acts)
case(slots.LEFT_1.id, "mage_hot_streak", "Hot Streak claims inner LEFT_1 slot")
case(slots.RIGHT_1.id, "mage_hot_streak", "Hot Streak claims inner RIGHT_1 slot")
case(slots.LEFT_2.id, "mage_fingers_of_frost", "Fingers of Frost (2 stacks) sits spaced side-by-side in LEFT_2")
case(slots.RIGHT_2.id, "mage_fingers_of_frost", "Fingers of Frost (2 stacks) sits spaced side-by-side in RIGHT_2")
case(slots.TOP_1.id, "mage_shatter_frozen", "Frozen Target (Frostbite/Nova) claims TOP_1 crown slot")
case(slots.TOP_2.id, "mage_clearcasting", "Clearcasting stacks cleanly in TOP_2 crown slot")
case(slots.LEFT.id, "mage_hot_streak", "Back-compat LEFT alias points to LEFT_1")

-- 4a. Fingers of Frost 1 stack = LEFT only, 2 stacks = BOTH; castTimeRatio fires Hot Streak; auraEngine suppresses duplicate Lua overlay
local fof1State = {
	now = 1000, inCombat = true, playerClass = "MAGE",
	playerBuffs = { { spellId = 400670, name = "Fingers of Frost", stacks = 1, duration = 15, expirationTime = 1012 } },
	playerDebuffs = {}, targetDebuffs = {},
	castTimeRules = { mage_hot_streak = true },
	auraEngineRules = { mage_hot_streak = true },
	auraEngineGlowRules = { mage_hot_streak = true, mage_fingers_of_frost = true },
}
local fof1Acts = P.evaluateRules(ns.RULES, {}, fof1State, ns.DEFAULTS)
case(#fof1Acts, 2, "Forever FoF 400670 + secret-safe Hot Streak castTimeRatio both fire")
case(fof1Acts[1].id, "mage_hot_streak", "Hot Streak fires via castTimeRatio")
case(fof1Acts[1].showOverlay, false, "AuraEngine-handled rule suppresses duplicate Lua overlay")
case(fof1Acts[1].showGlow, true, "Fallback castTimeRatio rule keeps Lua action bar glow active even when AuraEngine glow exists")
case(fof1Acts[2].showGlow, false, "Direct aura rule suppresses duplicate Lua glow when AuraEngine renders native button glow")
case(fof1Acts[2].position, "BOTH", "Fingers of Frost at 1 stack keeps BOTH slots for dimmed spent ghost")
case(fof1Acts[2].spentRight, true, "Fingers of Frost at 1 stack flags RIGHT arc as dimmed/faded spent stack")

-- 4b. Verify every built-in rule uses a canonical ART_STYLES entry matching its slot orientation
local artById = {}
for _, st in ipairs(ns.ART_STYLES) do artById[st.id] = st end
local badArtCount = 0
for _, r in ipairs(ns.RULES) do
	local st = ns.ART_BY_ID[r.art]
	local isHoriz = (r.position == "TOP" or r.position == "BOTTOM")
	if not st or (isHoriz and st.kind ~= "crown") or ((not isHoriz) and r.position ~= "NONE" and st.kind ~= "side") then
		badArtCount = badArtCount + 1
		print("  BAD ART: " .. tostring(r.id) .. " art=" .. tostring(r.art) .. " pos=" .. tostring(r.position))
	end
end
case(badArtCount, 0, "All built-in rules have canonical orientation-matched art")
case(#ns.ART_STYLES, 110, "Catalog: 62 proc pictures of the game, 25 of its frames, 23 of our own")
-- 4c. Every picture has its own id, a partner of the other kind, and something to show on Classic Era
local seenId, seenFile, badArt, eraIcons = {}, {}, {}, 0
for _, st in ipairs(ns.ART_STYLES) do
	local pair = st.kind == "crown" and ns.SIDE_FOR_CROWN[st.id] or st.kind == "side" and ns.CROWN_FOR_ART[st.id]
	local other = pair and artById[pair]
	if seenId[st.id] or (st.fileId and seenFile[st.fileId]) or not other or other.kind == st.kind
		or (st.fileId and not st.era and not ns.TEX[st.fallback]) or (st.icon and st.kind ~= "crown") then
		badArt[#badArt + 1] = st.id
	end
	seenId[st.id] = true
	if st.fileId then seenFile[st.fileId] = true end
	if st.icon and ns.hasArt(st) then eraIcons = eraIcons + 1 end
end
case(table.concat(badArt, " "), "", "Every picture: own id, own file, a partner, a stand-in")
case(eraIcons, 18, "Classic Era has 18 of the 25 frames")
case(ns.resolveArtTexture("icon_light", "TOP"), 629198, "Classic Era draws a frame it has itself")
case(ns.resolveArtTexture("icon_fire", "TOP"), ns.TEX.crown_fire, "Classic Era: a stand-in for a frame it lacks")
case(ns.isIconFrame("icon_light", "BOTTOM"), true, "A frame holds the buff's icon at the top and the bottom")
case(ns.isIconFrame("icon_light", "LEFT"), false, "... not on a side: its partner is there")
case(ns.isIconFrame("icon_fire", "TOP"), false, "... and not in a stand-in")
case(ns.isIconFrame("blizz_top_rime", "TOP"), false, "Other pictures have no icon")
-- Classic Era fallback (no C_Secrets): blizz_frost resolves cleanly to local Arc_Frost path
case(ns.resolveArtTexture("blizz_frost", "LEFT"), ns.TEX.frost, "Classic Era auto-falls back blizz_frost to local .tga")
-- WoW Forever 1.60 (C_Secrets.GetSpellAuraSecrecy): blizz_frost resolves to native Blizzard FileDataID 449489!
C_Secrets = { GetSpellAuraSecrecy = function() return 1 end }
case(ns.resolveArtTexture("blizz_frost", "LEFT"), 449489, "WoW Forever resolves blizz_frost to native Blizzard FileDataID 449489")
case(ns.resolveArtTexture("icon_fire", "TOP"), 4880073, "WoW Forever has every frame")
case(ns.isIconFrame("icon_fire", "TOP"), true, "... with the buff's icon in it")
case(ns.resolveArtTexture("icon_fire", "LEFT"), 449490, "... and its partner on the sides")
case(ns.resolveArtTexture("blizz_top_rime", "TOP"), 450930, "WoW Forever resolves blizz_top_rime to native Blizzard FileDataID 450930")
C_Secrets = nil

-- 4c. Verify trimmed Forever/Era catalog count and zero duplicate default art within ANY class
case(#ns.RULES, 52, "Rule catalog holds 51 verified WoW Forever / Classic Era procs & synergies, and the paladin's seal")
local classArts, classDups = {}, 0
for _, r in ipairs(ns.RULES) do
	classArts[r.class] = classArts[r.class] or {}
	if classArts[r.class][r.art] then
		classDups = classDups + 1
		print("  DUP ART in " .. r.class .. ": " .. r.id .. " shares " .. r.art .. " with " .. classArts[r.class][r.art])
	end
	classArts[r.class][r.art] = r.id
end
case(classDups, 0, "Every skill inside every class has its own distinct default overlay art")

-- 5. Warrior Overpower reactive window with stance hint + Execute
local warState = {
	now = 2000,
	inCombat = true,
	playerClass = "WARRIOR",
	stance = 3, -- Berserker Stance!
	targetExists = true,
	targetHostile = true,
	targetDead = false,
	targetHpPct = 16,
	playerBuffs = {},
	playerDebuffs = {},
	targetDebuffs = {},
	reactiveWindows = {
		war_overpower = { expires = 2004.2, triggeredAt = 1999.2, targetName = "Hogger" },
	},
	knownSpells = { war_overpower = true, war_execute = true },
	usableSpells = { war_overpower = false, war_execute = true },
}
local warActs = P.evaluateRules(ns.RULES, {}, warState, ns.DEFAULTS)
case(#warActs, 2, "Warrior fires Overpower (even in Berserker!) + Execute")
case(warActs[1].id, "war_overpower", "Overpower highest priority")
case(warActs[1].stanceHint, "Battle Stance", "Overpower warns Battle Stance when in Berserker")
case(warActs[2].id, "war_execute", "Execute fires at 16% target HP")

-- 5b. WoW Forever active synergies: Warrior Bloodthrill + Raging Blow (Berserker Rage) & Shaman Stormstrike target debuff
local warForever = P.evaluateRules(ns.RULES, {}, {
	now = 2100, inCombat = true, playerClass = "WARRIOR",
	playerBuffs = {
		{ spellId = 1289681, name = "Bloodthrill", stacks = 0, duration = 6, expirationTime = 2105 },
		{ spellId = 18499, name = "Berserker Rage", stacks = 0, duration = 10, expirationTime = 2108 },
	},
	playerDebuffs = {}, targetDebuffs = {},
}, ns.DEFAULTS)
case(#warForever, 2, "Warrior Bloodthrill + Berserker Rage (Raging Blow) both fire cleanly")
case(warForever[1].id, "war_bloodthrill", "Bloodthrill triggers Overpower alert on Rend proc")
case(warForever[2].id, "war_raging_blow", "Berserker Rage unlocks Raging Blow alert")

local shaStorm = P.evaluateRules(ns.RULES, {}, {
	now = 2100, inCombat = true, playerClass = "SHAMAN",
	targetExists = true, targetHostile = true, targetDead = false,
	playerBuffs = {}, playerDebuffs = {},
	targetDebuffs = { { spellId = 17364, name = "Stormstrike", stacks = 0, duration = 12, expirationTime = 2110 } },
}, ns.DEFAULTS)
case(#shaStorm, 1, "Shaman Stormstrike target debuff (+20% Nature) fires cleanly")
case(shaStorm[1].id, "sha_stormstrike_debuff", "Winning Shaman debuff rule is sha_stormstrike_debuff")

-- 6. Mouse Cursor HUD & Comet Sparkle Studio resolution (unified across ALL classes by default!)
local curMageIdle = P.resolveCursorHUD(ns.DEFAULTS, "MAGE", nil, false, false)
case(curMageIdle.visible, false, "Mouse HUD stays hidden out of combat by default (combat mode)")
case(curMageIdle.style, "comet_star", "Default unified Mouse HUD style is comet_star on Mage")
case(curMageIdle.sizePx, 48, "Default medium Mouse HUD size is 48px")
case(curMageIdle.sparkleCore, true, "Sparkle Comet Head enabled by default")
case(curMageIdle.drawExtraSparkle, false, "Comet Starburst avoids double-stacking a second sparkle star over itself")
case(curMageIdle.hideOnMouselook, true, "Smart Blizzard mouselook/drag/AoE/map hiding enabled by default")
case(curMageIdle.idleFade, true, "Smart OOC soft alpha & idle fade enabled by default")
case(curMageIdle.trailId, "comet_star", "Default Mouse HUD comet trail is Starlight Comet")
case(#ns.CURSOR_STYLES, 14, "Mouse HUD offers 14 selectable center styles")
case(#ns.CURSOR_TRAILS, 12, "Mouse HUD offers 12 selectable comet/sparkle trails")

local curRing = P.resolveCursorHUD({ cursorEnabled = true, cursorStyle = "rune_ring", cursorSparkleCore = true, cursorMode = "combat" }, "MAGE", nil, true, false)
case(curRing.drawExtraSparkle, true, "Hollow ring styles still draw the subtle center sparkle core")

local curMageCombat = P.resolveCursorHUD(ns.DEFAULTS, "MAGE", nil, true, false)
case(curMageCombat.visible, true, "Mouse HUD activates immediately on combat with zero procs")

local curWar = P.resolveCursorHUD(ns.DEFAULTS, "WARRIOR", warActs[1], true, false)
case(curWar.style, "comet_star", "Default Mouse HUD style stays identical (comet_star) on Warrior too")
case(curWar.procActive, true, "Mouse HUD detects active Overpower proc")
case(curWar.procReact, true, "Mouse HUD enables proc flare when cursorProcReact is true")
case(curWar.showProcBadge, nil, "Mouse HUD has no floating spell badge beside cursor")

local curWarClassAuto = P.resolveCursorHUD({ cursorEnabled = true, cursorMode = "combat", cursorStyle = "class_auto" }, "WARRIOR", nil, true, false)
case(curWarClassAuto.style, "reticle", "Explicit class_auto opt-in still resolves Warrior reticle cleanly")

local curNoReact = P.resolveCursorHUD({ cursorEnabled = true, cursorMode = "combat", cursorProcReact = false }, "WARRIOR", warActs[1], true, false)
case(curNoReact.procReact, false, "Mouse HUD disables flare/pulse cleanly when cursorProcReact is false")

local curTrailOnly = P.resolveCursorHUD({ cursorEnabled = true, cursorMode = "always", cursorStyle = "trail_only", cursorTrail = "rainbow_comet", cursorTrailLength = "hyper" }, "MAGE", nil, false, false)
case(curTrailOnly.hideRing, true, "Trail-only mode hides ring while keeping Comet Trail active")
case(curTrailOnly.trailColor, "rainbow", "Rainbow Prism trail sets rainbow color mode")
case(curTrailOnly.trailLife > 0.9, true, "Comet Tail length increases particle lifetime")

local curProcOnlyIdle = P.resolveCursorHUD({ cursorMode = "proc", cursorEnabled = true }, "MAGE", nil, true, false)
case(curProcOnlyIdle.visible, false, "Mouse HUD hides when mode=proc and no proc active")

local curCustom = P.resolveCursorHUD({ cursorStyle = "crescent", cursorSize = "xlarge", cursorMode = "always", cursorEnabled = true }, "MAGE", nil, false, false)
case(curCustom.visible, true, "Mouse HUD shows out of combat when user explicitly picks always")
case(curCustom.style, "crescent", "User can override Mouse HUD style to crescent")
case(curCustom.sizePx, 78, "XLarge Mouse HUD size is 78px")

-- 6b. Server overlay fallback: no cross-firing PoM on Hot Streak+Pyroblast, and disabled rules cannot be bypassed!
local srvActs = P.evaluateRules(ns.RULES, {}, {
	now = 1000, inCombat = true, playerClass = "MAGE",
	playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
	serverOverlaySpells = {
		[48108] = { triggeredAt = 1000, name = "Hot Streak" },
		[11366] = { triggeredAt = 1000, name = "Pyroblast" },
	},
}, ns.DEFAULTS)
case(#srvActs, 1, "Simultaneous Hot Streak + Pyroblast server glows fire ONLY Hot Streak (never cross-fire PoM!)")
case(srvActs[1].id, "mage_hot_streak", "Winning server-glow rule is mage_hot_streak")

local srvDisabled = P.evaluateRules(ns.RULES, { mage_hot_streak = { enabled = false } }, {
	now = 1000, inCombat = true, playerClass = "MAGE",
	playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
	serverOverlaySpells = { [48108] = { triggeredAt = 1000, name = "Hot Streak" } },
}, ns.DEFAULTS)
case(#srvDisabled, 0, "Disabling a rule blocks server-glow fallback (never synthesizes bypass overlay!)")

-- 6c. CDM respects minStacks (e.g. Shaman Maelstrom Weapon 5 stacks does NOT fire at 1 stack!)
local cdmLow = P.evaluateRules(ns.RULES, {}, {
	now = 1000, inCombat = true, playerClass = "SHAMAN",
	playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
	cdmActiveRules = { sha_maelstrom = { triggeredAt = 1000, stacks = 1 } },
}, ns.DEFAULTS)
case(#cdmLow, 0, "CDM fallback respects minStacks=5 (Maelstrom Weapon does not fire at 1 stack)")
local cdmFull = P.evaluateRules(ns.RULES, {}, {
	now = 1000, inCombat = true, playerClass = "SHAMAN",
	playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
	cdmActiveRules = { sha_maelstrom = { triggeredAt = 1000, stacks = 5 } },
}, ns.DEFAULTS)
case(#cdmFull, 1, "CDM fallback fires Maelstrom Weapon cleanly at 5 stacks")

-- 7. Session Proc Analytics
local st = {}
P.recordStat(st, "mage_hot_streak", "Hot Streak", "fired")
P.recordStat(st, "mage_hot_streak", "Hot Streak", "used", 0.6)
P.recordStat(st, "mage_hot_streak", "Hot Streak", "fired")
P.recordStat(st, "mage_hot_streak", "Hot Streak", "used", 1.0)
P.recordStat(st, "mage_hot_streak", "Hot Streak", "fired")
P.recordStat(st, "mage_hot_streak", "Hot Streak", "expired")
local sum = P.summarizeStats(st)
case(#sum, 1, "Stats summarizes 1 rule")
case(sum[1].useRatePct, 67, "Stats calculates 67% use rate (2/3)")
case(math.floor(sum[1].avgReaction * 10 + 0.5), 8, "Stats calculates 0.8s average reaction")

-- 8. The size of the on-screen group: pictures, gaps and countdowns from one Scale
local function size(scale, base, spread)
	local a, b, c = P.overlaySize({ overlayScale = scale, overlayScaleBase = base, overlaySpread = spread })
	return string.format("%.3f %.3f %.1f", a, b, c)
end
case(size(1, 1, 128), "1.000 1.000 128.0", "Group at 100%: the spread as set")
case(size(1.5, 1, 128), "1.500 1.500 192.0", "Group at 150%: the gaps grow with the pictures")
case(size(1.4, 1.4, 200), "1.400 1.000 200.0", "A profile from before with Scale 1.4 keeps its gaps and countdowns")
case(size(0.7, 1.4, 200), "0.700 0.500 100.0", "Half of that: half the gaps")
case(size(9, nil, nil), "1.800 1.800 230.4", "Scale stays within 0.5 .. 1.8; missing settings have defaults")

-- 9. The frames with a buff's icon in them: a place and a size of their own
do
	local isFrame = function(art, position) return art == "frame" and (position == "TOP" or position == "BOTTOM") end
	local rules = {
		{ id = "a", class = "MAGE", art = "frame", position = "TOP" }, { id = "b", class = "MAGE", art = "fire", position = "TOP" },
		{ id = "c", class = "ROGUE", art = "frame", position = "TOP" }, { id = "d", class = "ALL", art = "frame", position = "BOTH" },
	}
	local custom = {
		{ id = "e", class = "ALL", art = "frost", position = "BOTH" }, { id = "f", art = "frame", position = "BOTTOM" },
		{ id = "g", class = "ALL", art = "frame", position = "TOP", defaultEnabled = false },
	}
	local function list(settings)
		local out = {}
		for i, own in ipairs(P.ownPictures(rules, custom, settings, "MAGE", isFrame)) do out[i] = own.id .. own.nth end
		return table.concat(out, " ")
	end
	case(list({}), "a1 f1", "Own places: this class's frames at the top and the bottom, and nothing else")
	case(list({ rules = { e = { art = "frame", position = "TOP" }, f = { showOverlay = false } } }), "a1 e2", "... after the player's own choices")

	local s = { overlayOffsetX = 10, overlayOffsetY = -20, overlayScale = 1, overlaySpread = 128, ownPlaces = { q = { x = 300, y = 5 } }, ownSizes = { q = 1.5, r = 0.5 } }
	case((string.format("%g %g %g", P.ownPlace(s, "z", "TOP", 1))), "10 209 1", "Never moved: over the group's own top picture")
	case((string.format("%g %g %g", P.ownPlace(s, "z", "BOTTOM", 1))), "10 -249 1", "... or under the bottom one")
	case((string.format("%g %g", P.ownPlace(s, "z", "TOP", 2))), "10 304", "... the next one further out")
	case((string.format("%g %g %g", P.ownPlace(s, "r", "TOP", 1))), "10 179.5 0.5", "... a smaller one as near to the group")
	case((string.format("%g %g %g", P.ownPlace(s, "q", "TOP", 1))), "300 5 1.5", "Moved: where it was put, in its own size")
	case(select(4, P.ownPlace(s, "q", "TOP", 1)), true, "... and it no longer goes with the group")
	case((string.format("%g %g %g", P.ownPlace(s, "shield", "LEFT", 1))), "-75 -58 1", "The shield bar: beside the character, on its left")
	case((string.format("%g %g %g", P.ownPlace(s, "shield", "RIGHT", 1))), "95 -58 1", "... or as far on the right")
	case(string.format("%.2f", P.sideDistance(s)), "92.16", "No bars: the side pictures stand where the spread says")
	P.barCount = { LEFT = 1, RIGHT = 2 }
	case(string.format("%.2f", P.sideDistance(s)), "155.00", "Two bars on a side: they have room before the pictures")
	case((string.format("%g %g", P.ownPlace(s, "shield", "RIGHT", 2))), "153 -58", "... side by side")
	case((string.format("%.1f", (P.ownPlace(s, "shield", "RIGHT", 3)))), "389.4", "... and a third one behind the pictures")
	case(string.format("%.2f", P.sideDistance(s, { RIGHT = { x = 400, y = 0 } })), "97.00", "Far out: the pictures do not follow")
	case(string.format("%.2f", P.sideDistance(s, { RIGHT = { x = 100, y = 300 } })), "97.00", "High above: nor then")
	local r = { overlayOffsetX = 0, overlayOffsetY = 0, overlayScale = 0.9, overlaySpread = 165, ownPlaces = {}, ownSizes = {} }
	local function where(id, side, nth) return (string.format("%.1f %.1f", P.ownPlace(r, id, side, nth))) end
	r.barRows = P.rowsAround(r, -87.8, -50)
	case(where("shield", "LEFT", 1), "-87.8 -50.0", "Both sides: as far on the left")
	case(where("bar_a", "RIGHT", 1), "87.8 -50.0", "... as on the right")
	case(where("bar_b", "RIGHT", 2), "140.0 -50.0", "... the next one behind it, with a gap")
	r.barRows.RIGHT = P.rowThrough(r, "RIGHT", 2, 200, 10)
	case(where("bar_a", "RIGHT", 1) .. " " .. where("shield", "LEFT", 1), "147.8 10.0 -87.8 -50.0", "The second one is dragged: the first goes with it, the other side stays")
	r.ownPlaces.bar_b = { x = 5, y = 6 }
	case(where("bar_b", "RIGHT", 2), "5.0 6.0", "A place of its own: not in the row")
	case(string.format("%.1f %.1f", P.rowsAround(r, 500, 400).RIGHT.x, P.rowsAround(r, 500, 400).RIGHT.y) == string.format("%.1f %.1f", P.ownHome(r, "RIGHT", 1, 0.9)), true,
		"From far away: beside the character as at first")
	local slots = P.assignSlots({ { id = "a", art = "frame", position = "TOP", showOverlay = true }, { id = "b", art = "fire", position = "TOP", showOverlay = true } }, isFrame)
	case(slots.TOP_1.id, "b", "A frame with its own place takes no slot of the group")
	P.barCount = { LEFT = 0, RIGHT = 0 }
end

do
	local bad = {}
	for id, spell in pairs(ns.SHIELD_SPELLS) do
		if type(id) ~= "number" or not (spell.lasts and spell.lasts > 0) then bad[#bad + 1] = tostring(id) end
	end
	case(#bad == 0 and ns.SHIELD_SPELLS[17].ally == true and ns.SHIELD_SPELLS[13033].lasts == 60 and ns.SHIELD_SPELLS[1463] == nil, true,
		"Shield spells: every rank knows how long it lasts; no Mana Shield")
	for _, class in ipairs(ns.CLASSES) do
		local st = ns.ART_BY_ID[ns.SHIELD_ART[class.id] or ns.SHIELD_ART.ALL]
		if not st or st.kind ~= "side" then bad[#bad + 1] = class.id end
	end
	case(table.concat(bad, " "), "", "The shield bar has an upright picture for every class")
end

-- A bar that looks like a proc is taken for one
do
	local bad = {}
	for _, class in ipairs(ns.CLASSES) do
		local game, ours = {}, {} -- [picture] = whose it is
		local function mine(art, eraArt, who, free)
			local st = ns.ART_BY_ID[art]
			if not st or st.kind ~= "side" then return end
			local era = eraArt or st.fallback or art
			if not free and (game[art] or ours[era]) then bad[#bad + 1] = who .. "=" .. (game[art] or ours[era]) end
			game[art], ours[era] = who, who
		end
		for _, r in ipairs(ns.RULES) do
			if r.class == class.id or r.class == "ALL" then mine(r.art, nil, r.id, true) end
		end
		for _, set in ipairs(ns.SPEC_SETS[class.id] or {}) do
			mine(set.side, nil, "set " .. set.id, true)
			mine(set.sideAlt, nil, "set " .. set.id, true)
		end
		for _, bar in ipairs(ns.BARS) do
			if bar.class == class.id then mine(bar.art, bar.eraArt or bar.forever and bar.id, bar.id) end
		end
		mine(ns.SHIELD_ART[class.id] or ns.SHIELD_ART.ALL, "shield", "shield " .. class.id) -- (Classic Era has no shield bar)
	end
	case(table.concat(bad, " "), "", "No bar has the picture of a proc of its class, nor of another bar")
end

do
	local bad, seen = {}, {}
	for _, bar in ipairs(ns.BARS) do
		local st = ns.ART_BY_ID[bar.art]
		if seen[bar.id] or not ns.CLASS_BY_ID[bar.class] or #bar.spellIds == 0 or not (bar.lasts or bar.charges) or (bar.school and not bar.lasts)
			or not st or st.kind ~= "side" or (bar.eraArt and not ns.TEX[bar.eraArt]) or not (bar.name and bar.nameTr and bar.desc and bar.descTr) then bad[#bad + 1] = bar.id end
		seen[bar.id] = true
		for id in pairs(bar.ids) do
			if seen[id] then bad[#bad + 1] = bar.id .. " " .. id end
			seen[id] = true
		end
	end
	case(table.concat(bad, " "), "", "Bars: each with its own spells, an upright picture, both languages, and a time or charges")
end

-- 10. The order of the Live Buff Catcher
do
	local function e(name, onYou, duration, gainedAt)
		return { name = name, onYou = onYou, duration = duration, shortProc = duration > 0 and duration <= 180, gainedAt = gainedAt }
	end
	local list = {
		e("old proc", false, 10, 5), e("mount", true, 0, 9), e("armor", true, 1800, 9), e("gone long", false, 3600, 8), e("warchief", true, 3600, 2),
		e("new proc", false, 15, 7), e("rallying cry", true, 7200, 1), e("shield", true, 60, 3), e("trinket", true, 20, 6),
	}
	table.sort(list, P.catcherOrder)
	local names = {}
	for i, x in ipairs(list) do names[i] = x.name end
	case(table.concat(names, ", "), "trinket, shield, rallying cry, warchief, armor, mount, new proc, old proc, gone long",
		"Catcher: on you first (procs, then the longest), then what was seen before")
end

-- 11. Forensic proc-lifecycle & cross-class regression tests
do
	-- 11a. Fingers of Frost 0-application lingering charge (400670 / 74396) stays active with dimmed Right ghost + glows Frostfire Bolt
	local fof0 = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = true, playerClass = "MAGE",
		playerBuffs = { { spellId = 400670, name = "Fingers of Frost", stacks = 0, duration = 15, expirationTime = 1005 } },
		playerDebuffs = {}, targetDebuffs = {},
	}, ns.DEFAULTS)
	case(#fof0, 1, "FoF 0-application lingering charge stays active while time remains")
	case(fof0[1].position, "BOTH", "FoF 0-application keeps BOTH layout for spentRight ghost")
	case(fof0[1].spentRight, true, "FoF 0-application dims Right arc while keeping Left lit")
	case(P.matchesGlowSpell(ns.RULE_BY_ID.mage_fingers_of_frost, 44614, "Frostfire Bolt"), true, "FoF glows Frostfire Bolt (44614)")

	-- 11b. Passive talent/rune IDs are stripped from buff spellIds so they never cause false matches
	local function hasId(rule, target)
		for _, id in ipairs(rule.spellIds or {}) do if id == target then return true end end
		return false
	end
	case(hasId(ns.RULE_BY_ID.mage_fingers_of_frost, 400647), false, "FoF strips passive rune ID 400647")
	case(hasId(ns.RULE_BY_ID.mage_hot_streak, 44448), false, "Hot Streak strips passive talent ID 44448")
	case(hasId(ns.RULE_BY_ID.mage_missile_barrage, 400588), false, "Missile Barrage strips passive rune ID 400588")
	case(hasId(ns.RULE_BY_ID.lock_decimation, 63165), false, "Decimation strips passive talent ID 63165")
	case(hasId(ns.RULE_BY_ID.pri_blackout, 15326), false, "Blackout strips passive talent ID 15326")
	case(hasId(ns.RULE_BY_ID.pal_infusion_of_light, 426065), false, "Infusion of Light strips passive rune ID 426065")

	-- 11c. Server glow on Frostfire Bolt (44614) matches Fingers of Frost (buff), NEVER target_debuff mage_shatter_frozen!
	local srvFfb = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = true, playerClass = "MAGE",
		playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
		serverOverlaySpells = {
			[44614] = { triggeredAt = 1000, name = "Frostfire Bolt" },
			[400640] = { triggeredAt = 1000, name = "Ice Lance" },
		},
	}, ns.DEFAULTS)
	case(#srvFfb, 1, "Frostfire Bolt + Ice Lance server glows resolve to 1 buff rule (never double or hijack target_debuff)")
	case(srvFfb[1].id, "mage_fingers_of_frost", "Frostfire Bolt server glow matches mage_fingers_of_frost, not mage_shatter_frozen")

	-- 11d. Unknown Forever buff spell ID is NOT suppressed by AuraEngine even when AuraEngine watches the rule's known IDs
	local unkActs = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = false, playerClass = "MAGE",
		playerBuffs = { { spellId = 1249999, name = "Fingers of Frost", stacks = 1, duration = 15, expirationTime = 1005 } },
		playerDebuffs = {}, targetDebuffs = {},
		auraEngineRules = { mage_fingers_of_frost = true },
		auraEngineGlowRules = { mage_fingers_of_frost = true },
		auraEngineWatched = { mage_fingers_of_frost = { [400669] = true, [44544] = true, [400670] = true, [74396] = true } },
	}, ns.DEFAULTS)
	case(unkActs[1].showOverlay, true, "Unknown Forever FoF spell ID falls back to Lua overlay instead of being suppressed")
	case(unkActs[1].showGlow, true, "Unknown Forever FoF spell ID falls back to Lua glow instead of being suppressed")

	-- 11e. CDM past estDuration clears duration/remaining to 0 instead of collapsing to 0/15s stub; readable CDM expires wins
	local cdmExpiredEst = P.evaluateRules(ns.RULES, {}, {
		now = 1020, inCombat = true, playerClass = "MAGE",
		playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
		cdmActiveRules = { mage_fingers_of_frost = { triggeredAt = 1000, stacks = 1 } },
	}, ns.DEFAULTS)
	case(#cdmExpiredEst, 1, "CDM buff still visible past estDuration stays active")
	case(cdmExpiredEst[1].duration, 0, "CDM buff past estDuration resets duration=0 so Mask_V does not collapse")
	case(cdmExpiredEst[1].remaining, 0, "CDM buff past estDuration resets remaining=0")

	local cdmExact = P.evaluateRules(ns.RULES, {}, {
		now = 1005, inCombat = true, playerClass = "MAGE",
		playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
		cdmActiveRules = { mage_fingers_of_frost = { triggeredAt = 1000, duration = 15, expires = 1015, stacks = 2 } },
	}, ns.DEFAULTS)
	case(cdmExact[1].remaining, 10, "CDM readable expires computes exact remaining seconds")

	-- 11f. mineOnly = true rejects another player's debuff (isMine=false) while accepting own (isMine=true)
	local otherSS = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = true, playerClass = "SHAMAN",
		targetExists = true, targetHostile = true, targetDead = false,
		playerBuffs = {}, playerDebuffs = {},
		targetDebuffs = { { spellId = 17364, name = "Stormstrike", stacks = 2, duration = 12, expirationTime = 1010, isMine = false } },
	}, ns.DEFAULTS)
	case(#otherSS, 0, "mineOnly rejects another Shaman's Stormstrike debuff (isMine=false)")
	local ownSS = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = true, playerClass = "SHAMAN",
		targetExists = true, targetHostile = true, targetDead = false,
		playerBuffs = {}, playerDebuffs = {},
		targetDebuffs = { { spellId = 17364, name = "Stormstrike", stacks = 2, duration = 12, expirationTime = 1010, isMine = true } },
	}, ns.DEFAULTS)
	case(#ownSS, 1, "mineOnly accepts player's own Stormstrike debuff (isMine=true)")

	-- 11g. offCooldownSpells gates reactive & execute triggers when spell is on cooldown
	local opOnCd = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = true, playerClass = "WARRIOR", stance = 2,
		playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
		knownSpells = { war_overpower = true },
		offCooldownSpells = { war_overpower = false },
		reactiveWindows = { war_overpower = { triggeredAt = 999, expires = 1004 } },
	}, ns.DEFAULTS)
	case(#opOnCd, 0, "Reactive Overpower does not fire while spell is on cooldown")
	local howOnCd = P.evaluateRules(ns.RULES, {}, {
		now = 1000, inCombat = true, playerClass = "PALADIN",
		targetExists = true, targetHostile = true, targetDead = false, targetHpPct = 15,
		playerBuffs = {}, playerDebuffs = {}, targetDebuffs = {},
		knownSpells = { pal_hammer_of_wrath = true },
		offCooldownSpells = { pal_hammer_of_wrath = false },
	}, ns.DEFAULTS)
	case(#howOnCd, 0, "Execute Hammer of Wrath does not fire while spell is on cooldown")
end

-- 12. Native WoW in-game glow styles, per-build themes (28 specs across 9 classes), & distinct color separation
do
	case(ns.DEFAULTS.glowStyle, "ants", "Default glowStyle is ants (native WoW Proc Glow)")
	case(ns.DEFAULTS.glowPips, true, "Default glowPips is enabled")
	case(#ns.GLOW_STYLES, 6, "6 native WoW glow styles registered (ants, pulse, sparkle, brackets, pixel, bar)")
	local ids = {}
	for _, gs in ipairs(ns.GLOW_STYLES) do ids[gs.id] = (type(gs.name) == "string" and type(gs.nameTr) == "string") end
	case(ids.ants and ids.pulse and ids.sparkle and ids.brackets and ids.pixel and ids.bar, true, "All 6 native WoW glow styles have EN and TR labels")
	case(type(ns.GLOW_ASSETS) == "table" and ns.GLOW_ASSETS.procLoopAtlas == "UI-HUD-ActionBar-Proc-Loop-Flipbook" and ns.GLOW_ASSETS.pipOrb == "Interface\\COMMON\\Indicator-Gray", true,
		"Native WoW in-game glow asset catalog defines FlipBook atlases and Indicator-Gray orbs")

	local specCount, badSpec = 0, 0
	for cls, sets in pairs(ns.SPEC_SETS) do
		for _, s in ipairs(sets) do
			specCount = specCount + 1
			if not (ids[s.glowStyle] and type(s.color) == "table" and type(s.color2) == "table" and type(s.color3) == "table") then
				badSpec = badSpec + 1
			end
		end
	end
	case(specCount == 37 and badSpec == 0, true, "All 28 class builds and 9 class sets define a valid glowStyle + 3-color palette")
	for _, class in ipairs(ns.CLASSES) do
		local sets = ns.SPEC_SETS[class.id]
		local own = sets and sets[#sets]
		if sets then
			local fresh, kinds = #sets <= 5 and own.both == true, true -- (the Spells tab has five buttons)
			for i = 1, #sets - 1 do
				fresh = fresh and sets[i].id ~= own.id and sets[i].side ~= own.side and sets[i].crown ~= own.crown and not sets[i].both
			end
			for _, key in ipairs({ "side", "sideAlt", "crown", "crownAlt" }) do
				local st = ns.ART_BY_ID[own[key]]
				kinds = kinds and st and st.fileId and st.kind == (key:find("side") and "side" or "crown")
			end
			case(fresh and kinds and own.side ~= own.sideAlt and own.crown ~= own.crownAlt, true, "Class set " .. class.id .. ": four pictures of the game, none its builds' main ones")
		end
	end

	local cyan = { 0.36, 0.88, 1.00 }
	local slot1 = P.distinctGlowColor(cyan, {})
	case(slot1 == cyan, true, "Slot 1 keeps exact base color untouched (zero allocation)")
	local slot2 = P.distinctGlowColor({ 0.36, 0.88, 1.00 }, { slot1 })
	local d12 = (slot2[1] - slot1[1])^2 + (slot2[2] - slot1[2])^2 + (slot2[3] - slot1[3])^2
	case(d12 >= 0.18, true, "Slot 2 auto-separates when base color duplicates Slot 1")
	local slot3 = P.distinctGlowColor({ 0.36, 0.88, 1.00 }, { slot1, slot2 })
	local d13 = (slot3[1] - slot1[1])^2 + (slot3[2] - slot1[2])^2 + (slot3[3] - slot1[3])^2
	local d23 = (slot3[1] - slot2[1])^2 + (slot3[2] - slot2[2])^2 + (slot3[3] - slot2[3])^2
	case(d13 >= 0.18 and d23 >= 0.18, true, "Slot 3 auto-separates cleanly from BOTH Slot 1 and Slot 2")
	local gold = { 1.00, 0.80, 0.22 }
	case(P.distinctGlowColor(gold, { slot1 }) == gold, true, "Already-distinct color is preserved verbatim")
end

print(bad == 0 and "ALL UNIT CASES PASS" or (bad .. " UNIT CASE(S) FAILED"))
if bad > 0 then error("unit cases failed") end
