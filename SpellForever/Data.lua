local ADDON, ns = ...

ns.VERSION = "0.4.0"
ns.ADDON = ADDON
ns.LOGO = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Logo"

local OV = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Overlays\\"
local CU = "Interface\\AddOns\\" .. ADDON .. "\\Media\\Cursor\\"
ns.TEX = {
	-- 13 Vertical Side Arcs (256x512)
	arcane     = OV .. "Arc_Arcane",
	fire       = OV .. "Arc_Fire",
	frost      = OV .. "Arc_Frost",
	blade      = OV .. "Arc_Blade",
	blood      = OV .. "Arc_Blood",
	dagger     = OV .. "Arc_Dagger",
	shadow     = OV .. "Arc_Shadow",
	felfire    = OV .. "Arc_FelFire",
	holy       = OV .. "Arc_Holy",
	nature     = OV .. "Arc_Nature",
	feral      = OV .. "Arc_Feral",
	solarlunar = OV .. "Arc_SolarLunar",
	lightning  = OV .. "Arc_Lightning",
	-- 10 Creative Horizontal Top/Bottom VFX (512x256)
	crown           = OV .. "Crown_Frostfire",
	crown_frost     = OV .. "Crown_Frost",
	crown_fire      = OV .. "Crown_Fire",
	crown_arcane    = OV .. "Crown_Arcane",
	crown_frostfire = OV .. "Crown_Frostfire",
	crown_execute   = OV .. "Crown_Execute",
	crown_holy      = OV .. "Crown_Holy",
	crown_nature    = OV .. "Crown_Nature",
	crown_void      = OV .. "Crown_Void",
	crown_storm     = OV .. "Crown_Storm",
	crown_dragon    = OV .. "Crown_Dragon",
	frostfire       = OV .. "Crown_Frostfire",
	execute         = OV .. "Crown_Execute",
	-- AuraContainer drain masks
	mask_v     = OV .. "Mask_V",
	mask_h     = OV .. "Mask_H",
	timer_pill = OV .. "Timer_Pill",
	-- Mouse Cursor HUD center/ring geometries + sweep mask + 10 comet/sparkle trail particles
	cursor_rune_ring   = CU .. "Cursor_RuneRing",
	cursor_reticle     = CU .. "Cursor_Reticle",
	cursor_halo        = CU .. "Cursor_Halo",
	cursor_crescent    = CU .. "Cursor_Crescent",
	cursor_minimal     = CU .. "Cursor_Minimal",
	cursor_comet_star  = CU .. "Cursor_CometStar",
	cursor_nova_flare  = CU .. "Cursor_NovaFlare",
	cursor_frost_flake = CU .. "Cursor_FrostFlake",
	cursor_phoenix_sun = CU .. "Cursor_PhoenixSun",
	cursor_void_vortex = CU .. "Cursor_VoidVortex",
	cursor_hex_sigil   = CU .. "Cursor_HexSigil",
	cursor_dragon_orb  = CU .. "Cursor_DragonOrb",
	cursor_sweep       = CU .. "Cursor_Sweep",
	particle_star      = CU .. "Particle_Star",
	particle_dust      = CU .. "Particle_Dust",
	particle_ember     = CU .. "Particle_Ember",
	particle_crystal   = CU .. "Particle_Crystal",
	particle_orb       = CU .. "Particle_Orb",
	particle_bolt      = CU .. "Particle_Bolt",
	particle_wisp      = CU .. "Particle_Wisp",
	particle_gleam     = CU .. "Particle_Gleam",
	particle_petal     = CU .. "Particle_Petal",
	particle_slash     = CU .. "Particle_Slash",
}

-- Game fonts (Friz Quadrata, Arial Narrow) lack ş, ğ, ı, Ş, Ğ, İ and render them as boxes.
local LETTERS = {
	["\196\177"] = "i", ["\196\176"] = "I", -- ı İ
	["\196\159"] = "g", ["\196\158"] = "G", -- ğ Ğ
	["\197\159"] = "s", ["\197\158"] = "S", -- ş Ş
}
function ns.T(s)
	if type(s) ~= "string" or ns.realLetters then return s end
	return (s:gsub("[\196\197][\128-\191]", LETTERS))
end

ns.lang = "en"
function ns.L(tr, en)
	if ns.lang == "tr" or en == nil then return tr end
	return en
end
function ns.isTr() return ns.lang == "tr" end

-- Shared secret-value guard for WoW Forever 1.60 / Midnight 12.x.
-- ALWAYS check ns.isSecret(v) BEFORE type(), truthiness, ==, ~=, <, >, or table indexing!
function ns.isSecret(v)
	if issecretvalue and issecretvalue(v) then return true end
	if issecrettable and issecrettable(v) then return true end
	if canaccessvalue and not canaccessvalue(v) then return true end
	return false
end

-- Class catalog (Mage featured first, followed by all Classic/Forever classes + Global/All).
ns.CLASSES = {
	{ id = "MAGE",    name = "Mage",    nameTr = "Mage",    color = { 0.41, 0.80, 0.94 } },
	{ id = "WARRIOR", name = "Warrior", nameTr = "Warrior", color = { 0.78, 0.61, 0.43 } },
	{ id = "ROGUE",   name = "Rogue",   nameTr = "Rogue",   color = { 1.00, 0.96, 0.41 } },
	{ id = "WARLOCK", name = "Warlock", nameTr = "Warlock", color = { 0.58, 0.51, 0.79 } },
	{ id = "PRIEST",  name = "Priest",  nameTr = "Priest",  color = { 1.00, 1.00, 1.00 } },
	{ id = "DRUID",   name = "Druid",   nameTr = "Druid",   color = { 1.00, 0.49, 0.04 } },
	{ id = "SHAMAN",  name = "Shaman",  nameTr = "Shaman",  color = { 0.14, 0.55, 1.00 } },
	{ id = "PALADIN", name = "Paladin", nameTr = "Paladin", color = { 0.96, 0.55, 0.73 } },
	{ id = "HUNTER",  name = "Hunter",  nameTr = "Hunter",  color = { 0.67, 0.83, 0.45 } },
	{ id = "ALL",     name = "All / Trinkets", nameTr = "Genel / Trinket", color = { 0.92, 0.80, 0.42 } },
}

ns.CLASS_BY_ID = {}
for _, c in ipairs(ns.CLASSES) do ns.CLASS_BY_ID[c.id] = c end

-- The pictures:
--   62 of the game's own proc pictures (37 side, 25 top / bottom): WoW Forever / Retail; Classic Era shows `fallback`
--   25 of the game's extra button frames with the buff's own icon in the middle (`icon`); `era`: Classic Era has the file too
--   23 of our own (13 side, 10 top / bottom)
-- `pair`: the picture that takes over when the rule goes from a side to the top or bottom, or back (else see the maps below)
ns.ART_STYLES = {
	-- 37 Authentic Organic In-Game Blizzard Side Arcs (128x256 / 256x512)
	{ id = "blizz_frost",      group = "native_side", kind = "side",  fileId = 449489, fallback = "frost",      name = "WoW Frozen Fingers",   nameTr = "WoW Buz Parmakları" },
	{ id = "blizz_fire",       group = "native_side", kind = "side",  fileId = 449490, fallback = "fire",       name = "WoW Hot Streak",       nameTr = "WoW Hot Streak" },
	{ id = "blizz_arcane",     group = "native_side", kind = "side",  fileId = 449486, fallback = "arcane",     name = "WoW Arcane Missiles",  nameTr = "WoW Arcane Missiles" },
	{ id = "blizz_clearcast",  group = "native_side", kind = "side",  fileId = 450921, fallback = "arcane",     name = "WoW Mana Arc",         nameTr = "WoW Mana Yayı" },
	{ id = "blizz_sudden",     group = "native_side", kind = "side",  fileId = 449493, fallback = "blade",      name = "WoW Sudden Death",     nameTr = "WoW Sudden Death" },
	{ id = "blizz_blood",      group = "native_side", kind = "side",  fileId = 511104, fallback = "blood",      name = "WoW Blood Boil",       nameTr = "WoW Kan Kabarcığı" },
	{ id = "blizz_raging",     group = "native_side", kind = "side",  fileId = 962497, fallback = "blade",      name = "WoW Raging Blow",      nameTr = "WoW Raging Blow" },
	{ id = "blizz_sword",      group = "native_side", kind = "side",  fileId = 449494, fallback = "dagger",     name = "WoW Sword & Board",    nameTr = "WoW Kılıç & Kalkan" },
	{ id = "blizz_nightfall",  group = "native_side", kind = "side",  fileId = 449492, fallback = "shadow",     name = "WoW Nightfall",        nameTr = "WoW Nightfall" },
	{ id = "blizz_molten",     group = "native_side", kind = "side",  fileId = 458741, fallback = "fire",       name = "WoW Molten Core",      nameTr = "WoW Molten Core" },
	{ id = "blizz_felfire",    group = "native_side", kind = "side",  fileId = 801268, fallback = "felfire",    name = "WoW Fel Core",         nameTr = "WoW Fel Alevi" },
	{ id = "blizz_holy",       group = "native_side", kind = "side",  fileId = 450933, fallback = "holy",       name = "WoW Surge of Light",   nameTr = "WoW Işık Dalgası" },
	{ id = "blizz_artofwar",   group = "native_side", kind = "side",  fileId = 450913, fallback = "holy",       name = "WoW Art of War",       nameTr = "WoW Savaş Sanatı" },
	{ id = "blizz_nature",     group = "native_side", kind = "side",  fileId = 450929, fallback = "nature",     name = "WoW Nature's Grace",   nameTr = "WoW Doğa Zarafeti" },
	{ id = "blizz_feral",      group = "native_side", kind = "side",  fileId = 510823, fallback = "feral",      name = "WoW Feral Clarity",    nameTr = "WoW Feral Pençe" },
	{ id = "blizz_whitetiger", group = "native_side", kind = "side",  fileId = 603339, fallback = "lightning",  name = "WoW White Tiger",      nameTr = "WoW Beyaz Kaplan" },
	{ id = "blizz_ember", group = "native_side", kind = "side", fileId = 449491, fallback = "fire", pair = "blizz_top_impact", name = "WoW Burning Edge", nameTr = "WoW Yanan Kenar" },
	{ id = "blizz_moon", group = "native_side", kind = "side", fileId = 450914, fallback = "solarlunar", pair = "blizz_top_stars", name = "WoW Crescent Moon", nameTr = "WoW Hilal" },
	{ id = "blizz_sun", group = "native_side", kind = "side", fileId = 450915, fallback = "solarlunar", pair = "blizz_top_handlight", name = "WoW Blazing Sun", nameTr = "WoW Güneş" },
	{ id = "blizz_crusader", group = "native_side", kind = "side", fileId = 450925, fallback = "holy", pair = "blizz_top_handlight", name = "WoW Golden Shield", nameTr = "WoW Altın Kalkan" },
	{ id = "blizz_doom", group = "native_side", kind = "side", fileId = 450932, fallback = "shadow", pair = "blizz_top_maw", name = "WoW Skull Mist", nameTr = "WoW Kurukafa Sisi" },
	{ id = "blizz_icecrack", group = "native_side", kind = "side", fileId = 458740, fallback = "frost", pair = "blizz_top_rime", name = "WoW Cracked Ice", nameTr = "WoW Kırık Buz" },
	{ id = "blizz_daybreak", group = "native_side", kind = "side", fileId = 459313, fallback = "holy", pair = "blizz_top_handlight", name = "WoW Daybreak", nameTr = "WoW Gün Doğumu" },
	{ id = "blizz_violet", group = "native_side", kind = "side", fileId = 592058, fallback = "shadow", pair = "blizz_top_backlash", name = "WoW Violet Edge", nameTr = "WoW Mor Işık" },
	{ id = "blizz_brew", group = "native_side", kind = "side", fileId = 623950, fallback = "nature", pair = "blizz_top_gale", name = "WoW Golden Brew", nameTr = "WoW Altın İçki" },
	{ id = "blizz_jade", group = "native_side", kind = "side", fileId = 623951, fallback = "nature", pair = "blizz_top_tide", name = "WoW Jade Mist", nameTr = "WoW Yeşim Sisi" },
	{ id = "blizz_stormvein", group = "native_side", kind = "side", fileId = 623952, fallback = "lightning", pair = "blizz_top_maelstrom", name = "WoW Storm Veins", nameTr = "WoW Fırtına Damarı" },
	{ id = "blizz_claws", group = "native_side", kind = "side", fileId = 774420, fallback = "feral", pair = "blizz_top_blood", name = "WoW Bloody Claws", nameTr = "WoW Kanlı Pençe" },
	{ id = "blizz_paw", group = "native_side", kind = "side", fileId = 1001511, fallback = "feral", pair = "blizz_top_maw", name = "WoW Spirit Paw", nameTr = "WoW Ruh Pençesi" },
	{ id = "blizz_runes", group = "native_side", kind = "side", fileId = 1027133, fallback = "arcane", pair = "blizz_top_circle", name = "WoW Arcane Runes", nameTr = "WoW Arcane Rünleri" },
	{ id = "blizz_arrows", group = "native_side", kind = "side", fileId = 1029139, fallback = "nature", pair = "blizz_top_arrows", name = "WoW Twin Arrows", nameTr = "WoW Çift Ok" },
	{ id = "blizz_flameblade", group = "native_side", kind = "side", fileId = 1030393, fallback = "blade", pair = "blizz_top_redstar", name = "WoW Flaming Sword", nameTr = "WoW Alevli Kılıç" },
	{ id = "blizz_demon", group = "native_side", kind = "side", fileId = 2888300, fallback = "shadow", pair = "blizz_top_runestone", name = "WoW Demonic Core", nameTr = "WoW Demonic Core" },
	{ id = "blizz_comet", group = "native_side", kind = "side", fileId = 4699056, fallback = "arcane", pair = "blizz_top_redstar", name = "WoW Rainbow Comet", nameTr = "WoW Gökkuşağı" },
	{ id = "blizz_phoenix", group = "native_side", kind = "side", mid = 0.15, fileId = 6160021, fallback = "fire", pair = "blizz_top_circle", name = "WoW Phoenix Runes", nameTr = "WoW Anka Rünleri" },
	{ id = "blizz_voidrift", group = "native_side", kind = "side", fileId = 656728, fallback = "shadow", pair = "blizz_top_void", name = "WoW Void Rift", nameTr = "WoW Hiçlik Yarığı" },
	{ id = "blizz_felarc", group = "native_side", kind = "side", fileId = 801267, fallback = "felfire", pair = "blizz_top_feltop", name = "WoW Fel Edge", nameTr = "WoW Fel Işığı" },
	-- 25 Authentic Organic In-Game Blizzard Top / Bottom Arches (256x128 / 512x256)
	{ id = "blizz_top_rime",        group = "native_top",  kind = "crown", fileId = 450930, fallback = "crown_frost",     name = "WoW Rime (Frost)",    nameTr = "WoW Buz Kırağısı" },
	{ id = "blizz_top_brainfreeze", group = "native_top",  kind = "crown", fileId = 449488, fallback = "crown_frostfire", name = "WoW Brain Freeze",    nameTr = "WoW Brain Freeze" },
	{ id = "blizz_top_impact",      group = "native_top",  kind = "crown", fileId = 457658, fallback = "crown_fire",      name = "WoW Impact (Fire)",   nameTr = "WoW Ateş Darbesi" },
	{ id = "blizz_top_lockload",    group = "native_top",  kind = "crown", fileId = 450926, fallback = "crown_fire",      name = "WoW Lock and Load",   nameTr = "WoW Lock & Load" },
	{ id = "blizz_top_backlash",    group = "native_top",  kind = "crown", fileId = 460830, fallback = "crown_void",      name = "WoW Backlash",        nameTr = "WoW Backlash" },
	{ id = "blizz_top_feltop",      group = "native_top",  kind = "crown", fileId = 801266, fallback = "crown_nature",    name = "WoW Fel Burst",       nameTr = "WoW Fel Patlama" },
	{ id = "blizz_top_maelstrom",   group = "native_top",  kind = "crown", fileId = 450927, fallback = "crown_storm",     name = "WoW Maelstrom",       nameTr = "WoW Maelstrom" },
	{ id = "blizz_top_serendipity", group = "native_top",  kind = "crown", fileId = 469752, fallback = "crown_holy",      name = "WoW Serendipity",     nameTr = "WoW Serendipity" },
	{ id = "blizz_top_handlight",   group = "native_top",  kind = "crown", fileId = 459314, fallback = "crown_holy",      name = "WoW Hand of Light",   nameTr = "WoW Işık Eli" },
	{ id = "blizz_top_predatory",   group = "native_top",  kind = "crown", fileId = 898423, fallback = "crown_nature",    name = "WoW Predatory",       nameTr = "WoW Yırtıcı Hız" },
	{ id = "blizz_top_stars",       group = "native_top",  kind = "crown", fileId = 463452, fallback = "crown_arcane",    name = "WoW Shooting Stars",  nameTr = "WoW Yıldız Kayması" },
	{ id = "blizz_top_marksman",    group = "native_top",  kind = "crown", fileId = 450928, fallback = "crown_execute",   name = "WoW Marksman",        nameTr = "WoW Nişancı" },
	{ id = "blizz_top_berserk",     group = "native_top",  kind = "crown", fileId = 510822, fallback = "crown_execute",   name = "WoW Berserk",         nameTr = "WoW Berserk" },
	{ id = "blizz_top_generic",     group = "native_top",  kind = "crown", fileId = 450923, fallback = "crown_arcane",    name = "WoW Arcane Arch",     nameTr = "WoW Arcane Kemeri" },
	{ id = "blizz_top_blood", group = "native_top", kind = "crown", fileId = 449487, fallback = "crown_dragon", pair = "blizz_blood", name = "WoW Blood Surge", nameTr = "WoW Blood Surge" },
	{ id = "blizz_top_arrows", group = "native_top", kind = "crown", fileId = 450916, fallback = "crown_execute", pair = "blizz_arrows", name = "WoW Crossed Arrows", nameTr = "WoW Çapraz Oklar" },
	{ id = "blizz_top_bolt", group = "native_top", kind = "crown", fileId = 450931, fallback = "crown_storm", pair = "blizz_stormvein", name = "WoW Thunderbolt", nameTr = "WoW Yıldırım" },
	{ id = "blizz_top_maw", group = "native_top", kind = "crown", fileId = 461878, fallback = "crown_void", pair = "blizz_doom", name = "WoW Dark Maw", nameTr = "WoW Karanlık Çene" },
	{ id = "blizz_top_stones", group = "native_top", kind = "crown", fileId = 467696, fallback = "crown_storm", pair = "blizz_whitetiger", name = "WoW Charged Stones", nameTr = "WoW Yüklü Taşlar" },
	{ id = "blizz_top_runestone", group = "native_top", kind = "crown", fileId = 511105, fallback = "crown_fire", pair = "blizz_demon", name = "WoW Blood Runes", nameTr = "WoW Kan Rünleri" },
	{ id = "blizz_top_gale", group = "native_top", kind = "crown", fileId = 627610, fallback = "crown_holy", pair = "blizz_brew", name = "WoW White Gale", nameTr = "WoW Beyaz Rüzgar" },
	{ id = "blizz_top_tide", group = "native_top", kind = "crown", fileId = 2851788, fallback = "crown_frost", pair = "blizz_jade", name = "WoW High Tide", nameTr = "WoW Gelgit" },
	{ id = "blizz_top_redstar", group = "native_top", kind = "crown", fileId = 4699057, fallback = "crown_fire", pair = "blizz_flameblade", name = "WoW Red Star", nameTr = "WoW Kızıl Yıldız" },
	{ id = "blizz_top_circle", group = "native_top", kind = "crown", fileId = 6160020, fallback = "crown_arcane", pair = "blizz_runes", name = "WoW Arcane Circle", nameTr = "WoW Arcane Çemberi" },
	{ id = "blizz_top_void", group = "native_top", kind = "crown", fileId = 627609, fallback = "crown_void", pair = "blizz_voidrift", name = "WoW Void Flare", nameTr = "WoW Hiçlik Işığı" },
	-- 25 of the game's extra button frames (256x128), for the buff's own icon
	{ id = "icon_light", group = "icon", kind = "crown", icon = true, era = true, fileId = 629198, pair = "blizz_holy", name = "Icon: Holy Light", nameTr = "İkon: Kutsal Işık" },
	{ id = "icon_fire", group = "icon", kind = "crown", icon = true, fileId = 4880073, fallback = "crown_fire", pair = "blizz_fire", name = "Icon: Fire", nameTr = "İkon: Ateş" },
	{ id = "icon_water", group = "icon", kind = "crown", icon = true, fileId = 4880074, fallback = "crown_frost", pair = "blizz_frost", name = "Icon: Water", nameTr = "İkon: Su" },
	{ id = "icon_air", group = "icon", kind = "crown", icon = true, fileId = 4880072, fallback = "crown_holy", pair = "blizz_whitetiger", name = "Icon: Air", nameTr = "İkon: Hava" },
	{ id = "icon_storm", group = "icon", kind = "crown", icon = true, fileId = 4861473, fallback = "crown_storm", pair = "blizz_stormvein", name = "Icon: Blue Storm", nameTr = "İkon: Mavi Fırtına" },
	{ id = "icon_stormviolet", group = "icon", kind = "crown", icon = true, fileId = 4861474, fallback = "crown_storm", pair = "blizz_violet", name = "Icon: Violet Storm", nameTr = "İkon: Mor Fırtına" },
	{ id = "icon_stormgold", group = "icon", kind = "crown", icon = true, fileId = 4861476, fallback = "crown_storm", pair = "blizz_daybreak", name = "Icon: Golden Storm", nameTr = "İkon: Altın Fırtına" },
	{ id = "icon_fel", group = "icon", kind = "crown", icon = true, era = true, fileId = 1466424, pair = "blizz_felfire", name = "Icon: Fel", nameTr = "İkon: Fel" },
	{ id = "icon_emerald", group = "icon", kind = "crown", icon = true, era = true, fileId = 629203, pair = "blizz_nature", name = "Icon: Emerald Dream", nameTr = "İkon: Zümrüt Rüya" },
	{ id = "icon_twilight", group = "icon", kind = "crown", icon = true, era = true, fileId = 629202, pair = "blizz_nightfall", name = "Icon: Twilight", nameTr = "İkon: Alacakaranlık" },
	{ id = "icon_soul", group = "icon", kind = "crown", icon = true, era = true, fileId = 796702, pair = "blizz_nightfall", name = "Icon: Spirits", nameTr = "İkon: Ruhlar" },
	{ id = "icon_soulcage", group = "icon", kind = "crown", icon = true, era = true, fileId = 1589183, pair = "blizz_doom", name = "Icon: Soul Cage", nameTr = "İkon: Ruh Kafesi" },
	{ id = "icon_crystal", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016656, pair = "blizz_icecrack", name = "Icon: Mage Crystal", nameTr = "İkon: Büyücü Kristali" },
	{ id = "icon_target", group = "icon", kind = "crown", icon = true, era = true, fileId = 667434, pair = "blizz_sudden", name = "Icon: Target Lock", nameTr = "İkon: Hedef" },
	{ id = "icon_stars", group = "icon", kind = "crown", icon = true, era = true, fileId = 629480, pair = "blizz_daybreak", name = "Icon: Stars", nameTr = "İkon: Yıldızlar" },
	{ id = "icon_gears", group = "icon", kind = "crown", icon = true, era = true, fileId = 774879, pair = "blizz_stormvein", name = "Icon: Gears", nameTr = "İkon: Dişliler" },
	{ id = "icon_alliance", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016652, pair = "blizz_crusader", name = "Icon: Alliance", nameTr = "İkon: Alliance" },
	{ id = "icon_horde", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016653, pair = "blizz_raging", name = "Icon: Horde", nameTr = "İkon: Horde" },
	{ id = "icon_blades", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016659, pair = "blizz_flameblade", name = "Icon: Blades", nameTr = "İkon: Bıçaklar" },
	{ id = "icon_treasure", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016658, pair = "blizz_sun", name = "Icon: Treasure", nameTr = "İkon: Hazine" },
	{ id = "icon_keg", group = "icon", kind = "crown", icon = true, era = true, fileId = 629738, pair = "blizz_brew", name = "Icon: Brew Keg", nameTr = "İkon: Bira Fıçısı" },
	{ id = "icon_web", group = "icon", kind = "crown", icon = true, fileId = 5907243, fallback = "crown_void", pair = "blizz_paw", name = "Icon: Spider Web", nameTr = "İkon: Örümcek Ağı" },
	{ id = "icon_hearth", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016654, pair = "blizz_moon", name = "Icon: Hearthstone", nameTr = "İkon: Hearthstone" },
	{ id = "icon_armory", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016651, pair = "blizz_sun", name = "Icon: Golden Burst", nameTr = "İkon: Altın Patlama" },
	{ id = "icon_wolves", group = "icon", kind = "crown", icon = true, era = true, fileId = 1016655, pair = "blizz_ember", name = "Icon: Wolf Heads", nameTr = "İkon: Kurt Başları" },
	-- 13 Custom Spell Forever Vertical Side Arcs
	{ id = "frost",           group = "custom_side", kind = "side",  name = "Frost Shards",     nameTr = "Buz Kristali" },
	{ id = "fire",            group = "custom_side", kind = "side",  name = "Fire Plumes",      nameTr = "Ateş Alevi" },
	{ id = "arcane",          group = "custom_side", kind = "side",  name = "Arcane Runes",     nameTr = "Arcane Rün" },
	{ id = "blade",           group = "custom_side", kind = "side",  name = "Overpower Blade",  nameTr = "Overpower Kılıcı" },
	{ id = "blood",           group = "custom_side", kind = "side",  name = "Fury Blood",       nameTr = "Fury Kan Yayı" },
	{ id = "dagger",          group = "custom_side", kind = "side",  name = "Venom Daggers",    nameTr = "Zehirli Hançer" },
	{ id = "shadow",          group = "custom_side", kind = "side",  name = "Shadow Tendrils",  nameTr = "Gölge Dalgası" },
	{ id = "felfire",         group = "custom_side", kind = "side",  name = "Fel Fire",         nameTr = "Fel Alevi" },
	{ id = "holy",            group = "custom_side", kind = "side",  name = "Holy Wings",       nameTr = "Kutsal Kanat" },
	{ id = "nature",          group = "custom_side", kind = "side",  name = "Nature Wind",      nameTr = "Doğa Rüzgarı" },
	{ id = "feral",           group = "custom_side", kind = "side",  name = "Feral Claws",      nameTr = "Feral Pençe" },
	{ id = "solarlunar",      group = "custom_side", kind = "side",  name = "Eclipse Celestial",nameTr = "Eclipse Ay/Güneş" },
	{ id = "lightning",       group = "custom_side", kind = "side",  name = "Storm Lightning",  nameTr = "Fırtına Şimşeği" },
	-- 10 Custom Spell Forever Creative Top/Bottom VFX
	{ id = "crown_frost",     group = "custom_top",  kind = "crown", name = "Glacial Shatter",  nameTr = "Buz Yıldız Patlaması" },
	{ id = "crown_fire",      group = "custom_top",  kind = "crown", name = "Phoenix Wings",    nameTr = "Anka Ateş Kanatları" },
	{ id = "crown_arcane",    group = "custom_top",  kind = "crown", name = "Dalaran Astrolabe",nameTr = "Dalaran Usturlabı" },
	{ id = "crown_frostfire", group = "custom_top",  kind = "crown", name = "Frostfire Vortex", nameTr = "Frostfire Girdabı" },
	{ id = "crown_execute",   group = "custom_top",  kind = "crown", name = "Crimson Reaper",   nameTr = "Kızıl Biçici Kılıç" },
	{ id = "crown_holy",      group = "custom_top",  kind = "crown", name = "Seraphim Halo",    nameTr = "Serafim Işık Halesi" },
	{ id = "crown_nature",    group = "custom_top",  kind = "crown", name = "Emerald Antlers",  nameTr = "Zümrüt Ruh Rüzgarı" },
	{ id = "crown_void",      group = "custom_top",  kind = "crown", name = "Cosmic Void Eye",  nameTr = "Kozmik Void Gözü" },
	{ id = "crown_storm",     group = "custom_top",  kind = "crown", name = "Maelstrom Arc",    nameTr = "Fırtına Şimşek Yayı" },
	{ id = "crown_dragon",    group = "custom_top",  kind = "crown", name = "Dragon Horns",     nameTr = "Ejderha Boynuzu" },
}

ns.ART_BY_ID = {}
for _, st in ipairs(ns.ART_STYLES) do ns.ART_BY_ID[st.id] = st end
-- The charges of a buff that asks for nothing, as the game counts a paladin's Holy Power: a row of small runes, one lit for each
-- charge (ns.newRuneRow). A counter, so that nobody takes it for a proc. It is no picture to choose for other buffs.
ns.ART_BY_ID.holy_runes = { id = "holy_runes", kind = "crown", row = true, fallback = "crown_holy", pair = "blizz_phoenix", name = "Runes of Light", nameTr = "Işık Rünleri" }

-- WoW Forever and Retail. Classic Era (1.15) has C_Secrets too by now, but neither these pictures nor the amount of a shield.
function ns.hasNativeBlizzOverlays()
	local build = GetBuildInfo and select(4, GetBuildInfo())
	if type(build) == "number" and build < 16000 then return false end
	return (C_Secrets and C_Secrets.GetSpellAuraSecrecy ~= nil) or false
end

-- Whether this client has the picture itself, not only its stand-in
function ns.hasArt(st)
	if st.row then
		local info = _G.C_Texture and _G.C_Texture.GetAtlasInfo
		return ns.hasNativeBlizzOverlays() and info ~= nil and info("uf-holypower-rune1") ~= nil
	end
	return st.fileId == nil or st.era == true or ns.hasNativeBlizzOverlays()
end

-- A frame with the buff's own icon in it: only at the top and the bottom, and never turned upside down. A row of runes has a
-- place of its own like them; for that one the second answer is true.
function ns.isIconFrame(artId, side)
	local st = ns.ART_BY_ID[artId]
	local own = st ~= nil and (st.icon or st.row) == true and (side == "TOP" or side == "BOTTOM") and ns.hasArt(st)
	return own, own and st.row == true
end

function ns.isRuneRow(artId, side) return select(2, ns.isIconFrame(artId, side)) end

-- The row of runes in the middle of `parent`. `row.bar` holds the charges; a mask as long as its fill lets the lit runes be seen,
-- so the game can fill it where it does not tell us how many there are. The first one is always lit: the buff is there.
-- (The game knows the pictures without the "-2x" their names have in its files.)
-- Sizes: width and height of the dark and the lit one where a place is 25 wide.
local RUNES = { { 18, 18, 23, 23 }, { 20, 16, 24, 22 }, { 17, 15, 23, 21 }, { 15, 16, 21, 22 }, { 18, 16, 22, 23 } }
local RUNE_PLACE = 0.118 -- (of the frame's width)
ns.RUNE_ROW = { w = 152, h = 36 } -- its box in Edit Mode, at 100%
function ns.newRuneRow(parent)
	local row = CreateFrame("Frame", nil, parent)
	row:EnableMouse(false)
	row:SetAllPoints(parent)
	row:SetFrameLevel(parent:GetFrameLevel() + 6)
	local bar = CreateFrame("StatusBar", nil, row)
	bar:EnableMouse(false)
	bar:SetPoint("CENTER", row, "CENTER", 0, 0)
	bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
	bar:SetStatusBarColor(1, 1, 1, 0)
	local mask = row:CreateMaskTexture()
	mask:SetTexture("Interface\\Buttons\\WHITE8X8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(bar:GetStatusBarTexture())
	row.bar, row.dark, row.lit = bar, {}, {}
	for i = 1, #RUNES do
		local dark, lit = row:CreateTexture(nil, "ARTWORK"), row:CreateTexture(nil, "OVERLAY")
		dark:SetAtlas("uf-holypower-rune" .. i, false)
		lit:SetAtlas("uf-holypower-rune" .. i .. "-active", false)
		if i > 1 then lit:AddMaskTexture(mask) end
		row.dark[i], row.lit[i] = dark, lit
	end
	return row
end

-- `width`: how wide the frame is drawn. `most`: how many charges there can be (Returns it, as the bar has it.)
function ns.placeRuneRow(row, width, most)
	most = math.max(2, most or 0)
	local n, place = math.min(#RUNES, most), width * RUNE_PLACE
	for i, size in ipairs(RUNES) do
		for k, tex in ipairs({ row.dark[i], row.lit[i] }) do
			tex:ClearAllPoints()
			tex:SetPoint("CENTER", row, "CENTER", (i - (n + 1) / 2) * place, 0)
			tex:SetSize(size[k * 2 - 1] * place / 25, size[k * 2] * place / 25)
			tex:SetShown(i <= n)
		end
	end
	row.bar:SetSize(n * place, place * 1.4)
	return most
end

-- Where the icon sits in those frames (the same place in all of them). `width`: how wide the frame is drawn.
function ns.placeBuffIcon(icon, frame, width)
	local k = width / 256
	icon:ClearAllPoints()
	icon:SetPoint("CENTER", frame, "CENTER", 1.5 * k, -1.5 * k)
	icon:SetSize(49 * k, 49 * k)
	if icon.SetTexCoord then icon:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
end

-- Such a frame is behind the game's own buttons and icons, so its edge and its flames never cover them
ns.ICON_FRAME_STRATA = "BACKGROUND"

-- The countdown in such an icon: its size for the frame's width, bigger or smaller with the player's countdown size
function ns.iconTimeSize(settings, width)
	local size = math.max(14, math.min(40, tonumber(settings.timerSize) or 22))
	return math.max(6, math.floor(width * 49 / 256 * math.min(0.72, 0.56 * size / 22) + 0.5))
end

-- The game's own cooldown shadow over such an icon, which grows as the time runs out. Our number is over it, so it shows none.
function ns.newIconSwipe(parent)
	local cd = CreateFrame("Cooldown", nil, parent, "CooldownFrameTemplate")
	cd:EnableMouse(false)
	cd:SetFrameLevel(parent:GetFrameLevel() + 2)
	cd:SetDrawBling(false)
	cd:SetDrawEdge(true)
	cd:SetReverse(true)
	cd:SetHideCountdownNumbers(true)
	cd:SetSwipeColor(0, 0, 0, 0.62)
	cd.noCooldownCount = true -- (nor do the addons that write numbers on cooldowns)
	return cd
end

function ns.placeIconSwipe(cd, frame, width)
	local k = width / 256
	cd:ClearAllPoints()
	cd:SetPoint("CENTER", frame, "CENTER", 1.5 * k, -1.5 * k)
	cd:SetSize(45 * k, 45 * k) -- (inside the frame's inner edge)
end

-- "Press it again now", for a buff you keep up (rule.pressAgain: so many seconds before its end). The frame of its icon lights
-- up with the ring the game has around a button that is ready. For the game's aura buttons, whose time addons cannot read in a
-- fight, `bar` holds the time and a mask on the end of its fill uncovers the light: the bar is so long that the end
-- crosses the frame, from the top down, in CALL_SWEEP seconds.
local CALL_SWEEP = 0.6
function ns.newCall(parent, timed)
	local call = CreateFrame("Frame", nil, parent)
	call:EnableMouse(false)
	call:SetAllPoints(parent)
	call:SetFrameLevel(parent:GetFrameLevel() + 4) -- (over the cooldown shadow, under the number)
	call.light = call:CreateTexture(nil, "ARTWORK")
	call.light:SetAllPoints(call)
	call.light:SetBlendMode("ADD")
	call.ring = call:CreateTexture(nil, "OVERLAY")
	local atlas, info = ns.GLOW_ASSETS.procLoopAtlas, _G.C_Texture and _G.C_Texture.GetAtlasInfo
	if atlas and info and info(atlas) then
		call.ring:SetAtlas(atlas, false)
		ns.Glow.addFlipBook(call.ring, 6, 5, 30, 1.0)
	else
		call.ring:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		call.ring:SetBlendMode("ADD")
		call.wide = 1.3
	end
	if timed then
		call.bar = CreateFrame("StatusBar", nil, call)
		call.bar:EnableMouse(false)
		call.bar:SetOrientation("VERTICAL")
		call.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
		call.bar:SetStatusBarColor(1, 1, 1, 0)
		call.bar:SetMinMaxValues(0, 1)
		call.bar:SetValue(1) -- (dark until the game fills it)
		call.mask = call:CreateMaskTexture()
		call.mask:SetTexture("Interface\\Buttons\\WHITE8X8", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		call.mask:SetPoint("BOTTOM", call.bar:GetStatusBarTexture(), "TOP", 0, 0)
		call.light:AddMaskTexture(call.mask)
		call.ring:AddMaskTexture(call.mask)
	end
	local ok, beat = pcall(call.light.CreateAnimationGroup, call.light)
	if ok and beat then
		pcall(function()
			beat:SetLooping("BOUNCE")
			local a = beat:CreateAnimation("Alpha")
			a:SetFromAlpha(0.25)
			a:SetToAlpha(1)
			a:SetDuration(0.45)
			a:SetSmoothing("IN_OUT")
			beat:Play()
		end)
	end
	return call
end

-- `seconds` before its end, for a buff that lasts `lasts`. `w`, `h`: the size its frame is drawn in, `path`: its picture.
function ns.placeCall(call, path, w, h, seconds, lasts)
	call.light:SetTexture(path)
	local k = w / 256
	call.ring:ClearAllPoints()
	call.ring:SetPoint("CENTER", call, "CENTER", 1.5 * k, -1.5 * k)
	call.ring:SetSize(49 * k * (call.wide or 1) * 1.5, 49 * k * (call.wide or 1) * 1.5)
	if call.bar then
		local second = h / CALL_SWEEP
		call.bar:ClearAllPoints()
		call.bar:SetSize(w, lasts * second)
		call.bar:SetPoint("BOTTOM", call, "BOTTOM", 0, -(seconds - CALL_SWEEP / 2) * second)
		call.mask:SetSize(w * 1.5, (seconds + CALL_SWEEP) * second + h)
	end
end

-- How a frame with an icon goes when its buff is over. `v`: { frame, tex, icon, w, h, upright }, `p`: 0 to 1.
-- The picture fades with `frame`; what is added to it is on `v.fx`, which does not.
local function sizeEnd(v, scale, y)
	v.tex:ClearAllPoints()
	v.tex:SetPoint("CENTER", v.frame, "CENTER", 0, y or 0)
	v.tex:SetSize(math.max(1, v.w * scale), math.max(1, v.h * scale))
	ns.placeBuffIcon(v.icon, v.tex, math.max(1, v.w * scale))
	v.changed = true
end

local function extraEnd(v)
	local fx = v.fx
	if not fx then
		fx = CreateFrame("Frame", nil, v.frame)
		fx:EnableMouse(false)
		fx:SetAllPoints(v.frame)
		fx:SetFrameLevel(v.frame:GetFrameLevel() + 12)
		if fx.SetIgnoreParentAlpha then fx:SetIgnoreParentAlpha(true) end
		fx.star = fx:CreateTexture(nil, "OVERLAY")
		fx.star:SetTexture("Interface\\Cooldown\\star4") -- the light at the end of the game's own cooldowns
		fx.star:SetBlendMode("ADD")
		fx.light = fx:CreateTexture(nil, "ARTWORK")
		fx.light:SetBlendMode("ADD")
		v.fx = fx
	end
	fx:Show()
	return fx
end

ns.END_EFFECTS = {
	{ id = "star", nameTr = "Yıldız parıltısı", name = "Star", time = 0.7, draw = function(v, p)
		local fx, k = extraEnd(v), v.w / 256
		fx.light:Hide()
		fx.star:Show()
		fx.star:ClearAllPoints()
		fx.star:SetPoint("CENTER", v.frame, "CENTER", 1.5 * k, -1.5 * k)
		local size = 49 * k * (1.4 + 1.8 * p)
		fx.star:SetSize(size, size)
		fx.star:SetRotation(p * 2)
		fx:SetAlpha(math.sin(math.pi * math.min(1, p * 1.15)))
		v.frame:SetAlpha(math.max(0, 1 - p * 1.4))
	end },
	{ id = "burst", nameTr = "Parlayıp dağılma", name = "Burst", time = 0.6, draw = function(v, p)
		local fx = extraEnd(v)
		fx.star:Hide()
		fx.light:Show()
		fx.light:SetTexture(v.tex:GetTexture())
		fx.light:ClearAllPoints()
		fx.light:SetPoint("CENTER", v.frame, "CENTER", 0, 0)
		fx.light:SetSize(v.w * (1 + 0.45 * p), v.h * (1 + 0.45 * p))
		fx:SetAlpha(1 - p)
		v.frame:SetAlpha(math.max(0, 1 - p * 1.8))
	end },
	{ id = "shrink", nameTr = "İçine çekilme", name = "Shrink", time = 0.4, draw = function(v, p)
		sizeEnd(v, 1 - 0.9 * p * p)
		v.frame:SetAlpha(1 - p * p)
	end },
	{ id = "drop", nameTr = "Sönüp düşme", name = "Go out and drop", time = 0.7, draw = function(v, p)
		sizeEnd(v, 1, -0.30 * v.h * p * p)
		for _, tex in ipairs({ v.tex, v.icon }) do
			if tex.SetDesaturated then tex:SetDesaturated(true) end
		end
		v.frame:SetAlpha(1 - p)
	end },
	{ id = "fade", nameTr = "Yumuşak kaybolma", name = "Soft fade", time = 0.3, draw = function(v, p) v.frame:SetAlpha(1 - p) end },
}

-- The picture `t` seconds after its buff was over; false when nothing of it is left. A glow without an icon only fades.
function ns.drawEnd(v, t, id)
	local fade = ns.END_EFFECTS[#ns.END_EFFECTS]
	local effect = v.upright and ns.END_EFFECTS[1] or fade
	for _, e in ipairs(ns.END_EFFECTS) do
		if v.upright and e.id == id then effect = e end
	end
	local p = t / effect.time
	if p >= 1 then return false end
	effect.draw(v, math.max(0, p))
	return true
end

-- As it was before
function ns.clearEnd(v)
	v.frame:SetAlpha(1)
	if v.fx then v.fx:Hide() end
	if v.changed then
		v.changed = nil
		v.tex:ClearAllPoints()
		v.tex:SetAllPoints(v.frame)
		ns.placeBuffIcon(v.icon, v.frame, v.w)
		for _, tex in ipairs({ v.tex, v.icon }) do
			if tex.SetDesaturated then tex:SetDesaturated(false) end
		end
	end
end

ns.CROWN_FOR_ART = {
	-- Native Blizzard side -> native Blizzard top
	blizz_frost      = "blizz_top_rime",
	blizz_fire       = "blizz_top_impact",
	blizz_arcane     = "blizz_top_stars",
	blizz_clearcast  = "blizz_top_generic",
	blizz_sudden     = "blizz_top_berserk",
	blizz_blood      = "blizz_top_blood",
	blizz_raging     = "blizz_top_impact",
	blizz_sword      = "blizz_top_handlight",
	blizz_nightfall  = "blizz_top_backlash",
	blizz_molten     = "blizz_top_lockload",
	blizz_felfire    = "blizz_top_feltop",
	blizz_holy       = "blizz_top_serendipity",
	blizz_artofwar   = "blizz_top_handlight",
	blizz_nature     = "blizz_top_predatory",
	blizz_feral      = "blizz_top_predatory",
	blizz_whitetiger = "blizz_top_maelstrom",
	-- Custom side -> custom top
	frost       = "crown_frost",
	fire        = "crown_fire",
	felfire     = "crown_fire",
	arcane      = "crown_arcane",
	shadow      = "crown_void",
	solarlunar  = "crown_arcane",
	frostfire   = "crown_frostfire",
	crown       = "crown_frostfire",
	lightning   = "crown_storm",
	execute     = "crown_execute",
	blade       = "crown_execute",
	blood       = "crown_dragon",
	dagger      = "crown_execute",
	holy        = "crown_holy",
	nature      = "crown_nature",
	feral       = "crown_nature",
}

ns.SIDE_FOR_CROWN = {
	-- Native Blizzard top -> native Blizzard side
	blizz_top_rime        = "blizz_frost",
	blizz_top_brainfreeze = "blizz_frost",
	blizz_top_impact      = "blizz_fire",
	blizz_top_lockload    = "blizz_molten",
	blizz_top_backlash    = "blizz_nightfall",
	blizz_top_feltop      = "blizz_felfire",
	blizz_top_maelstrom   = "blizz_whitetiger",
	blizz_top_serendipity = "blizz_holy",
	blizz_top_handlight   = "blizz_artofwar",
	blizz_top_predatory   = "blizz_nature",
	blizz_top_stars       = "blizz_arcane",
	blizz_top_marksman    = "blizz_nature",
	blizz_top_berserk     = "blizz_sudden",
	blizz_top_generic     = "blizz_clearcast",
	-- Custom top -> custom side
	crown_frost     = "frost",
	crown_fire      = "fire",
	crown_arcane    = "arcane",
	crown_frostfire = "frost",
	frostfire       = "frost",
	crown           = "arcane",
	crown_execute   = "blade",
	execute         = "blade",
	crown_holy      = "holy",
	crown_nature    = "nature",
	crown_void      = "shadow",
	crown_storm     = "lightning",
	crown_dragon    = "blood",
}

ns.SIDE_FOR_CROWN.holy_runes = ns.ART_BY_ID.holy_runes.pair
for _, st in ipairs(ns.ART_STYLES) do
	if st.pair then
		local map = (st.kind == "crown") and ns.SIDE_FOR_CROWN or ns.CROWN_FOR_ART
		map[st.id] = st.pair
	end
end

-- Resolves an art ID + slot side ("LEFT"|"RIGHT"|"TOP"|"BOTTOM") into either a native Blizzard
-- numeric FileDataID (on WoW Forever 1.60 / Retail) or a local .tga path (Custom VFX / Classic Era fallback).
function ns.resolveArtTexture(artId, side)
	local key = artId or "blizz_arcane"
	local st = ns.ART_BY_ID[key]
	if side == "TOP" or side == "BOTTOM" then
		if not st or st.kind ~= "crown" then
			key = ns.CROWN_FOR_ART[key] or "blizz_top_brainfreeze"
			st = ns.ART_BY_ID[key]
		end
	elseif side == "LEFT" or side == "RIGHT" then
		if st and st.kind == "crown" then
			key = ns.SIDE_FOR_CROWN[key] or "blizz_arcane"
			st = ns.ART_BY_ID[key]
		end
	end
	if st and (st.fileId or st.row) then
		if ns.hasArt(st) then return st.fileId end -- (none for the runes: they are no file)
		return ns.TEX[st.fallback] or ns.TEX.arcane
	end
	return ns.TEX[key] or ns.TEX.arcane
end

-- The left and the right edge of a bar's picture: turned round for the right side. One that is not in the middle of its
-- file (`mid`: how far off, as a share of its width) is moved there.
function ns.sideCoords(artId, side)
	local st = ns.ART_BY_ID[artId]
	local off = st and st.mid and ns.hasArt(st) and st.mid or 0
	if side == "RIGHT" then return 1 + off, off end
	return off, 1 + off
end

-- 1-Click Talent / Spec Visual Sets for ALL 9 classes (28 builds, and one set for the whole class: `both`, its side picture is for the main proc of every build):
-- Each build defines its own authentic overlay arts, signature 3-color multi-proc palette (color, color2, color3)
-- so 2-3 simultaneous procs never clash, AND a build-tailored zero-bleed action bar glow style!
ns.SPEC_SETS = {
	MAGE = {
		{ id = "frost",     name = "Frost Set",     nameTr = "Frost Set",     side = "blizz_frost",      sideAlt = "blizz_clearcast",  crown = "blizz_top_rime",        crownAlt = "blizz_top_brainfreeze", glowStyle = "ants",     color = { 0.24, 0.88, 1.00 }, color2 = { 1.00, 0.82, 0.24 }, color3 = { 0.78, 0.46, 1.00 }, cursor = "rune_ring" },
		{ id = "fire",      name = "Fire Set",      nameTr = "Fire Set",      side = "blizz_fire",       sideAlt = "blizz_molten",     crown = "blizz_top_impact",      crownAlt = "blizz_top_lockload",    glowStyle = "ants",     color = { 1.00, 0.44, 0.12 }, color2 = { 1.00, 0.80, 0.20 }, color3 = { 1.00, 0.22, 0.30 }, cursor = "crescent" },
		{ id = "arcane",    name = "Arcane Set",    nameTr = "Arcane Set",    side = "blizz_arcane",     sideAlt = "blizz_runes",      crown = "blizz_top_stars",       crownAlt = "blizz_top_void",        glowStyle = "sparkle",  color = { 0.78, 0.42, 1.00 }, color2 = { 0.36, 0.86, 1.00 }, color3 = { 1.00, 0.84, 0.36 }, cursor = "rune_ring" },
		{ id = "frostfire", builds = { fire = true, frost = true }, name = "Frostfire Set", nameTr = "Frostfire Set", side = "blizz_fire",       sideAlt = "blizz_frost",      crown = "blizz_top_brainfreeze", crownAlt = "blizz_top_impact",      glowStyle = "ants",     color = { 0.34, 0.90, 1.00 }, color2 = { 1.00, 0.46, 0.14 }, color3 = { 0.84, 0.44, 1.00 }, cursor = "crescent" },
		{ id = "runes", both = true, name = "Rune Set", nameTr = "Rün Seti", side = "blizz_runes", sideAlt = "blizz_comet", crown = "blizz_top_circle", crownAlt = "blizz_top_tide", glowStyle = "sparkle", color = { 0.92, 0.52, 1.00 }, color2 = { 0.36, 0.90, 1.00 }, color3 = { 1.00, 0.84, 0.36 }, cursor = "rune_ring" },
	},
	WARRIOR = {
		{ id = "arms",      name = "Arms Set",      nameTr = "Arms Set",      side = "blizz_raging",     sideAlt = "blizz_sudden",     crown = "blizz_top_berserk",     crownAlt = "blizz_top_impact",      glowStyle = "brackets", color = { 1.00, 0.76, 0.20 }, color2 = { 1.00, 0.30, 0.18 }, color3 = { 0.98, 0.16, 0.26 }, cursor = "reticle" },
		{ id = "fury",      name = "Fury Set",      nameTr = "Fury Set",      side = "blizz_blood",      sideAlt = "blizz_sudden",     crown = "blizz_top_impact",      crownAlt = "blizz_top_berserk",     glowStyle = "ants",     color = { 1.00, 0.22, 0.18 }, color2 = { 1.00, 0.74, 0.18 }, color3 = { 1.00, 0.48, 0.14 }, cursor = "crescent" },
		{ id = "prot",      name = "Prot Set",      nameTr = "Prot Set",      side = "blizz_sword",      sideAlt = "blizz_raging",     crown = "blizz_top_handlight",   crownAlt = "blizz_top_berserk",     glowStyle = "pulse",    color = { 0.96, 0.82, 0.34 }, color2 = { 0.38, 0.84, 1.00 }, color3 = { 1.00, 0.56, 0.20 }, cursor = "reticle" },
		{ id = "blood", both = true, name = "Blood Set", nameTr = "Kan Seti", side = "blizz_claws", sideAlt = "blizz_flameblade", crown = "blizz_top_blood", crownAlt = "blizz_top_runestone", glowStyle = "ants", color = { 1.00, 0.24, 0.16 }, color2 = { 1.00, 0.84, 0.34 }, color3 = { 1.00, 0.56, 0.22 }, cursor = "reticle" },
	},
	ROGUE = {
		{ id = "assassination", name = "Venom Set", nameTr = "Zehir Set",     side = "blizz_sudden",     sideAlt = "blizz_felfire",    crown = "blizz_top_berserk",     crownAlt = "blizz_top_feltop",      glowStyle = "pixel",    color = { 0.54, 0.96, 0.24 }, color2 = { 1.00, 0.86, 0.22 }, color3 = { 0.24, 0.94, 0.62 }, cursor = "crescent" },
		{ id = "combat",    name = "Combat Set",    nameTr = "Combat Set",    side = "blizz_raging",     sideAlt = "blizz_sudden",     crown = "blizz_top_berserk",     crownAlt = "blizz_top_impact",      glowStyle = "brackets", color = { 1.00, 0.84, 0.24 }, color2 = { 1.00, 0.48, 0.16 }, color3 = { 0.36, 0.88, 1.00 }, cursor = "reticle" },
		{ id = "subtlety",  name = "Shadow Set",    nameTr = "Subtlety Set",  side = "blizz_nightfall",  sideAlt = "blizz_sudden",     crown = "blizz_top_backlash",    crownAlt = "blizz_top_berserk",     glowStyle = "sparkle",  color = { 0.76, 0.40, 1.00 }, color2 = { 1.00, 0.32, 0.64 }, color3 = { 1.00, 0.84, 0.36 }, cursor = "minimal" },
		{ id = "night", both = true, name = "Night Set", nameTr = "Gece Seti", side = "blizz_violet", sideAlt = "blizz_claws", crown = "blizz_top_void", crownAlt = "blizz_top_blood", glowStyle = "pixel", color = { 0.62, 0.42, 1.00 }, color2 = { 1.00, 0.84, 0.30 }, color3 = { 1.00, 0.24, 0.30 }, cursor = "crescent" },
	},
	WARLOCK = {
		{ id = "affliction",  name = "Affliction",  nameTr = "Affliction",    side = "blizz_nightfall",  sideAlt = "blizz_felfire",    crown = "blizz_top_backlash",    crownAlt = "blizz_top_generic",     glowStyle = "ants",     color = { 0.74, 0.36, 1.00 }, color2 = { 1.00, 0.26, 0.48 }, color3 = { 0.36, 0.96, 0.44 }, cursor = "rune_ring" },
		{ id = "destruction", name = "Destruction", nameTr = "Destruction",   side = "blizz_felfire",    sideAlt = "blizz_molten",     crown = "blizz_top_feltop",      crownAlt = "blizz_top_impact",      glowStyle = "ants",     color = { 0.44, 0.98, 0.28 }, color2 = { 1.00, 0.44, 0.14 }, color3 = { 1.00, 0.80, 0.22 }, cursor = "crescent" },
		{ id = "demonology",  name = "Demonology",  nameTr = "Demonology",    side = "blizz_molten",     sideAlt = "blizz_nightfall",  crown = "blizz_top_backlash",    crownAlt = "blizz_top_feltop",      glowStyle = "sparkle",  color = { 0.90, 0.32, 0.96 }, color2 = { 1.00, 0.48, 0.14 }, color3 = { 0.42, 0.96, 0.34 }, cursor = "rune_ring" },
		{ id = "doom", both = true, name = "Doom Set", nameTr = "Kıyamet Seti", side = "blizz_doom", sideAlt = "blizz_felarc", crown = "blizz_top_maw", crownAlt = "blizz_top_runestone", glowStyle = "ants", color = { 0.40, 0.96, 0.46 }, color2 = { 1.00, 0.46, 0.16 }, color3 = { 0.76, 0.40, 1.00 }, cursor = "rune_ring" },
	},
	PRIEST = {
		{ id = "holy",      name = "Holy Set",      nameTr = "Holy Set",      side = "blizz_holy",       sideAlt = "blizz_whitetiger", crown = "blizz_top_serendipity", crownAlt = "blizz_top_handlight",   glowStyle = "sparkle",  color = { 1.00, 0.90, 0.46 }, color2 = { 0.46, 0.88, 1.00 }, color3 = { 1.00, 0.72, 0.38 }, cursor = "halo" },
		{ id = "disc",      name = "Disc Set",      nameTr = "Disc Set",      side = "blizz_whitetiger", sideAlt = "blizz_holy",       crown = "blizz_top_handlight",   crownAlt = "blizz_top_serendipity", glowStyle = "pulse",    color = { 0.72, 0.92, 1.00 }, color2 = { 1.00, 0.84, 0.32 }, color3 = { 0.38, 0.96, 0.68 }, cursor = "halo" },
		{ id = "shadow",    name = "Shadow Set",    nameTr = "Shadow Set",    side = "blizz_nightfall",  sideAlt = "blizz_arcane",     crown = "blizz_top_backlash",    crownAlt = "blizz_top_generic",     glowStyle = "ants",     color = { 0.74, 0.36, 1.00 }, color2 = { 1.00, 0.30, 0.56 }, color3 = { 0.38, 0.82, 1.00 }, cursor = "rune_ring" },
		{ id = "void", both = true, name = "Void Set", nameTr = "Hiçlik Seti", side = "blizz_voidrift", sideAlt = "blizz_daybreak", crown = "blizz_top_void", crownAlt = "blizz_top_gale", glowStyle = "ants", color = { 0.60, 0.36, 1.00 }, color2 = { 1.00, 0.84, 0.36 }, color3 = { 0.62, 0.90, 1.00 }, cursor = "halo" },
	},
	DRUID = {
		{ id = "balance",   name = "Balance Set",   nameTr = "Balance Set",   side = "blizz_whitetiger", sideAlt = "blizz_holy",       crown = "blizz_top_stars",       crownAlt = "blizz_top_generic",     glowStyle = "sparkle",  color = { 0.52, 0.76, 1.00 }, color2 = { 1.00, 0.80, 0.22 }, color3 = { 0.34, 0.96, 0.52 }, cursor = "rune_ring" },
		{ id = "feral",     name = "Feral Set",     nameTr = "Feral Set",     side = "blizz_feral",      sideAlt = "blizz_blood",      crown = "blizz_top_predatory",   crownAlt = "blizz_top_berserk",     glowStyle = "brackets", color = { 1.00, 0.54, 0.16 }, color2 = { 0.32, 0.96, 0.48 }, color3 = { 1.00, 0.82, 0.24 }, cursor = "crescent" },
		{ id = "resto",     name = "Resto Set",     nameTr = "Resto Set",     side = "blizz_nature",     sideAlt = "blizz_whitetiger", crown = "blizz_top_predatory",   crownAlt = "blizz_top_serendipity", glowStyle = "pulse",    color = { 0.32, 0.96, 0.50 }, color2 = { 1.00, 0.84, 0.28 }, color3 = { 0.32, 0.90, 0.92 }, cursor = "halo" },
		{ id = "eclipse", both = true, name = "Eclipse Set", nameTr = "Tutulma Seti", side = "blizz_moon", sideAlt = "blizz_sun", crown = "blizz_top_tide", crownAlt = "blizz_top_stars", glowStyle = "pulse", color = { 0.46, 0.74, 1.00 }, color2 = { 1.00, 0.84, 0.24 }, color3 = { 0.40, 0.96, 0.70 }, cursor = "crescent" },
	},
	SHAMAN = {
		{ id = "enhance",   name = "Enhance Set",   nameTr = "Enhance Set",   side = "blizz_whitetiger", sideAlt = "blizz_fire",       crown = "blizz_top_maelstrom",   crownAlt = "blizz_top_stars",       glowStyle = "pixel",    color = { 0.24, 0.80, 1.00 }, color2 = { 1.00, 0.80, 0.22 }, color3 = { 1.00, 0.44, 0.14 }, cursor = "crescent" },
		{ id = "elemental", name = "Elemental Set", nameTr = "Elemental Set", side = "blizz_clearcast",  sideAlt = "blizz_whitetiger", crown = "blizz_top_maelstrom",   crownAlt = "blizz_top_generic",     glowStyle = "ants",     color = { 0.28, 0.76, 1.00 }, color2 = { 1.00, 0.44, 0.14 }, color3 = { 0.80, 0.46, 1.00 }, cursor = "rune_ring" },
		{ id = "resto",     name = "Resto Set",     nameTr = "Resto Set",     side = "blizz_frost",      sideAlt = "blizz_nature",     crown = "blizz_top_maelstrom",   crownAlt = "blizz_top_rime",        glowStyle = "pulse",    color = { 0.26, 0.92, 0.88 }, color2 = { 0.34, 0.96, 0.52 }, color3 = { 1.00, 0.84, 0.32 }, cursor = "halo" },
		{ id = "elements", both = true, name = "Elements Set", nameTr = "Element Seti", side = "blizz_jade", sideAlt = "blizz_ember", crown = "blizz_top_tide", crownAlt = "blizz_top_stones", glowStyle = "ants", color = { 0.30, 0.96, 0.76 }, color2 = { 1.00, 0.54, 0.16 }, color3 = { 0.34, 0.72, 1.00 }, cursor = "rune_ring" },
	},
	PALADIN = {
		{ id = "ret",       name = "Ret Set",       nameTr = "Ret Set",       side = "blizz_artofwar",   sideAlt = "blizz_holy",       crown = "blizz_top_handlight",   crownAlt = "blizz_top_serendipity", glowStyle = "ants",     color = { 1.00, 0.82, 0.24 }, color2 = { 1.00, 0.48, 0.16 }, color3 = { 0.46, 0.88, 1.00 }, cursor = "halo" },
		{ id = "holy",      name = "Holy Set",      nameTr = "Holy Set",      side = "blizz_holy",       sideAlt = "blizz_artofwar",   crown = "blizz_top_serendipity", crownAlt = "blizz_top_handlight",   glowStyle = "sparkle",  color = { 1.00, 0.88, 0.40 }, color2 = { 0.44, 0.88, 1.00 }, color3 = { 1.00, 0.62, 0.44 }, cursor = "halo" },
		{ id = "prot",      name = "Prot Set",      nameTr = "Prot Set",      side = "blizz_sword",      sideAlt = "blizz_artofwar",   crown = "blizz_top_handlight",   crownAlt = "blizz_top_berserk",     glowStyle = "pulse",    color = { 1.00, 0.86, 0.36 }, color2 = { 1.00, 0.48, 0.16 }, color3 = { 0.44, 0.86, 1.00 }, cursor = "reticle" },
		{ id = "sword", both = true, name = "Flame Sword", nameTr = "Alevli Kılıç", side = "blizz_flameblade", sideAlt = "blizz_ember", crown = "blizz_top_redstar", crownAlt = "blizz_top_gale", glowStyle = "brackets", color = { 1.00, 0.46, 0.28 }, color2 = { 1.00, 0.86, 0.36 }, color3 = { 0.50, 0.88, 1.00 }, cursor = "halo" },
	},
	HUNTER = {
		{ id = "mm",        name = "Marksman Set",  nameTr = "Marksman Set",  side = "blizz_nature",     sideAlt = "blizz_raging",     crown = "blizz_top_marksman",    crownAlt = "blizz_top_lockload",    glowStyle = "brackets", color = { 0.64, 0.94, 0.32 }, color2 = { 1.00, 0.26, 0.22 }, color3 = { 1.00, 0.82, 0.24 }, cursor = "reticle" },
		{ id = "surv",      name = "Survival Set",  nameTr = "Survival Set",  side = "blizz_fire",       sideAlt = "blizz_nature",     crown = "blizz_top_lockload",    crownAlt = "blizz_top_marksman",    glowStyle = "ants",     color = { 1.00, 0.52, 0.16 }, color2 = { 0.38, 0.94, 0.44 }, color3 = { 1.00, 0.84, 0.24 }, cursor = "reticle" },
		{ id = "bm",        name = "Beast Mastery", nameTr = "BM Set",        side = "blizz_feral",      sideAlt = "blizz_fire",       crown = "blizz_top_predatory",   crownAlt = "blizz_top_lockload",    glowStyle = "ants",     color = { 1.00, 0.72, 0.20 }, color2 = { 1.00, 0.28, 0.22 }, color3 = { 0.44, 0.94, 0.40 }, cursor = "crescent" },
		{ id = "arrows", both = true, name = "Arrow Set", nameTr = "Ok Seti", side = "blizz_arrows", sideAlt = "blizz_paw", crown = "blizz_top_arrows", crownAlt = "blizz_top_redstar", glowStyle = "brackets", color = { 1.00, 0.88, 0.26 }, color2 = { 1.00, 0.34, 0.26 }, color3 = { 0.66, 0.46, 1.00 }, cursor = "reticle" },
	},
}

-- Whether a set dresses this rule. The pictures of a build's set are of its school, so a proc of another one (`build`) keeps its own:
-- Clearcasting under an ice picture reads as a Frost proc. A class set (`both`) and a rule without a `build` go with everything.
function ns.setSuits(set, rule)
	return set.both or not rule.build or rule.build == set.id or (set.builds ~= nil and set.builds[rule.build] == true)
end

ns.POSITIONS = {
	{ id = "BOTH",   name = "Left + Right", nameTr = "Sol + Sağ" },
	{ id = "LEFT",   name = "Left Arc",     nameTr = "Sol Yay" },
	{ id = "RIGHT",  name = "Right Arc",    nameTr = "Sağ Yay" },
	{ id = "TOP",    name = "Top Crown",    nameTr = "Üst Taç" },
	{ id = "BOTTOM", name = "Bottom Arc",   nameTr = "Alt Yay" },
	{ id = "NONE",   name = "Glow Only",    nameTr = "Sadece Parlat" },
}

-- 100% Native Blizzard in-game action bar glow assets (HD Dragonflight/Midnight atlases & flipbooks on WoW Forever 1.60,
-- with automatic native Classic Era 1.15.9 Blizzard texture fallbacks — zero custom glow .tga needed!).
ns.GLOW_ASSETS = {
	procLoopAtlas  = "UI-HUD-ActionBar-Proc-Loop-Flipbook",
	procAltAtlas   = "UI-HUD-ActionBar-Proc-Alt-Loop-Flipbook",
	bagGlowAtlas   = "bags-glow-white",
	autoAntsAtlas  = "UI-HUD-ActionBar-PetAutoCast-Ants",
	autoCornAtlas  = "UI-HUD-ActionBar-PetAutoCast-Corners",
	mouseoverAtlas = "UI-HUD-ActionBar-IconFrame-Mouseover",
	classicAnts    = "Interface\\SpellActivationOverlay\\IconAlertAnts",
	classicAlert   = "Interface\\SpellActivationOverlay\\IconAlert",
	classicBorder  = "Interface\\Buttons\\UI-ActionButton-Border",
	classicHilight = "Interface\\Buttons\\CheckButtonHilight",
	classicStar    = "Interface\\Cooldown\\star4",
	pipOrb         = "Interface\\COMMON\\Indicator-Gray",
}

ns.GLOW_STYLES = {
	{ id = "ants",     name = "WoW Proc Glow",    nameTr = "WoW Proc Parlaması" },
	{ id = "pulse",    name = "WoW Soft Aura",    nameTr = "WoW Yumuşak Parlama" },
	{ id = "sparkle",  name = "WoW Autocast",     nameTr = "WoW Yıldız Parıltısı" },
	{ id = "brackets", name = "WoW Alt Proc",     nameTr = "WoW Rün Parlaması" },
	{ id = "pixel",    name = "WoW Classic Ants", nameTr = "WoW Klasik Karınca" },
	{ id = "bar",      name = "WoW Button Flash", nameTr = "WoW Buton Işığı" },
}

ns.STRIP_SIZES = {
	{ id = "small",  name = "Small",  nameTr = "Küçük",  icon = 30, font = 11, pad = 4 },
	{ id = "medium", name = "Medium", nameTr = "Orta",   icon = 38, font = 13, pad = 5 },
	{ id = "large",  name = "Large",  nameTr = "Büyük",  icon = 46, font = 15, pad = 6 },
}

-- Mouse Cursor HUD center/ring styles (14 choices!), comet/sparkle trails (12 choices!), sizes, and presets.
ns.CURSOR_STYLES = {
	{ id = "comet_star",  name = "Comet Starburst",   nameTr = "Kuyruklu Yıldız" },
	{ id = "nova_flare",  name = "Supernova Flare",   nameTr = "Süpernova Işıltı" },
	{ id = "rune_ring",   name = "Arcane Rune Ring",  nameTr = "Rün Çemberi" },
	{ id = "reticle",     name = "Combat Reticle",    nameTr = "Savaş Nişangahı" },
	{ id = "crescent",    name = "Twin Crescent",     nameTr = "Çift Hilal" },
	{ id = "halo",        name = "Luminous Halo",     nameTr = "Parlayan Hale" },
	{ id = "minimal",     name = "Minimal Ring",      nameTr = "Minimal Halka" },
	{ id = "frost_flake", name = "Glacial Snowflake", nameTr = "Buz Kristali" },
	{ id = "phoenix_sun", name = "Solar Phoenix",     nameTr = "Anka Güneşi" },
	{ id = "void_vortex", name = "Cosmic Void Spiral",nameTr = "Kozmik Girdap" },
	{ id = "hex_sigil",   name = "Dalaran Hex Sigil", nameTr = "Dalaran Mührü" },
	{ id = "dragon_orb",  name = "Spectral Orb",      nameTr = "Spektral Küre" },
	{ id = "trail_only",  name = "Trail Only (No Ring)", nameTr = "Sadece Kuyruk" },
	{ id = "class_auto",  name = "Auto (By Class)",   nameTr = "Otomatik (Sınıf)" },
}

ns.CURSOR_TRAILS = {
	{ id = "off",              tex = nil,                name = "Off (No Trail)",   nameTr = "Kapalı (İz Yok)",    color = nil,                    driftY = 0,   spread = 0,  spin = 0 },
	{ id = "comet_star",       tex = "particle_star",    name = "Starlight Comet",  nameTr = "Kuyruklu Yıldız",    color = nil,                    driftY = 0,   spread = 5,  spin = 2.6 },
	{ id = "sparkle_dust",     tex = "particle_dust",    name = "Fairy Stardust",   nameTr = "Sihirli Parıltı",    color = nil,                    driftY = -6,  spread = 11, spin = 1.8 },
	{ id = "rainbow_comet",    tex = "particle_star",    name = "Rainbow Prism",    nameTr = "Gökkuşağı Kuyruk",   color = "rainbow",              driftY = 0,   spread = 6,  spin = 3.2 },
	{ id = "fire_ember",       tex = "particle_ember",   name = "Phoenix Flame",    nameTr = "Anka Ateşi",         color = { 1.00, 0.48, 0.12 },   driftY = 18,  spread = 7,  spin = 1.4 },
	{ id = "frost_crystals",   tex = "particle_crystal", name = "Frost Crystals",   nameTr = "Buz Kristali",       color = { 0.30, 0.90, 1.00 },   driftY = -8,  spread = 7,  spin = 2.0 },
	{ id = "arcane_orbs",      tex = "particle_orb",     name = "Arcane Orbs",      nameTr = "Arcane Küreler",     color = { 0.88, 0.46, 1.00 },   driftY = 4,   spread = 6,  spin = 1.2 },
	{ id = "lightning_sparks", tex = "particle_bolt",    name = "Storm Lightning",  nameTr = "Şimşek Kıvılcımı",   color = { 0.36, 0.84, 1.00 },   driftY = 0,   spread = 10, spin = 4.5 },
	{ id = "void_wisps",       tex = "particle_wisp",    name = "Void Rift Wisps",  nameTr = "Kozmik Void İzi",    color = { 0.62, 0.24, 0.98 },   driftY = 6,   spread = 8,  spin = 3.4 },
	{ id = "holy_gleam",       tex = "particle_gleam",   name = "Seraphim Gleam",   nameTr = "Kutsal Işıltı",      color = { 1.00, 0.94, 0.58 },   driftY = 10,  spread = 6,  spin = 1.6 },
	{ id = "nature_petals",    tex = "particle_petal",   name = "Emerald Spirit",   nameTr = "Zümrüt Yapraklar",   color = { 0.30, 0.96, 0.48 },   driftY = 12,  spread = 9,  spin = 2.2 },
	{ id = "crimson_slash",    tex = "particle_slash",   name = "Crimson Fury",     nameTr = "Kızıl Kıvılcım",     color = { 1.00, 0.20, 0.18 },   driftY = 0,   spread = 7,  spin = 4.2 },
}

ns.CURSOR_TRAIL_BY_ID = {}
for _, tr in ipairs(ns.CURSOR_TRAILS) do ns.CURSOR_TRAIL_BY_ID[tr.id] = tr end

ns.CURSOR_TRAIL_LENGTHS = {
	{ id = "short",  name = "Short",      nameTr = "Kısa",        life = 0.42, step = 8.0, scale = 0.85 },
	{ id = "medium", name = "Medium",     nameTr = "Orta",        life = 0.68, step = 6.0, scale = 1.00 },
	{ id = "long",   name = "Long",       nameTr = "Uzun",        life = 0.98, step = 4.8, scale = 1.15 },
	{ id = "hyper",  name = "Comet Tail", nameTr = "Uzun Kuyruk", life = 1.32, step = 4.0, scale = 1.28 },
}

ns.CURSOR_SIZES = {
	{ id = "small",  name = "Small (36px)",  nameTr = "Küçük (36px)",  px = 36 },
	{ id = "medium", name = "Medium (48px)", nameTr = "Orta (48px)",   px = 48 },
	{ id = "large",  name = "Large (62px)",  nameTr = "Büyük (62px)",  px = 62 },
	{ id = "xlarge", name = "XL (78px)",     nameTr = "Çok Büyük (78px)", px = 78 },
}

ns.CURSOR_MODES = {
	{ id = "combat", name = "Combat Only",      nameTr = "Sadece Savaşta" },
	{ id = "always", name = "Always Visible",   nameTr = "Her Zaman Görünür" },
	{ id = "proc",   name = "Proc Active Only", nameTr = "Sadece Proc Aktifken" },
}

ns.CURSOR_COLOR_MODES = {
	{ id = "class",  name = "Class Color",   nameTr = "Sınıf Rengi" },
	{ id = "custom", name = "Custom Color",  nameTr = "Özel Renk" },
}

-- Signature Mouse HUD style + color theme per class (used when cursorStyle == "class_auto").
ns.CLASS_CURSOR_PRESETS = {
	MAGE    = { style = "rune_ring", color = { 0.41, 0.80, 0.94 } },
	WARRIOR = { style = "reticle",   color = { 0.92, 0.70, 0.34 } },
	ROGUE   = { style = "crescent",  color = { 1.00, 0.92, 0.32 } },
	WARLOCK = { style = "rune_ring", color = { 0.72, 0.38, 1.00 } },
	PRIEST  = { style = "halo",      color = { 1.00, 0.96, 0.76 } },
	DRUID   = { style = "crescent",  color = { 1.00, 0.54, 0.14 } },
	SHAMAN  = { style = "rune_ring", color = { 0.20, 0.68, 1.00 } },
	PALADIN = { style = "halo",      color = { 1.00, 0.78, 0.46 } },
	HUNTER  = { style = "reticle",   color = { 0.58, 0.88, 0.38 } },
}

-- Safe SoundKit / numeric sound IDs supported across Classic Era, WoW Forever, and Retail.
ns.SOUNDS = {
	{ id = "none",  name = "Original",     nameTr = "Orijinal",       kit = nil, fallback = nil },
	{ id = "proc",  name = "Spell Chime",  nameTr = "Büyü Çanı",      kit = "UI_POWER_AURA_GENERIC", fallback = 3175 },
	{ id = "bell",  name = "Golden Bell",  nameTr = "Altın Zil",      kit = "READY_CHECK",           fallback = 8960 },
	{ id = "alert", name = "Alert Ping",   nameTr = "Uyarı Sesi",     kit = "MAP_PING",              fallback = 3175 },
	{ id = "blade", name = "Steel Strike", nameTr = "Kılıç Darbesi",  kit = "IG_PVP_UPDATE",         fallback = 4574 },
	{ id = "horn",  name = "Battle Horn",  nameTr = "Savaş Borusu",   kit = "RAID_WARNING",          fallback = 8959 },
}

ns.COLOR_PRESETS = {
	{ name = "Arcane", color = { 0.88, 0.46, 1.00 } },
	{ name = "Fire",   color = { 1.00, 0.42, 0.10 } },
	{ name = "Frost",  color = { 0.45, 0.88, 1.00 } },
	{ name = "Gold",   color = { 1.00, 0.78, 0.18 } },
	{ name = "Blood",  color = { 0.98, 0.16, 0.16 } },
	{ name = "Shadow", color = { 0.52, 0.20, 0.88 } },
	{ name = "Nature", color = { 0.28, 0.96, 0.45 } },
	{ name = "Holy",   color = { 1.00, 0.94, 0.62 } },
}

-- ---------------------------------------------------------------------------------------------
-- Built-in class spell & proc database (verified WoW Forever 1.60.x + Classic Era 1.15.x procs).
-- Every rule matches by Spell ID list AND exact English/localized aura name so custom Forever IDs work seamlessly.

ns.RULES = {
	-- ==================== MAGE (8 verified Forever / Era procs) ====================
	{
		id = "mage_hot_streak",
		class = "MAGE", build = "fire", category = "proc", trigger = "buff",
		name = "Hot Streak", nameTr = "Hot Streak (Anında Pyroblast)",
		desc = "Two Fire crits in a row grant an instant Pyroblast.",
		descTr = "Üst üste iki Ateş kritiği anında Pyroblast verir.",
		spellIds = { 400625, 48108 },
		auraNames = { "Hot Streak" },
		glowSpellIds = { 11366, 12505, 12522, 12523, 12524, 12525, 12526, 18809 },
		glowSpellNames = { "Pyroblast" },
		iconSpellId = 11366,
		fallbackIcon = "Interface\\Icons\\Spell_Fire_Fireball02",
		art = "blizz_fire", position = "BOTH", color = { 1.00, 0.44, 0.12 },
		castTimeRatio = { spellId = 11366, refSpellId = 133, cut = 0.46 },
		outerOffset = 0,
		estDuration = 10,
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "mage_fingers_of_frost",
		class = "MAGE", build = "frost", category = "proc", trigger = "buff",
		name = "Fingers of Frost", nameTr = "Fingers of Frost (Buz Parmakları)",
		desc = "Treats target as Frozen for Ice Lance and Shatter crits.",
		descTr = "Hedefi donmuş sayar — Ice Lance ve Shatter için devasa hasar.",
		spellIds = { 400669, 44544, 400670, 74396 },
		auraNames = { "Fingers of Frost" },
		glowSpellIds = { 30455, 400640, 1240042, 1240043, 1240044, 1240045, 1240046, 1240047, 44572, 120, 8492, 10159, 10160, 10161, 27087, 42931, 44614, 401502 },
		glowSpellNames = { "Ice Lance", "Deep Freeze", "Cone of Cold", "Frostfire Bolt" },
		iconSpellId = 30455,
		fallbackIcon = "Interface\\Icons\\Spell_Frost_FrostBlast",
		art = "blizz_frost", position = "BOTH", color = { 0.36, 0.88, 1.00 },
		splitByStacks = true,
		outerOffset = 0,
		sharesPlace = "mage_hot_streak", -- (Fire and Frost: both next to the character)
		estDuration = 15,
		priority = 98, sound = "none", maxStacks = 2, defaultEnabled = true,
	},
	{
		id = "mage_shatter_frozen",
		class = "MAGE", build = "frost", category = "reactive", trigger = "target_debuff",
		name = "Frost Nova / Frostbite (Shatter)", nameTr = "Frost Nova / Frostbite (Donmuş Hedef)",
		desc = "Target frozen by Frost Nova, Frostbite or Freeze — Shatter +50% crit & 3x Ice Lance!",
		descTr = "Hedef Frost Nova / Frostbite ile dondu — Shatter +%50 kritik ve 3x Ice Lance!",
		spellIds = { 12494, 122, 865, 6131, 10230, 27088, 42917, 33395, 44572, 428739, 55080, 3355, 14308, 14309, 49203, 82691, 83301, 83302, 157997 },
		auraNames = { "Frostbite", "Frost Nova", "Freeze", "Deep Freeze", "Shattered Barrier", "Freezing Trap Effect", "Ring of Frost", "Ice Nova" },
		glowSpellIds = { 30455, 400640, 1240042, 1240043, 1240044, 1240045, 1240046, 1240047, 44572, 120, 8492, 10159, 10160, 10161, 27087, 42931, 44614, 401502, 116, 205, 837, 7322, 8406, 8407, 8408, 10179, 10180, 10181, 25304 },
		glowSpellNames = { "Ice Lance", "Deep Freeze", "Cone of Cold", "Frostfire Bolt", "Frostbolt" },
		iconSpellId = 122,
		fallbackIcon = "Interface\\Icons\\Spell_Frost_FrostNova",
		art = "blizz_top_rime", position = "TOP", color = { 1.00, 0.80, 0.22 },
		outerOffset = 0,
		priority = 96, sound = "none", defaultEnabled = true,
	},
	{
		id = "mage_missile_barrage",
		class = "MAGE", build = "arcane", category = "proc", trigger = "buff",
		name = "Missile Barrage", nameTr = "Missile Barrage (Hızlı Arcane Missiles)",
		desc = "Fast, empowered Arcane Missiles proc.",
		descTr = "Hızlı ve güçlendirilmiş Arcane Missiles tetiklendi.",
		spellIds = { 400589, 44401 },
		auraNames = { "Missile Barrage" },
		glowSpellIds = { 5143, 5144, 5145, 8416, 8417, 10211, 10212, 25345 },
		glowSpellNames = { "Arcane Missiles" },
		iconSpellId = 5143,
		fallbackIcon = "Interface\\Icons\\Spell_Nature_StarFall",
		art = "blizz_arcane", position = "BOTH", color = { 0.72, 0.45, 1.00 },
		outerOffset = 0.56,
		estDuration = 15,
		priority = 95, sound = "none", defaultEnabled = true,
	},
	{
		id = "mage_clearcasting",
		class = "MAGE", build = "arcane", category = "proc", trigger = "buff",
		name = "Clearcasting", nameTr = "Clearcasting (Bedava Büyü)",
		desc = "Arcane Concentration proc — next damage spell costs 0 mana.",
		descTr = "Arcane Concentration açıldı — sıradaki hasar büyüsü 0 mana.",
		spellIds = { 12536 },
		auraNames = { "Clearcasting" },
		glowSpellIds = { 5143, 5144, 5145, 8416, 8417, 10211, 10212, 25345, 116, 205, 837, 7322, 8406, 8407, 8408, 10179, 10180, 10181, 25304, 133, 143, 145, 3140, 8400, 8401, 8402, 10148, 10149, 10150, 10151, 25306, 44614, 401502 },
		glowSpellNames = { "Arcane Missiles", "Frostfire Bolt", "Frostbolt", "Fireball" },
		iconSpellId = 12536,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_ManaBurn",
		art = "blizz_top_circle", position = "TOP", color = { 0.78, 0.46, 1.00 }, -- (violet: the generic arch has no color at all)
		outerOffset = 0.48,
		priority = 86, sound = "none", defaultEnabled = true,
	},
	{
		id = "mage_wake_of_fire",
		class = "MAGE", build = "fire", category = "proc", trigger = "buff",
		name = "Wake of Fire", nameTr = "Wake of Fire (Güçlü Fire Blast)",
		desc = "WoW Forever Fire proc empowering Fire Blast.",
		descTr = "WoW Forever Ateş proc'u — Fire Blast güçlendi!",
		spellIds = { 11078 },
		auraNames = { "Wake of Fire" },
		glowSpellIds = { 2136, 2137, 2138, 8412, 8413, 10197, 10199 },
		glowSpellNames = { "Fire Blast" },
		iconSpellId = 2136,
		fallbackIcon = "Interface\\Icons\\Spell_Fire_Fireball",
		art = "blizz_blood", position = "BOTH", color = { 1.00, 0.54, 0.16 },
		outerOffset = 0.56,
		estDuration = 10,
		priority = 94, sound = "none", defaultEnabled = true,
	},
	{
		id = "mage_presence_of_mind",
		class = "MAGE", build = "arcane", category = "proc", trigger = "buff",
		name = "Presence of Mind", nameTr = "Presence of Mind (Anında Büyü)",
		desc = "Your next Mage spell with a cast time is instant!",
		descTr = "Sıradaki cast süreli Mage büyüsü anında atılır!",
		spellIds = { 12043 },
		auraNames = { "Presence of Mind" },
		glowSpellIds = { 11366, 12505, 12522, 12523, 12524, 12525, 12526, 18809, 118, 12824, 12825, 12826, 2120, 2121, 8422, 8423, 10215, 10216, 44614, 401502 },
		glowSpellNames = { "Pyroblast", "Frostfire Bolt", "Polymorph", "Flamestrike" },
		iconSpellId = 12043,
		fallbackIcon = "Interface\\Icons\\Spell_Nature_EnchantArmor",
		art = "blizz_top_void", position = "TOP", color = { 0.92, 0.56, 1.00 },
		outerOffset = 0.48,
		noTimer = true,
		priority = 92, sound = "none", defaultEnabled = true,
	},
	{
		id = "mage_wits_end",
		class = "MAGE", build = "arcane", category = "proc", trigger = "buff",
		name = "Wit's End", nameTr = "Wit's End (WoW Forever Proc)",
		desc = "WoW Forever Arcane mana-surge proc active.",
		descTr = "WoW Forever Arcane mana patlaması proc'u aktif.",
		spellIds = { 1300140 },
		auraNames = { "Wit's End" },
		glowSpellIds = { 5143, 5144, 5145, 8416, 8417, 10211, 10212, 25345 },
		glowSpellNames = { "Arcane Missiles" },
		iconSpellId = 1300140,
		fallbackIcon = "Interface\\Icons\\Spell_Arcane_Arcane04",
		art = "blizz_runes", position = "LEFT", color = { 0.80, 0.48, 1.00 },
		outerOffset = 0.56,
		priority = 84, sound = "none", defaultEnabled = true,
	},

	-- ==================== WARRIOR (6 verified Forever / Era procs) ====================
	{
		id = "war_overpower",
		class = "WARRIOR", category = "reactive", trigger = "reactive",
		name = "Overpower", nameTr = "Overpower (Dodge Tepkisi)",
		desc = "Target dodged! 5s Overpower window (warns outside Battle Stance).",
		descTr = "Hedef dodge attı! 5 sn Overpower penceresi (diğer duruşlarda da uyarır).",
		spellIds = { 7384, 7887, 11584, 11585 },
		auraNames = { "Overpower" },
		glowSpellIds = { 7384, 7887, 11584, 11585 },
		glowSpellNames = { "Overpower" },
		combatEvents = { targetDodge = true },
		window = 5.0,
		requiredStance = 1,
		stanceHint = "Battle Stance", stanceHintTr = "Battle Stance",
		iconSpellId = 7384,
		fallbackIcon = "Interface\\Icons\\Ability_MeleeDamage",
		art = "blizz_raging", position = "BOTH", color = { 1.00, 0.72, 0.18 },
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "war_bloodthrill",
		class = "WARRIOR", category = "proc", trigger = "buff",
		name = "Bloodthrill (Rend -> Overpower)", nameTr = "Bloodthrill (Rend -> Overpower)",
		desc = "WoW Forever Arms proc on Rend targets — Overpower ready (+50% crit)!",
		descTr = "WoW Forever Arms Rend proc'u — Overpower hazır (+%50 kritik)!",
		spellIds = { 1289681 },
		auraNames = { "Bloodthrill" },
		glowSpellIds = { 7384, 7887, 11584, 11585 },
		glowSpellNames = { "Overpower" },
		iconSpellId = 7384,
		fallbackIcon = "Interface\\Icons\\Ability_MeleeDamage",
		art = "blizz_sudden", position = "BOTH", color = { 1.00, 0.48, 0.18 },
		outerOffset = 0.56,
		estDuration = 6,
		priority = 99, sound = "none", defaultEnabled = true,
	},
	{
		id = "war_raging_blow",
		class = "WARRIOR", category = "reactive", trigger = "buff",
		name = "Raging Blow (Enrage / Berserker)", nameTr = "Raging Blow (Enrage / Berserker)",
		desc = "Enrage, Berserker Rage or Bloodrage active — Raging Blow unlocked!",
		descTr = "Enrage, Berserker Rage veya Bloodrage aktif — Raging Blow açıldı!",
		spellIds = { 12880, 14201, 14202, 14203, 14204, 18499, 2687 },
		auraNames = { "Enrage", "Berserker Rage", "Bloodrage" },
		glowSpellIds = { 402911, 85288 },
		glowSpellNames = { "Raging Blow" },
		iconSpellId = 402911,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_UnholyFrenzy",
		art = "blizz_blood", position = "RIGHT", color = { 0.98, 0.24, 0.18 },
		priority = 96, sound = "none", defaultEnabled = true,
	},
	{
		id = "war_execute",
		class = "WARRIOR", category = "execute", trigger = "execute",
		name = "Execute (<20% HP)", nameTr = "Execute (<%20 Can)",
		desc = "Target is below 20% health — Execute ready!",
		descTr = "Hedef %20 canın altında — Execute hazır!",
		spellIds = { 5308, 20658, 20660, 20661, 20662 },
		auraNames = { "Execute" },
		glowSpellIds = { 5308, 20658, 20660, 20661, 20662 },
		glowSpellNames = { "Execute" },
		hpThreshold = 20,
		usableAtLowHealth = true,
		iconSpellId = 5308,
		fallbackIcon = "Interface\\Icons\\INV_Sword_48",
		art = "blizz_top_berserk", position = "TOP", color = { 0.98, 0.18, 0.18 },
		priority = 98, sound = "none", defaultEnabled = true,
	},
	{
		id = "war_revenge",
		class = "WARRIOR", category = "reactive", trigger = "reactive",
		name = "Revenge", nameTr = "Revenge (Block/Dodge/Parry)",
		desc = "Blocked, dodged or parried an attack — 5s Revenge window!",
		descTr = "Saldırı engellendi — 5 sn Revenge penceresi!",
		spellIds = { 6572, 6574, 7379, 11600, 11601, 25288 },
		auraNames = { "Revenge" },
		glowSpellIds = { 6572, 6574, 7379, 11600, 11601, 25288 },
		glowSpellNames = { "Revenge" },
		combatEvents = { playerBlock = true, playerDodge = true, playerParry = true },
		window = 5.0,
		requiredStance = 2,
		stanceHint = "Defensive Stance", stanceHintTr = "Defensive Stance",
		iconSpellId = 6572,
		fallbackIcon = "Interface\\Icons\\Ability_Warrior_Revenge",
		art = "blizz_sword", position = "LEFT", color = { 0.95, 0.62, 0.22 },
		priority = 94, sound = "none", defaultEnabled = true,
	},
	{
		id = "war_victory_rush",
		class = "WARRIOR", category = "reactive", trigger = "usable",
		name = "Victory Rush", nameTr = "Victory Rush",
		desc = "Usable after a killing blow on WoW Forever.",
		descTr = "Öldürücü darbeden sonra kullanılabilir.",
		spellIds = { 402927, 34428 },
		auraNames = { "Victory Rush" },
		glowSpellIds = { 402927, 34428 },
		glowSpellNames = { "Victory Rush" },
		iconSpellId = 34428,
		fallbackIcon = "Interface\\Icons\\Ability_Warrior_Devastate",
		art = "blizz_top_predatory", position = "BOTTOM", color = { 0.45, 0.96, 0.44 },
		priority = 84, sound = "none", defaultEnabled = true,
	},

	-- ==================== ROGUE (5 verified Forever / Era procs) ====================
	{
		id = "rog_riposte",
		class = "ROGUE", category = "reactive", trigger = "reactive",
		name = "Riposte", nameTr = "Riposte (Parry Tepkisi)",
		desc = "Parried an attack — 5s Riposte disarm window!",
		descTr = "Saldırıyı savuşturdun — 5 sn Riposte penceresi!",
		spellIds = { 14251 },
		auraNames = { "Riposte" },
		glowSpellIds = { 14251 },
		glowSpellNames = { "Riposte" },
		combatEvents = { playerParry = true },
		window = 5.0,
		iconSpellId = 14251,
		fallbackIcon = "Interface\\Icons\\Ability_Warrior_Challange",
		art = "blizz_sudden", position = "BOTH", color = { 1.00, 0.90, 0.24 },
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "rog_combo_5",
		class = "ROGUE", category = "reactive", trigger = "combo_points",
		name = "5 Combo Points Finisher", nameTr = "5 Kombo Puanı (Bitirici)",
		desc = "5 Combo Points reached — spend on a finisher!",
		descTr = "5 Kombo Puanı doldu — bitirici yetenek kullan!",
		spellIds = { 2098 },
		auraNames = { "Eviscerate" },
		glowSpellIds = { 2098, 6760, 6761, 6762, 8623, 8624, 11299, 11300, 31016, 5171, 6774, 408, 8643, 1943, 8639, 8640, 11273, 11274, 11275, 32645 },
		glowSpellNames = { "Eviscerate", "Slice and Dice", "Kidney Shot", "Rupture", "Envenom" },
		minStacks = 5, maxStacks = 5,
		iconSpellId = 2098,
		fallbackIcon = "Interface\\Icons\\Ability_Rogue_Eviscerate",
		art = "blizz_top_berserk", position = "TOP", color = { 1.00, 0.82, 0.20 },
		priority = 90, sound = "none", defaultEnabled = true,
	},
	{
		id = "rog_ghostly_strike",
		class = "ROGUE", category = "proc", trigger = "buff",
		name = "Ghostly Strike", nameTr = "Ghostly Strike (Stealth Açılışı)",
		desc = "WoW Forever Ghostly Strike buff — empowered Garrote or Ambush ready!",
		descTr = "WoW Forever Ghostly Strike aktif — güçlü Garrote veya Ambush hazır!",
		spellIds = { 1329326 },
		auraNames = { "Ghostly Strike" },
		glowSpellIds = { 703, 8631, 8632, 8633, 11289, 11290, 8676, 8724, 8725, 11267, 11268, 11269 },
		glowSpellNames = { "Garrote", "Ambush" },
		iconSpellId = 14278,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_Curse",
		art = "blizz_blood", position = "RIGHT", color = { 0.86, 0.42, 1.00 },
		priority = 86, sound = "none", defaultEnabled = true,
	},
	{
		id = "rog_remorseless",
		class = "ROGUE", category = "proc", trigger = "buff",
		name = "Remorseless Attacks", nameTr = "Remorseless (Kritik Vuruş)",
		desc = "+40% crit chance on next Sinister Strike / Backstab / Ambush.",
		descTr = "Sıradaki Sinister Strike / Backstab / Ambush için +%40 kritik.",
		spellIds = { 14143, 14149 },
		auraNames = { "Remorseless" },
		glowSpellIds = { 1752, 53, 8676, 16511 },
		glowSpellNames = { "Sinister Strike", "Backstab", "Ambush", "Hemorrhage" },
		iconSpellId = 14149,
		fallbackIcon = "Interface\\Icons\\Ability_FiegnDead",
		art = "blizz_raging", position = "LEFT", color = { 1.00, 0.88, 0.34 },
		priority = 80, sound = "none", defaultEnabled = true,
	},
	{
		id = "rog_shank",
		class = "ROGUE", category = "reactive", trigger = "usable",
		name = "Shank (Forever Counter)", nameTr = "Shank (WoW Forever Tepki)",
		desc = "WoW Forever reactive Shank attack is ready to use!",
		descTr = "WoW Forever Shank saldırısı kullanıma hazır!",
		spellIds = { 1329283 },
		auraNames = { "Shank" },
		glowSpellIds = { 1329283 },
		glowSpellNames = { "Shank" },
		combatOnly = true,
		iconSpellId = 1329283,
		fallbackIcon = "Interface\\Icons\\INV_Weapon_ShortBlade_05",
		art = "blizz_top_feltop", position = "BOTTOM", color = { 0.96, 0.86, 0.24 },
		priority = 84, sound = "none", defaultEnabled = true,
	},

	-- ==================== WARLOCK (3 verified Forever / Era procs) ====================
	{
		id = "lock_nightfall",
		class = "WARLOCK", category = "proc", trigger = "buff",
		name = "Shadow Trance (Nightfall)", nameTr = "Shadow Trance (Anında Shadow Bolt)",
		desc = "Nightfall proc — instant Shadow Bolt!",
		descTr = "Nightfall açıldı — anında Shadow Bolt!",
		spellIds = { 17941 },
		auraNames = { "Shadow Trance", "Nightfall" },
		glowSpellIds = { 686, 695, 705, 1088, 1106, 7641, 11659, 11660, 11661, 25307 },
		glowSpellNames = { "Shadow Bolt" },
		iconSpellId = 686,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_Twilight",
		art = "blizz_nightfall", position = "BOTH", color = { 0.72, 0.32, 1.00 },
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "lock_decimation",
		class = "WARLOCK", category = "proc", trigger = "buff",
		name = "Decimation", nameTr = "Decimation (Hızlı Soul Fire)",
		desc = "Fast Soul Fire with no shard cost!",
		descTr = "Hızlı ve Soul Shard harcamayan Soul Fire!",
		spellIds = { 440873, 63167 },
		auraNames = { "Decimation" },
		glowSpellIds = { 6353, 17924 },
		glowSpellNames = { "Soul Fire" },
		iconSpellId = 6353,
		fallbackIcon = "Interface\\Icons\\Spell_Fire_Fireball02",
		art = "blizz_top_feltop", position = "TOP", color = { 1.00, 0.24, 0.24 },
		priority = 97, sound = "none", defaultEnabled = true,
	},
	{
		id = "lock_drain_soul",
		class = "WARLOCK", category = "execute", trigger = "execute",
		name = "Drain Soul / Shadowburn (<25%)", nameTr = "Drain Soul / Shadowburn (<%25)",
		desc = "Target below 25% HP — Drain Soul or Shadowburn execute! (Not on WoW Forever: the game hides the target's health there.)",
		descTr = "Hedef %25 can altında — Drain Soul veya Shadowburn! (WoW Forever'da çalışmaz: oyun orada hedefin canını gizliyor.)",
		spellIds = { 1120, 8288, 8289, 11675, 17877, 18867, 18868, 18869, 18870, 18871 },
		auraNames = { "Drain Soul", "Shadowburn" },
		glowSpellIds = { 1120, 8288, 8289, 11675, 17877, 18867, 18868, 18869, 18870, 18871 },
		glowSpellNames = { "Drain Soul", "Shadowburn" },
		hpThreshold = 25,
		iconSpellId = 1120,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_Haunting",
		art = "blizz_top_generic", position = "BOTTOM", color = { 0.65, 0.28, 0.96 },
		priority = 82, sound = "none", defaultEnabled = true,
	},

	-- ==================== PRIEST (4 verified Forever / Era procs) ====================
	{
		id = "pri_searing_light",
		class = "PRIEST", category = "proc", trigger = "buff",
		name = "Searing Light / Holy Purpose", nameTr = "Searing Light / Holy Purpose",
		desc = "WoW Forever Priest proc — empowered instant Smite / Flash Heal / Holy Nova.",
		descTr = "WoW Forever Priest proc'u — güçlendirilmiş Smite / Flash Heal / Holy Nova.",
		spellIds = { 1284536, 33151, 431666 },
		auraNames = { "Holy Purpose", "Searing Light", "Surge of Light" },
		glowSpellIds = { 585, 591, 598, 984, 1004, 6060, 10933, 10934, 2061, 9472, 9473, 9474, 10915, 10916, 10917, 15237 },
		glowSpellNames = { "Smite", "Flash Heal", "Holy Nova" },
		iconSpellId = 585,
		fallbackIcon = "Interface\\Icons\\Spell_Holy_SurgeOfLight",
		art = "blizz_holy", position = "BOTH", color = { 1.00, 0.94, 0.62 },
		estDuration = 10,
		priority = 98, sound = "none", defaultEnabled = true,
	},
	{
		id = "pri_inner_focus",
		class = "PRIEST", category = "proc", trigger = "buff",
		name = "Inner Focus", nameTr = "Inner Focus (Bedava +%25 Kritik)",
		desc = "Next spell is free with +25% crit chance!",
		descTr = "Sıradaki büyü bedava ve +%25 kritik şanslı!",
		spellIds = { 14751 },
		auraNames = { "Inner Focus" },
		glowSpellIds = { 2060, 25314, 596, 25316, 8092, 10947 },
		glowSpellNames = { "Greater Heal", "Prayer of Healing", "Mind Blast" },
		iconSpellId = 14751,
		fallbackIcon = "Interface\\Icons\\Spell_Frost_WindWalkOn",
		art = "blizz_top_handlight", position = "TOP", color = { 0.42, 0.88, 1.00 },
		noTimer = true,
		priority = 92, sound = "none", defaultEnabled = true,
	},
	{
		id = "pri_blackout",
		class = "PRIEST", category = "reactive", trigger = "target_debuff",
		name = "Blackout (Target Stunned)", nameTr = "Blackout (Hedef Sersemledi)",
		desc = "Shadow Blackout proc stunned your target!",
		descTr = "Gölge Blackout proc'u hedefi sersemletti!",
		spellIds = { 15269 },
		auraNames = { "Blackout" },
		glowSpellIds = { 8092, 10947, 15407 },
		glowSpellNames = { "Mind Blast", "Mind Flay" },
		iconSpellId = 15269,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_GatherShadows",
		art = "blizz_top_backlash", position = "TOP", color = { 0.68, 0.30, 1.00 },
		outerOffset = 0.48,
		priority = 88, sound = "none", defaultEnabled = true,
	},
	{
		id = "pri_focused_casting",
		class = "PRIEST", category = "proc", trigger = "buff",
		name = "Focused Casting (Martyrdom)", nameTr = "Focused Casting (Kesintisiz Cast)",
		desc = "Immune to pushback and interrupt resistance active.",
		descTr = "Cast geri itilmesine karşı bağışıklık aktif.",
		spellIds = { 27828, 14743 },
		auraNames = { "Focused Casting" },
		glowSpellIds = { 2061, 10917, 2060, 8092 },
		glowSpellNames = { "Flash Heal", "Greater Heal", "Mind Blast" },
		iconSpellId = 14743,
		fallbackIcon = "Interface\\Icons\\Spell_Arcane_Blink",
		art = "blizz_whitetiger", position = "LEFT", color = { 0.36, 0.96, 0.64 },
		priority = 80, sound = "none", defaultEnabled = true,
	},

	-- ==================== DRUID (4 verified Forever / Era procs) ====================
	{
		id = "dru_eclipse_lunar",
		class = "DRUID", category = "proc", trigger = "buff",
		name = "Eclipse (Starfire)", nameTr = "Eclipse (Güçlü Starfire)",
		desc = "WoW Forever Eclipse proc — unleash empowered Starfire!",
		descTr = "WoW Forever Eclipse aktif — güçlendirilmiş Starfire at!",
		spellIds = { 408255, 441260, 48518 },
		auraNames = { "Eclipse", "Eclipse (Lunar)", "Lunar Eclipse" },
		glowSpellIds = { 2912, 8949, 8950, 8951, 9875, 9876, 25298 },
		glowSpellNames = { "Starfire" },
		iconSpellId = 2912,
		fallbackIcon = "Interface\\Icons\\Spell_Arcane_StarFire",
		art = "blizz_whitetiger", position = "BOTH", color = { 0.56, 0.78, 1.00 },
		estDuration = 15,
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "dru_omen_of_clarity",
		class = "DRUID", category = "proc", trigger = "buff",
		name = "Clearcasting (Omen of Clarity)", nameTr = "Clearcasting (Omen of Clarity)",
		desc = "Next spell or feral attack costs 0 mana/energy/rage!",
		descTr = "Sıradaki büyü veya feral yetenek 0 mana/enerji/rage!",
		spellIds = { 16870 },
		auraNames = { "Clearcasting" },
		glowSpellIds = { 5221, 9830, 22568, 31018, 6807, 9881, 2912, 25298, 5176, 9912, 5185, 25297 },
		glowSpellNames = { "Shred", "Ferocious Bite", "Maul", "Starfire", "Wrath", "Healing Touch" },
		iconSpellId = 16870,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_ManaBurn",
		art = "blizz_top_predatory", position = "TOP", color = { 0.34, 0.96, 0.48 },
		priority = 98, sound = "none", defaultEnabled = true,
	},
	{
		id = "dru_natures_grace",
		class = "DRUID", category = "proc", trigger = "buff",
		name = "Nature's Grace", nameTr = "Nature's Grace (Hızlı Cast)",
		desc = "Next spell cast time reduced by 0.5 sec.",
		descTr = "Sıradaki büyünün cast süresi 0.5 sn kısaldı.",
		spellIds = { 16886 },
		auraNames = { "Nature's Grace" },
		glowSpellIds = { 5176, 9912, 2912, 25298, 5185, 25297, 8936, 9858 },
		glowSpellNames = { "Wrath", "Starfire", "Healing Touch", "Regrowth" },
		iconSpellId = 16886,
		fallbackIcon = "Interface\\Icons\\Spell_Nature_NaturesBlessing",
		art = "blizz_nature", position = "LEFT", color = { 1.00, 0.82, 0.24 },
		priority = 88, sound = "none", defaultEnabled = true,
	},
	{
		id = "dru_combo_5",
		class = "DRUID", category = "reactive", trigger = "combo_points",
		name = "5 Combo Points (Cat)", nameTr = "5 Kombo Puanı (Kedi)",
		desc = "5 Combo Points — Ferocious Bite or Rip!",
		descTr = "5 Kombo Puanı — Ferocious Bite veya Rip kullan!",
		spellIds = { 22568 },
		auraNames = { "Ferocious Bite" },
		glowSpellIds = { 22568, 22827, 22828, 22829, 31018, 1079, 9492, 9493, 9752, 9894, 9896 },
		glowSpellNames = { "Ferocious Bite", "Rip" },
		minStacks = 5, maxStacks = 5,
		iconSpellId = 22568,
		fallbackIcon = "Interface\\Icons\\Ability_Druid_FerociousBite",
		art = "blizz_top_berserk", position = "BOTTOM", color = { 1.00, 0.52, 0.18 },
		priority = 86, sound = "none", defaultEnabled = true,
	},

	-- ==================== SHAMAN (6 verified Forever / Era procs) ====================
	{
		id = "sha_maelstrom",
		class = "SHAMAN", category = "proc", trigger = "buff",
		name = "Maelstrom Weapon (5 Stacks)", nameTr = "Maelstrom Weapon (5 Yük)",
		desc = "5 Maelstrom stacks — instant Lightning Bolt, Chain Lightning or Heal!",
		descTr = "5 Maelstrom yükü — anında Lightning Bolt, Chain Lightning veya Heal!",
		spellIds = { 408505, 53817 },
		auraNames = { "Maelstrom Weapon" },
		freeInstantSpellId = 403,
		glowSpellIds = { 403, 529, 548, 915, 943, 6041, 10391, 10392, 15207, 15208, 421, 930, 2860, 10605, 8004, 10468, 331, 25357 },
		glowSpellNames = { "Lightning Bolt", "Chain Lightning", "Lesser Healing Wave", "Healing Wave" },
		minStacks = 5, maxStacks = 5,
		iconSpellId = 421,
		fallbackIcon = "Interface\\Icons\\Spell_Shaman_MaelstromWeapon",
		art = "blizz_whitetiger", position = "BOTH", color = { 0.22, 0.78, 1.00 },
		estDuration = 30,
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "sha_stormstrike_debuff",
		class = "SHAMAN", category = "reactive", trigger = "target_debuff",
		name = "Stormstrike (+20% Nature)", nameTr = "Stormstrike (+%20 Doğa Hasarı)",
		desc = "Your Stormstrike debuff is active on target — Earth Shock & Lightning deal +20%!",
		descTr = "Hedefte Stormstrike var — Earth Shock ve Lightning +%20 fazla vurur!",
		spellIds = { 17364, 27775 },
		auraNames = { "Stormstrike" },
		glowSpellIds = { 8042, 8044, 8045, 8046, 10412, 10413, 10414, 403, 15208, 421, 10605 },
		glowSpellNames = { "Earth Shock", "Lightning Bolt", "Chain Lightning" },
		mineOnly = true,
		iconSpellId = 17364,
		fallbackIcon = "Interface\\Icons\\Ability_Shaman_Stormstrike",
		art = "blizz_top_predatory", position = "BOTTOM", color = { 1.00, 0.80, 0.22 },
		priority = 96, sound = "none", defaultEnabled = true,
	},
	{
		id = "sha_flame_shock_lvb",
		class = "SHAMAN", category = "reactive", trigger = "target_debuff",
		name = "Flame Shock -> Lava Burst", nameTr = "Flame Shock -> Lava Burst",
		desc = "Your Flame Shock is on target — Lava Burst empowered / guaranteed bonus!",
		descTr = "Hedefte Flame Shock aktif — Lava Burst güçlendirildi!",
		spellIds = { 8050, 8052, 8053, 10447, 10448, 29228, 25457, 49233 },
		auraNames = { "Flame Shock" },
		glowSpellIds = { 51505, 408490 },
		glowSpellNames = { "Lava Burst" },
		mineOnly = true,
		iconSpellId = 8050,
		fallbackIcon = "Interface\\Icons\\Spell_Fire_FlameShock",
		art = "blizz_fire", position = "RIGHT", color = { 1.00, 0.44, 0.14 },
		priority = 95, sound = "none", defaultEnabled = false,
	},
	{
		id = "sha_em_ns",
		class = "SHAMAN", category = "proc", trigger = "buff",
		name = "Elemental Mastery / Nature's Swiftness", nameTr = "Elemental Mastery / Nature's Swiftness",
		desc = "Guaranteed crit or instant cast active!",
		descTr = "Kesin kritik veya anında cast aktif!",
		spellIds = { 16166, 16188 },
		auraNames = { "Elemental Mastery", "Nature's Swiftness" },
		glowSpellIds = { 421, 10605, 403, 15208, 331, 25357 },
		glowSpellNames = { "Chain Lightning", "Lightning Bolt", "Healing Wave" },
		iconSpellId = 16166,
		fallbackIcon = "Interface\\Icons\\Spell_Nature_WispHeal",
		art = "blizz_top_stars", position = "TOP", color = { 0.30, 0.96, 0.56 },
		outerOffset = 0.48,
		noTimer = true,
		priority = 94, sound = "none", defaultEnabled = true,
	},
	{
		id = "sha_clearcasting",
		class = "SHAMAN", category = "proc", trigger = "buff",
		name = "Elemental Focus (Clearcasting)", nameTr = "Elemental Focus (Clearcasting)",
		desc = "Next damage spell costs reduced/zero mana.",
		descTr = "Sıradaki hasar büyüsü mana tasarrufu sağlar.",
		spellIds = { 16246 },
		auraNames = { "Clearcasting" },
		glowSpellIds = { 421, 10605, 403, 15208, 8042, 10414, 8050, 29228 },
		glowSpellNames = { "Chain Lightning", "Lightning Bolt", "Earth Shock", "Flame Shock" },
		iconSpellId = 16246,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_ManaBurn",
		art = "blizz_top_maelstrom", position = "TOP", color = { 0.80, 0.46, 1.00 },
		priority = 92, sound = "none", defaultEnabled = true,
	},
	{
		id = "sha_eye_of_the_storm",
		class = "SHAMAN", category = "proc", trigger = "buff",
		name = "Eye of the Storm (Focused Casting)", nameTr = "Eye of the Storm (Kesintisiz Cast)",
		desc = "Immune to spell pushback after being critically struck.",
		descTr = "Kritik darbe sonrası cast kesintisine karşı bağışıklık aktif.",
		spellIds = { 29063 },
		auraNames = { "Focused Casting", "Eye of the Storm" },
		glowSpellIds = { 403, 15208, 421, 10605, 331, 25357, 8004, 10468 },
		glowSpellNames = { "Lightning Bolt", "Chain Lightning", "Healing Wave", "Lesser Healing Wave" },
		iconSpellId = 29063,
		fallbackIcon = "Interface\\Icons\\Spell_Shadow_SoulLeech_2",
		art = "blizz_frost", position = "LEFT", color = { 1.00, 0.52, 0.18 },
		priority = 86, sound = "none", defaultEnabled = true,
	},

	-- ==================== PALADIN (7 verified Forever / Era procs) ====================
	{
		id = "pal_hammer_of_wrath",
		class = "PALADIN", category = "execute", trigger = "execute",
		name = "Hammer of Wrath (<20% HP)", nameTr = "Hammer of Wrath (<%20 Can)",
		desc = "Target below 20% HP — throw Hammer of Wrath!",
		descTr = "Hedef %20 can altında — Hammer of Wrath fırlat!",
		spellIds = { 24275, 24274, 24239 },
		auraNames = { "Hammer of Wrath" },
		glowSpellIds = { 24275, 24274, 24239 },
		glowSpellNames = { "Hammer of Wrath" },
		hpThreshold = 20,
		usableAtLowHealth = true,
		iconSpellId = 24275,
		fallbackIcon = "Interface\\Icons\\Ability_ThunderClap",
		art = "blizz_top_handlight", position = "TOP", color = { 1.00, 0.82, 0.24 },
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "pal_infusion_of_light",
		class = "PALADIN", category = "proc", trigger = "buff",
		name = "Infusion of Light", nameTr = "Infusion of Light (Hızlı Heal)",
		desc = "Holy Shock crit — instant Flash of Light or faster Holy Light!",
		descTr = "Holy Shock kritiği — anında Flash of Light veya hızlı Holy Light!",
		spellIds = { 437063, 54149, 53672 },
		auraNames = { "Infusion of Light" },
		glowSpellIds = { 19750, 19943, 635, 25292 },
		glowSpellNames = { "Flash of Light", "Holy Light" },
		iconSpellId = 19750,
		fallbackIcon = "Interface\\Icons\\Ability_Paladin_InfusionofLight",
		art = "blizz_holy", position = "BOTH", color = { 1.00, 0.78, 0.68 },
		estDuration = 15,
		priority = 96, sound = "none", defaultEnabled = true,
	},
	{
		id = "pal_unsealed_wrath",
		class = "PALADIN", category = "proc", trigger = "buff",
		name = "Unsealed Wrath (3 Stacks)", nameTr = "Unsealed Wrath (3 Yük Echo)",
		desc = "WoW Forever Seal Echo proc reached 3 stacks!",
		descTr = "WoW Forever Seal Echo proc'u 3 yüke ulaştı!",
		spellIds = { 1311703, 1311701, 1311704, 1311705, 1328198, 1328206 },
		talentIds = { 1310735 },
		auraNames = { "Echo of Command", "Echo of Fury", "Echo of Righteousness", "Echo of Justice", "Echo of Light", "Echo of Wisdom", "Unsealed Wrath" },
		glowSpellIds = { 20271, 879, 20473 },
		glowSpellNames = { "Judgement", "Exorcism", "Holy Shock" },
		minStacks = 3, maxStacks = 3,
		estDuration = 15,
		iconSpellId = 20271,
		fallbackIcon = "Interface\\Icons\\Ability_Paladin_ArtofWar",
		art = "blizz_artofwar", position = "BOTH", color = { 1.00, 0.86, 0.34 },
		outerOffset = 0.56,
		priority = 95, sound = "none", defaultEnabled = true,
	},
	{
		-- The rings of light around the paladin's hands.
		-- quiet: a buff that comes by itself and asks for nothing. Its picture is two thirds as big, inside of the
		-- others (Parser.quietPlace), with its charges only; it is not in the proc strip, the cursor or the statistics.
		-- talentIds: the passive talent that gives it. The game's Cooldown Manager knows the buff by that one.
		id = "pal_vengeance",
		class = "PALADIN", category = "proc", trigger = "buff",
		name = "Vengeance", nameTr = "Vengeance (Hasar Artışı)",
		desc = "Your critical strike raised your Physical and Holy damage. On WoW Forever it stacks up to 5 times.",
		descTr = "Kritik vuruşun Physical ve Holy hasarını artırdı. WoW Forever'da 5 yüke kadar birikir.",
		spellIds = { 20050, 20052, 20053, 20054, 20055 }, -- (Forever has the first one only)
		talentIds = { 20049, 20056, 20057, 20058, 20059 },
		auraNames = { "Vengeance" },
		glowSpellIds = {},
		glowSpellNames = {},
		maxStacks = 5,
		estDuration = 30,
		iconSpellId = 20050,
		fallbackIcon = "Interface\\Icons\\Ability_Racial_Avatar",
		art = "holy_runes", position = "BOTTOM", color = { 1.00, 0.72, 0.20 },
		keepArt = true, quiet = true,
		priority = 82, sound = "none", defaultEnabled = true,
	},
	{
		id = "pal_divine_favor",
		class = "PALADIN", category = "proc", trigger = "buff",
		name = "Divine Favor", nameTr = "Divine Favor (%100 Kritik Heal)",
		desc = "100% crit chance on next Holy heal!",
		descTr = "Sıradaki iyileştirme büyüsü %100 kritik!",
		spellIds = { 20216 },
		auraNames = { "Divine Favor" },
		glowSpellIds = { 635, 25292, 19750, 19943, 20473, 20930 },
		glowSpellNames = { "Holy Light", "Flash of Light", "Holy Shock" },
		iconSpellId = 20216,
		fallbackIcon = "Interface\\Icons\\Spell_Holy_Heal",
		art = "blizz_top_serendipity", position = "TOP", color = { 0.44, 0.88, 1.00 },
		outerOffset = 0.48,
		noTimer = true,
		priority = 92, sound = "none", defaultEnabled = true,
	},
	{
		-- The next swing uses it up. (Classic Era has no buff for it: nothing to show there.)
		id = "pal_reckoning",
		class = "PALADIN", category = "proc", trigger = "buff",
		name = "Reckoning", nameTr = "Reckoning (Ek Vuruş)",
		desc = "A block or a critical strike against you gave you extra attacks for your next swing, up to 4. WoW Forever only.",
		descTr = "Blok yapman ya da kritik yemen sıradaki vuruşuna ek vuruş verdi, en çok 4. Yalnızca WoW Forever'da.",
		spellIds = { 1326084 },
		talentIds = { 20177 },
		auraNames = { "Reckoning" },
		glowSpellIds = {},
		glowSpellNames = {},
		maxStacks = 4,
		noTimer = true,
		iconSpellId = 1326084,
		fallbackIcon = "Interface\\Icons\\Spell_Holy_BlessingOfStrength",
		art = "blizz_top_gale", position = "TOP", color = { 1.00, 0.92, 0.66 },
		keepArt = true, quiet = true,
		priority = 80, sound = "none", defaultEnabled = true,
	},
	{
		id = "pal_exorcism_target",
		class = "PALADIN", category = "reactive", trigger = "target_type",
		name = "Exorcism (Undead / Demon)", nameTr = "Exorcism (Undead / Demon)",
		desc = "Target is Undead or Demon and Exorcism is usable.",
		descTr = "Hedef Undead veya Demon — Exorcism kullanılabilir!",
		spellIds = { 879, 5614, 5615, 10312, 10313, 10314 },
		auraNames = { "Exorcism" },
		glowSpellIds = { 879, 5614, 5615, 10312, 10313, 10314 },
		glowSpellNames = { "Exorcism" },
		creatureTypes = {
			"Undead", "Demon",
			"Untoter", "Dämon",
			"Mort-vivant", "Démon",
			"No-muerto", "Demonio",
			"Morto-vivo", "Demônio",
			"Non Morto", "Demone",
			"Нежить", "Демон",
			"언데드", "악마",
			"亡灵", "恶魔", "不死族", "惡魔",
		},
		iconSpellId = 879,
		fallbackIcon = "Interface\\Icons\\Spell_Holy_Excorcism_02",
		art = "blizz_top_impact", position = "BOTTOM", color = { 1.00, 0.48, 0.16 },
		keepArt = true, -- (a set would give it Divine Favor's picture)
		priority = 84, sound = "none", defaultEnabled = true,
	},
	{
		-- kept: a buff you keep up, not a proc. Its frame has the icon of whichever of the auras is on you; sets leave it
		-- alone, and it is not in the proc strip, the cursor or the statistics.
		id = "pal_seal",
		class = "PALADIN", category = "proc", trigger = "buff", kept = true,
		name = "Active Seal", nameTr = "Açık Mühür (Seal)",
		desc = "Whichever Seal is on you: its icon in a frame, with the seconds that are left. It is calm while there is time, so you do not waste mana, and lights up for its last seconds (5, or as many as you choose below): press it again now. The Seal's button on your bars lights up with it.",
		descTr = "Üzerinde hangi mühür (Seal) varsa: çerçevede onun simgesi ve kalan süresi. Süre varken sakin durur, boşuna mana harcamazsın; son saniyelerinde (5, ya da aşağıda seçtiğin kadar) parlar: şimdi yenile. Çubuklarındaki mühür tuşu da onunla birlikte parlar.",
		pressAgain = 5,
		againSpells = { -- (spellIds, auraNames and againRules are made of it, below)
			{ "Seal of Righteousness", 20154, 21084, 20287, 20288, 20289, 20290, 20291, 20292, 20293 },
			{ "Seal of the Crusader", 21082, 20162, 20305, 20306, 20307, 20308 },
			{ "Seal of Command", 20375, 20915, 20918, 20919, 20920 },
			{ "Seal of Fury", 20163, 20419, 20421, 20422, 20423, 1311649, 1311656 },
			{ "Seal of Justice", 20164 },
			{ "Seal of Light", 20165, 20347, 20348, 20349 },
			{ "Seal of Wisdom", 20166, 20356, 20357 },
			{ "Seal of Martyrdom", 407798 },
		},
		glowSpellIds = {},
		glowSpellNames = {},
		iconSpellId = 20154,
		fallbackIcon = "Interface\\Icons\\Ability_ThunderBolt",
		art = "icon_light", position = "BOTTOM", color = { 1.00, 0.86, 0.34 },
		estDuration = 30,
		priority = 20, sound = "none", defaultEnabled = false,
	},

	-- ==================== HUNTER (3 verified Forever / Era procs) ====================
	{
		id = "hun_counterattack",
		class = "HUNTER", category = "reactive", trigger = "reactive",
		name = "Counterattack", nameTr = "Counterattack (Parry Tepkisi)",
		desc = "Parried an attack — 5s Counterattack root window!",
		descTr = "Saldırıyı savuşturdun — 5 sn Counterattack penceresi!",
		spellIds = { 19306, 20909, 20910 },
		auraNames = { "Counterattack" },
		glowSpellIds = { 19306, 20909, 20910 },
		glowSpellNames = { "Counterattack" },
		combatEvents = { playerParry = true },
		window = 5.0,
		iconSpellId = 19306,
		fallbackIcon = "Interface\\Icons\\Ability_Warrior_Challange",
		art = "blizz_nature", position = "BOTH", color = { 0.58, 0.94, 0.34 },
		priority = 100, sound = "none", defaultEnabled = true,
	},
	{
		id = "hun_mongoose_bite",
		class = "HUNTER", category = "reactive", trigger = "reactive",
		name = "Mongoose Bite", nameTr = "Mongoose Bite (Dodge / Expose Prey)",
		desc = "Dodged an attack or Expose Prey procced — Mongoose Bite ready!",
		descTr = "Saldırıdan kaçındın veya Expose Prey açıldı — Mongoose Bite hazır!",
		spellIds = { 1495, 14269, 14270, 14271 },
		auraNames = { "Mongoose Bite" },
		glowSpellIds = { 1495, 14269, 14270, 14271 },
		glowSpellNames = { "Mongoose Bite" },
		combatEvents = { playerDodge = true },
		window = 5.0,
		iconSpellId = 1495,
		fallbackIcon = "Interface\\Icons\\Ability_Hunter_SwiftStrike",
		art = "blizz_feral", position = "LEFT", color = { 0.48, 0.88, 0.34 },
		priority = 96, sound = "none", defaultEnabled = true,
	},
	{
		id = "hun_quick_shots",
		class = "HUNTER", category = "proc", trigger = "buff",
		name = "Rapid Killing / Quick Shots", nameTr = "Rapid Killing / Quick Shots",
		desc = "Empowered Aimed Shot, Arcane Shot or Multi-Shot proc active.",
		descTr = "Güçlendirilmiş Aimed Shot, Arcane Shot veya Multi-Shot aktif.",
		spellIds = { 415407, 6150 },
		auraNames = { "Rapid Killing", "Quick Shots" },
		glowSpellIds = { 19434, 20900, 20901, 20902, 20903, 20904, 3044, 14287, 2643 },
		glowSpellNames = { "Aimed Shot", "Arcane Shot", "Multi-Shot" },
		iconSpellId = 19434,
		fallbackIcon = "Interface\\Icons\\Ability_Warrior_InnerRage",
		art = "blizz_top_marksman", position = "TOP", color = { 0.78, 0.96, 0.36 },
		estDuration = 20,
		priority = 86, sound = "none", defaultEnabled = true,
	},

	-- ==================== ALL CLASSES / RACIALS / ENCHANTS (5 verified) ====================
	{
		id = "all_elunes_light",
		class = "ALL", category = "proc", trigger = "buff",
		name = "Elune's Light", nameTr = "Elune's Light (Kritik Proc)",
		desc = "WoW Forever racial crit burst proc active!",
		descTr = "WoW Forever ırksal kritik burst penceresi aktif!",
		spellIds = { 460001 },
		auraNames = { "Elune's Light" },
		glowSpellIds = {},
		glowSpellNames = {},
		fallbackIcon = "Interface\\Icons\\Spell_Arcane_StarFire",
		art = "blizz_top_stars", position = "TOP", color = { 0.74, 0.88, 1.00 },
		priority = 78, sound = "none", defaultEnabled = true,
	},
	{
		id = "all_revelation",
		class = "ALL", category = "proc", trigger = "buff",
		name = "Revelation (Weapon Enchant)", nameTr = "Revelation (Silah Büyüsü)",
		desc = "WoW Forever Revelation weapon enchant crit proc active!",
		descTr = "WoW Forever Revelation silah büyüsü kritik proc'u aktif!",
		spellIds = { 1248808, 1323392, 1323377, 1323400, 1323418, 1323419, 1323410 },
		auraNames = { "Revelation" },
		glowSpellIds = {},
		glowSpellNames = {},
		iconSpellId = 1248808,
		fallbackIcon = "Interface\\Icons\\Spell_Holy_MindVision",
		art = "blizz_top_handlight", position = "TOP", color = { 1.00, 0.88, 0.42 },
		outerOffset = 0.48,
		priority = 77, sound = "none", defaultEnabled = true,
	},
	{
		id = "all_insight",
		class = "ALL", category = "proc", trigger = "buff",
		name = "Insight (Weapon Enchant)", nameTr = "Insight (Silah Büyüsü)",
		desc = "WoW Forever Insight weapon enchant mana-surge proc active!",
		descTr = "WoW Forever Insight silah büyüsü mana proc'u aktif!",
		spellIds = { 1299796 },
		auraNames = { "Insight" },
		glowSpellIds = {},
		glowSpellNames = {},
		iconSpellId = 1299796,
		fallbackIcon = "Interface\\Icons\\Spell_Arcane_ManaTap",
		art = "blizz_clearcast", position = "LEFT", color = { 0.46, 0.82, 1.00 },
		outerOffset = 0.56,
		priority = 76, sound = "none", defaultEnabled = true,
	},
	{
		id = "all_bloodlust",
		class = "ALL", category = "burst", trigger = "buff",
		name = "Bloodlust / Heroism", nameTr = "Bloodlust / Heroism",
		desc = "Party/Raid haste burst active!",
		descTr = "Grup/Raid hız burst'ü aktif!",
		spellIds = { 2825, 32182 },
		auraNames = { "Bloodlust", "Heroism" },
		glowSpellIds = {},
		glowSpellNames = {},
		iconSpellId = 2825,
		fallbackIcon = "Interface\\Icons\\Spell_Nature_BloodLust",
		art = "blizz_top_impact", position = "TOP", color = { 1.00, 0.28, 0.22 },
		priority = 75, sound = "none", defaultEnabled = false,
	},
	{
		id = "all_crusader",
		class = "ALL", category = "proc", trigger = "buff",
		name = "Crusader (Weapon Enchant)", nameTr = "Crusader (Silah Büyüsü)",
		desc = "Your weapon's Crusader is up: Holy Strength, 15 seconds. With it on both weapons each has a frame and seconds of its own. WoW Forever's Grand Crusader, Grand Inquisitor, Grand Arcanist and Grand Sorcerer too.",
		descTr = "Silahındaki Crusader patladı: Holy Strength, 15 saniye. İki silahında da varsa her birinin kendi çerçevesi ve saniyesi olur. WoW Forever'ın Grand Crusader, Grand Inquisitor, Grand Arcanist ve Grand Sorcerer büyüleri de burada.",
		spellIds = { 20007, 1231124, 1232169, 1231138, 1231162 },
		auraNames = { "Holy Strength", "Righteous Strength", "Righteous Inquisition", "Righteous Fire", "Righteous Blasting" },
		-- each: the buff can be there twice, once from each weapon, with its own time. Each has a frame (Parser.twinPlace).
		each = true,
		glowSpellIds = {},
		glowSpellNames = {},
		iconSpellId = 20007,
		fallbackIcon = "Interface\\Icons\\Spell_Holy_BlessingOfStrength",
		estDuration = 15,
		art = "icon_light", position = "TOP", color = { 1.00, 0.90, 0.48 },
		priority = 79, sound = "none", defaultEnabled = true,
	},
}

-- A buff you keep up, whose button on the bars lights up too when it is time to press it again. The button is that of the
-- one spell that is on you, so each spell of `againSpells` ({ name, IDs }) has a small rule of its own for it. They are in no
-- list of rules: the player has one rule, with its settings (Parser.effectiveRule reads them, AuraEngine's ruleNow).
for _, r in ipairs(ns.RULES) do
	if r.againSpells then
		r.spellIds, r.auraNames, r.againRules = {}, {}, {}
		for i, spell in ipairs(r.againSpells) do
			local ids = {}
			for k = 2, #spell do
				ids[k - 1] = spell[k]
				r.spellIds[#r.spellIds + 1] = spell[k]
			end
			r.auraNames[i] = spell[1]
			r.againRules[i] = {
				id = r.id .. "_again" .. i, againOf = r.id, class = r.class, category = r.category, trigger = r.trigger, kept = r.kept,
				name = spell[1], spellIds = ids, auraNames = { spell[1] }, glowSpellIds = ids, glowSpellNames = { spell[1] },
				color = r.color, position = "NONE", estDuration = r.estDuration, pressAgain = r.pressAgain, priority = r.priority,
				defaultEnabled = r.defaultEnabled,
			}
		end
	end
end

function ns.setPressAgain(seconds)
	for _, r in ipairs(ns.RULES) do
		if r.againRules and r.pressAgain ~= seconds then
			r.pressAgain = seconds
			for _, one in ipairs(r.againRules) do one.pressAgain = seconds end
			ns.Parser.forgetRule(r)
		end
	end
end

ns.RULE_BY_ID = {}
for _, r in ipairs(ns.RULES) do ns.RULE_BY_ID[r.id] = r end

-- Default SavedVariables structure.
-- The shield bar (Shield.lua). `on`: the classes that have it without asking; the others can switch it on.
ns.SHIELD_BAR = { id = "shield", w = 84, h = 168, name = "Shield Bar", nameTr = "Kalkan Çubuğu", on = { MAGE = true, PRIEST = true },
	icons = { MAGE = 13033, WARLOCK = 11740, ALL = 10901 } }
-- Its picture for a class, until the player picks another
ns.SHIELD_ART = { MAGE = "frost", WARLOCK = "blizz_violet", PALADIN = "blizz_sun", WARRIOR = "blizz_holy", ALL = "blizz_crusader" }
-- The spells that put a shield on their caster: { class, lasts = seconds, ally = it can also go to someone else, spell IDs }.
-- `main`: the shield its class goes by. One with `extra` on top of it does not change what 100% is.
-- Not Mana Shield: WoW Forever does not count it among the absorbs, so there is no amount to show.
ns.SHIELD_LIST = {
	{ class = "MAGE", lasts = 60, main = true, 11426, 13031, 13032, 13033 }, -- Ice Barrier
	{ class = "MAGE", lasts = 30, extra = true, 543, 8457, 8458, 10223, 10225 }, -- Fire Ward
	{ class = "MAGE", lasts = 30, extra = true, 6143, 8461, 8462, 10177, 28609 }, -- Frost Ward
	{ class = "PRIEST", lasts = 30, ally = true, 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 }, -- Power Word: Shield
	{ class = "WARLOCK", lasts = 30, 6229, 11739, 11740, 28610 }, -- Shadow Ward
	{ class = "WARLOCK", lasts = 30, 7812, 19438, 19440, 19441, 19442, 19443 }, -- Sacrifice (the Voidwalker casts it)
	{ class = "PALADIN", lasts = 8, 1311015 }, -- Templar's Bulwark
}
ns.SHIELD_SPELLS = {} -- [spell ID] = its line
for _, spell in ipairs(ns.SHIELD_LIST) do
	for _, id in ipairs(spell) do ns.SHIELD_SPELLS[id] = spell end
end

-- Potions and items whose shield is in the total too
ns.ITEM_ABSORBS = {} -- [spell ID] = the schools it absorbs, as the game adds them up: 1 physical, 2 Holy, 4 Fire, 8 Nature, 16 Frost, 32 Shadow, 64 Arcane
for schools, list in pairs({
	[2] = { 7245, 7246, 7247, 7248, 7249, 17545 }, -- Holy Protection
	[4] = { 7230, 7231, 7232, 7233, 7234, 12561, 17543, 29432, 1220538 }, -- Fire
	[8] = { 7250, 7251, 7252, 7253, 7254, 17546 }, -- Nature
	[16] = { 7236, 7237, 7238, 7239, 7240, 17544 }, -- Frost
	[32] = { 7235, 7241, 7242, 7243, 7244, 17548 }, -- Shadow
	[64] = { 17549 }, -- Arcane
	[127] = { 23506, 26467, 26470 }, -- Aura of Protection, Persistent Shield
}) do
	for _, id in ipairs(list) do ns.ITEM_ABSORBS[id] = schools end
end
ns.MANA_SHIELD = { [1463] = true, [8494] = true, [8495] = true, [10191] = true, [10192] = true, [10193] = true }

-- The bars of single buffs (Bars.lua). They empty with the time (`lasts` seconds) or with the `charges`, or with the amount a
-- ward still absorbs where the game tells it (`school`: the damage it takes, 4 Fire, 16 Frost).
-- `uncounted`: it takes blows that hurt, and the game does not count it among the absorbs.
-- `side` and `art`: until the player picks others. `art` is one that no proc and no other bar of the class has; `eraArt`:
-- where our stand-in for it in Classic Era is taken, the one it has there. `on = false`: only when asked for. `forever`: not in Classic Era.
ns.BARS = {
	{
		id = "bar_fire_ward", class = "MAGE", name = "Fire Ward", nameTr = "Fire Ward",
		desc = "Absorbs Fire damage for 30 seconds.", descTr = "30 saniye boyunca ateş hasarını emer.",
		spellIds = { 10225, 10223, 8458, 8457, 543 }, fallbackIcon = "Interface\\Icons\\Spell_Fire_FireArmor",
		lasts = 30, school = 4, art = "blizz_phoenix", eraArt = "blade",
	},
	{
		id = "bar_frost_ward", class = "MAGE", name = "Frost Ward", nameTr = "Frost Ward",
		desc = "Absorbs Frost damage for 30 seconds.", descTr = "30 saniye boyunca buz hasarını emer.",
		spellIds = { 28609, 10177, 8462, 8461, 6143 }, fallbackIcon = "Interface\\Icons\\Spell_Frost_FrostWard",
		lasts = 30, school = 16, art = "blizz_icecrack", eraArt = "lightning",
	},
	{
		id = "bar_mana_shield", class = "MAGE", name = "Mana Shield", nameTr = "Mana Shield",
		desc = "Absorbs physical damage with your mana for 60 seconds.", descTr = "60 saniye boyunca fiziksel hasarı mananla emer.",
		spellIds = { 10193, 10192, 10191, 8495, 8494, 1463 }, fallbackIcon = "Interface\\Icons\\Spell_Shadow_DetectLesserInvisibility",
		lasts = 60, uncounted = true, art = "blizz_violet", side = "LEFT",
	},
	{
		id = "bar_ice_block", class = "MAGE", name = "Ice Block", nameTr = "Ice Block",
		desc = "You are in a block of ice for 10 seconds.", descTr = "10 saniye buz kütlesinin içindesin.",
		spellIds = { 11958 }, fallbackIcon = "Interface\\Icons\\Spell_Frost_Frost",
		lasts = 10, art = "blizz_moon",
	},
	{
		id = "bar_inner_fire", class = "PRIEST", name = "Inner Fire", nameTr = "Inner Fire",
		desc = "The charges that are left, of 20.", descTr = "20 yükten kaç tanesi kaldı.",
		spellIds = { 10952, 10951, 1006, 602, 7128, 588 }, fallbackIcon = "Interface\\Icons\\Spell_Holy_InnerFire",
		charges = 20, art = "blizz_sun", on = false,
	},
	{
		id = "bar_holy_shield", class = "PALADIN", name = "Holy Shield", nameTr = "Holy Shield",
		desc = "The blocks that are left, of 4.", descTr = "4 bloktan kaç tanesi kaldı.",
		spellIds = { 20928, 20927, 20925, 1239570 }, fallbackIcon = "Interface\\Icons\\Spell_Holy_BlessingOfProtection",
		charges = 4, lasts = 10, art = "blizz_crusader", eraArt = "lightning",
	},
	{
		id = "bar_divine_shield", class = "PALADIN", name = "Divine Shield, Protection", nameTr = "Divine Shield, Protection",
		desc = "Divine Shield, Divine Protection or Blessing of Protection on you.", descTr = "Üzerindeki Divine Shield, Divine Protection ya da Blessing of Protection.",
		spellIds = { 642, 1020, 498, 5573, 1022, 5599, 10278 }, fallbackIcon = "Interface\\Icons\\Spell_Holy_DivineIntervention",
		lasts = 12, art = "blizz_daybreak", eraArt = "solarlunar", side = "LEFT",
	},
	{
		id = "bar_lightning_shield", class = "SHAMAN", name = "Lightning / Water Shield", nameTr = "Lightning / Water Shield",
		desc = "The orbs that are left, of 3.", descTr = "3 küreden kaç tanesi kaldı.",
		spellIds = { 10432, 10431, 8134, 945, 905, 325, 324, 408510 }, fallbackIcon = "Interface\\Icons\\Spell_Nature_LightningShield",
		charges = 3, art = "blizz_stormvein", eraArt = "solarlunar",
	},
	{
		id = "bar_earth_shield", class = "SHAMAN", name = "Earth Shield", nameTr = "Earth Shield",
		desc = "The charges that are left on you, of 9.", descTr = "Üzerindeki 9 yükten kaç tanesi kaldı.",
		spellIds = { 408514 }, fallbackIcon = "Interface\\Icons\\Spell_Nature_SkinofEarth",
		charges = 9, art = "blizz_brew", side = "LEFT", forever = true,
	},
	{
		id = "bar_shield_block", class = "WARRIOR", name = "Shield Block", nameTr = "Shield Block",
		desc = "The time that is left of it.", descTr = "Ne kadar süresi kaldı.",
		spellIds = { 2565 }, fallbackIcon = "Interface\\Icons\\Ability_Defend",
		lasts = 7, art = "blizz_daybreak", eraArt = "lightning",
	},
	{
		id = "bar_shield_wall", class = "WARRIOR", name = "Shield Wall", nameTr = "Shield Wall",
		desc = "The time that is left of it.", descTr = "Ne kadar süresi kaldı.",
		spellIds = { 871 }, fallbackIcon = "Interface\\Icons\\Ability_Warrior_ShieldWall",
		lasts = 12, art = "blizz_crusader", side = "LEFT",
	},
	{
		id = "bar_evasion", class = "ROGUE", name = "Evasion", nameTr = "Evasion",
		desc = "The time that is left of it.", descTr = "Ne kadar süresi kaldı.",
		spellIds = { 5277 }, fallbackIcon = "Interface\\Icons\\Spell_Shadow_ShadowWard",
		lasts = 15, art = "blizz_whitetiger",
	},
	{
		id = "bar_barkskin", class = "DRUID", name = "Barkskin", nameTr = "Barkskin",
		desc = "The time that is left of it.", descTr = "Ne kadar süresi kaldı.",
		spellIds = { 22812 }, fallbackIcon = "Interface\\Icons\\Spell_Nature_StoneClawTotem",
		lasts = 15, art = "blizz_jade", eraArt = "felfire",
	},
	{
		id = "bar_frenzied_regeneration", class = "DRUID", name = "Frenzied Regeneration", nameTr = "Frenzied Regeneration",
		desc = "The time that is left of it.", descTr = "Ne kadar süresi kaldı.",
		spellIds = { 22842 }, fallbackIcon = "Interface\\Icons\\Ability_BullRush",
		lasts = 10, art = "blizz_claws", eraArt = "blade", side = "LEFT",
	},
	{
		id = "bar_deterrence", class = "HUNTER", name = "Deterrence", nameTr = "Deterrence",
		desc = "The time that is left of it.", descTr = "Ne kadar süresi kaldı.",
		spellIds = { 19263 }, fallbackIcon = "Interface\\Icons\\Ability_Whirlwind",
		lasts = 10, art = "blizz_whitetiger",
	},
}
for _, bar in ipairs(ns.BARS) do
	bar.ids = {}
	for _, id in ipairs(bar.spellIds) do bar.ids[id] = true end
end

ns.DEFAULTS = {
	enabled = true,
	lang = "en",
	realLetters = false,
	combatOnly = false,
	keptInFight = false,        -- the buffs you keep up (a paladin's Seal, rule.kept) show in a fight only
	sealAgain = 5,              -- a Seal lights up so many seconds before its end (3, 5, 10)
	sealCountdown = true,       -- the button of the Seal that is on counts down to that moment (Glow.lua)
	keepUp = {                  -- the same on a warrior's, a rogue's and a shaman's buttons (KeepUp.lua)
		shout = { on = true, again = 10 },
		slice = { on = true, again = 3 },
		totem = { on = true, again = 5 },
	},
	sealLock = false,           -- its key casts nothing until then (KeyLock.lua)
	sealLockKey = "ALT",        -- held: it casts all the same ("SHIFT", "CTRL")
	sealLockWarn = true,        -- a press that did nothing says why
	showBurst = true,
	-- Overlay settings
	overlayEnabled = true,
	overlayDrain = true,        -- timed depleting energy arc effect as remaining duration shrinks!
	overlayScale = 1.0,         -- the size of the whole group: pictures, gaps and countdowns (also Edit Mode's Size)
	overlayScaleBase = 1.0,     -- the Scale that overlaySpread and timerSize were chosen at (Parser.overlaySize)
	overlayAlpha = 0.90,
	overlayOffsetX = 0,         -- the group's place from the middle of the screen, set in Edit Mode only
	overlayOffsetY = 0,
	overlayPlaces = {},         -- [Edit Mode layout name] = { x, y, strip, own, rows, side, barSides }: the two offsets above, stripPos, ownPlaces, barRows and the sides of the bars there
	-- { x, y, strip, own, rows, side, barSides } also has `pictures` and `apart`: picturePlaces and sidesApart there
	sidePictures = "BOTH",      -- the procs for both sides: "BOTH", or all of them only on the "LEFT" or the "RIGHT"
	picturePlaces = {},         -- [LEFT, RIGHT, TOP or BOTTOM] = { x, y }: where its pictures were put, from the middle of the group at size 100% (Parser.picturePlace)
	pictureSizes = {},          -- [the same] = their size; nil: the group's
	sidesApart = false,         -- the left and the right pictures are moved one by one; else the other side mirrors the one that is moved
	editLocked = false,         -- one box in Edit Mode for everything: pictures, bars and frames move together
	ownPlaces = {},             -- [rule id, bar id or "shield"] = { x, y }: where a frame with a buff's icon was put (Parser.ownPlace); nil: with the group
	ownSizes = {},              -- [rule id] = its size; nil: the group's. ["bars"]: of all bars in the row
	overlaySpread = 128,
	cameraFollow = true,        -- the pictures and bars grow outward as the camera comes near (Camera.lua)
	cameraFrom = 9,             -- from this distance on (yards)
	mountLift = 45,             -- so much higher on a mount, above its body (px at 100%)
	cameraIndoors = true,       -- somewhat further out under a roof, where walls push the camera nearer
	endEffect = "star",         -- how a frame with a buff's icon goes (ns.END_EFFECTS)
	showTimer = true,
	timerSize = 22,             -- bold countdown font size in px (14..40) across AuraEngine & Overlay
	showStacks = true,
	showKeybind = true,
	urgencySeconds = 2.5,
	-- Action Bar Glow settings
	glowEnabled = true,
	glowStyle = "ants", -- "ants" | "sparkle" | "pulse" | "brackets" | "pixel" | "bar"
	glowPips = true,    -- show distinct mini color gems when 2-3 procs stack on the same button
	-- The icons of the procs that are up: "game" (its Cooldown Manager; without one: "own") | "own" (the strip below, the
	-- game's are hidden) | "off" (neither)
	procIcons = "game",
	-- Floating Active Proc Strip (crisp pixel presets, no SetScale blur)
	stripSize = "medium", -- "small" | "medium" | "large"
	stripAlign = "CENTER", -- "LEFT" | "CENTER" | "RIGHT": where the icons stand in the strip (set in Edit Mode)
	stripPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -135 },
	-- Shield bar (WoW Forever): [class] = on / off and [class] = picture; nil: ns.SHIELD_BAR.on and ns.SHIELD_ART
	shieldClasses = {},
	shieldArt = {},
	shieldSide = "LEFT", -- "LEFT" | "RIGHT"
	shieldText = true,   -- the amount under it, and the number under the other bars
	bars = {},           -- [ns.BARS id] = { on, art, side }; what is nil is as ns.BARS says
	barRows = {},        -- [LEFT or RIGHT] = { x, y }: where the first bar of that side was put, the others are behind it (Parser.barInRow);
	-- nil: with the group. A bar with a place of its own in ownPlaces is not in the row.
	barIcons = true,     -- the buff's icon under its bar, where the game does not show one (Bars.showsIcons)
	barTime = false,     -- where it does: the seconds that are left, under the number
	-- Sound settings (off by default so WoW's original spell proc sounds play untouched)
	soundEnabled = false,
	soundThrottle = 1.2,
	-- Mouse Cursor HUD settings (unified across all classes/characters unless user explicitly picks class_auto)
	cursorEnabled = true,
	cursorStyle = "comet_star", -- 14 options: "comet_star", "nova_flare", "rune_ring", ..., "trail_only", "class_auto"
	cursorSparkleCore = true,   -- glowing shooting-star sparkle head right on the cursor tip!
	cursorTrail = "comet_star", -- 12 options: "off", "comet_star", "sparkle_dust", "rainbow_comet", "fire_ember", ...
	cursorTrailLength = "medium", -- "short" | "medium" | "long" | "hyper"
	cursorSize = "medium",      -- "small" | "medium" | "large" | "xlarge"
	cursorMode = "combat",      -- "combat" | "always" | "proc"
	cursorColorMode = "custom", -- "custom" (same across all classes) | "class"
	cursorCustomColor = { 0.45, 0.88, 1.00 },
	cursorAlpha = 0.85,
	cursorSpin = true,
	cursorProcReact = true,     -- flare into active proc color & boost pulse on proc!
	cursorGcd = true,           -- circular GCD / Cast progress sweep inside ring
	cursorHideOnMouselook = true, -- auto-hide while turning camera (RMB), dragging items/spells, AoE targeting, or World Map
	cursorIdleFade = true,      -- soft 32% out-of-combat alpha & smooth fade-out when mouse stays still out of combat
	-- UI / Minimap
	minimapShown = true,
	minimapAngle = 142,
	mainPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 },
	-- Per-rule overrides, user custom rules, and session/debug log
	rules = {},
	customRules = {},
	log = {},
}

-- Key binding labels (Esc > Key Bindings). Re-called at login once db.lang is loaded.
BINDING_HEADER_SPELLFOREVER = "Spell Forever"
function ns.setBindingNames()
	_G["BINDING_NAME_SPELLFOREVER_TOGGLE"] = ns.T(ns.L("Ayar penceresini aç / kapat", "Open / close Spell Forever window"))
	_G["BINDING_NAME_SPELLFOREVER_TEST"] = ns.T(ns.L("Canlı önizlemeyi aç / kapat", "Toggle live overlay preview"))
end
ns.setBindingNames()
