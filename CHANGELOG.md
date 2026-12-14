# Changelog

## 0.1.4

- **Native Secret-Safe `AuraContainer` Action Bar Glows (`AuraEngine.lua`, `Glow.lua`, `Core.lua`, `Parser.lua`):**
  - Added native zero-taint action bar glow frames directly inside Blizzard's `AuraContainer` slots (anchored strictly to `UIParent` coordinates, never parented to protected action buttons) so **Frost Nova**, **Frostbite**, **Freeze**, **Deep Freeze**, and all `AuraEngine`-tracked class buffs light up matching action bar buttons (*Ice Lance*, *Cone of Cold*, *Deep Freeze*, etc.) even when combat target debuffs or buffs are secret — and even if Blizzard Cooldown Manager is disabled.
  - Glows turn on the exact frame a target freezes and turn off the exact frame the freeze breaks, expires, or you switch targets; supports all 4 glow styles (*Blizzard Glow*, *Pixel Chase*, *Autocast Sparkle*, *Soft Pulse*) and **Glow Only** (`position = "NONE"` / `Show Overlays` off) mode, with automatic coordinate resync on bar/macro/spec/Edit Mode changes.
  - Preserved the vibrant luminous `ADD` glow frame (naturally bolder when overlapping procs like *Fingers of Frost* + *Frost Nova / Frostbite* fire together) while eliminating redundant server-glow + Lua double-stacking (`handledNativeGlow` and `coveredNames`).
- **WoW Forever Frost Shatter Spell IDs (`Data.lua`):**
  - Added WoW Forever trainer **Ice Lance** (`1240042`–`1240047`), **Cone of Cold** (`120`–`42931`), **Ring of Frost** (`82691`), and **Ice Nova** (`157997`) IDs; focused `mage_shatter_frozen` bar glows cleanly on *Ice Lance*, *Cone of Cold*, and *Deep Freeze*.

## 0.1.3

- **Preserve Original WoW Spell Proc Sounds by Default (`Data.lua`, `Core.lua`, `Parser.lua`, `UI.lua`):**
  - All 42 built-in class rules, dynamic server overlays, and newly added custom rules now default to `"none"` (**Original** / **Orijinal**), and `soundEnabled` defaults to `false` so WoW's native spell proc audio plays untouched out of the box.
  - Added a one-time `origProcSoundsV6` migration so existing saved profiles switch cleanly to original game sounds on `/reload`.
  - Optional extra alert chimes remain available per spell on the **Spells** tab (picking any non-Original sound on a rule automatically enables extra alerts only for that spell, while all other spells stay on Original game audio).

## 0.1.2

- **Crisp, Balanced Countdown Timers (`Templates.xml`, `AuraEngine.lua`, `Overlay.lua`, `UI.lua`):**
  - Replaced thin small countdown text with bold `FRIZQT__.TTF` `THICKOUTLINE` + drop shadow, `"s"` suffix (`12s`), and a soft-feathered dark obsidian `Timer_Pill.tga` halo so remaining durations stay effortlessly legible over any bright raid or dungeon background.
  - Added a live **Timer Size** (`14px`–`40px`, default `22px`) stepper on the **Display** tab that updates both native `AuraEngine` timers and Lua overlays immediately (with a one-time `timerSizeBalancedV5` rebalance for profiles that tested `32px`).
  - **Zero Side-Arc Badge Collisions:** Alternating side placement assigns Layer 1 side badges to the **Left** arc and Layer 2 side badges to the **Right** arc across both `Overlay.lua` and `AuraEngine.lua`, eliminating horizontal overlap when multiple side procs fire together; Top/Bottom crown timers sit snugly above/below the glowing arch crest.
  - **Clean Active Proc Strip Numerals:** Rebalanced strip tile timer, keybind, and stack fonts (`OUTLINE`) so corner keybinds and stacks never touch the centered countdown.
  - Suppressed empty timer pill backdrops on untimed next-spell buffs (*Presence of Mind*, *Inner Focus*, *Elemental Mastery / Nature's Swiftness*, *Divine Favor*).

## 0.1.1

- **Smart Blizzard-Compatible Mouse HUD (`CursorHUD.lua`, `UI.lua`):**
  - Automatically hides the Mouse HUD ring, cast/GCD sweep, and comet trail during **Right-Click mouselook** (`IsMouselooking()`), **Left-Click camera orbiting** on `WorldFrame`, **item/spell dragging** (`GetCursorInfo()`), **ground AoE spell targeting** (`SpellIsTargeting()`), and full-screen Blizzard panels (**World Map**, **Edit Mode**, **Flight Map / Taxi**, **Cinematics**) — with zero teleport streak when returning (`Hide on Mouselook, Drag & Map` toggle on the Mouse HUD tab).
  - **Soft Out-of-Combat Alpha & Smooth Idle Fade:** In *Always Visible* mode, dims smoothly to a subtle 32% alpha out of combat and fades out cleanly after 1.2s of stillness, blooming back to 100% the instant you enter combat, start casting, get a proc, or move your mouse (`Soft OOC & Idle Fade` toggle).
  - **Clean `FULLSCREEN` Layering:** Renders cleanly above all `MEDIUM`/`HIGH`/`DIALOG` windows (including the 14-Style & 12-Trail live pickers) while staying strictly below Blizzard `GameTooltip` (`TOOLTIP`) and dropdown menus (`FULLSCREEN_DIALOG`) so tooltip text is never covered.
  - **No Double-Star Stacking:** Hollow ring styles still show a refined subtle center sparkle accent while *Comet Starburst* and *Supernova Flare* render cleanly without stacking a second star on top.
- **2-Agent Adversarial Audit Fixes:**
  - Hardened Midnight secret-value ordering (`issecretvalue`/`issecrettable`/`canaccessvalue` checked before `type()` across `CursorHUD.lua` and `Core.lua`), OOC cast wake-up even when `cursorGcd = false`, automatic GCD/cast timestamp expiry (preventing 1-frame sweep flashes during mouselook), and smooth fade interpolation across `Core.evaluate()` refreshes.
  - Hardened `AuraEngine` lazy combat slot binding & mid-combat `/reload` recovery, throttled redundant OOC `targetContainer:UpdateAllAuras()` calls, synced zero-GC `Glow.lua` strata/level with third-party action bars (ElvUI/Bartender4/Dominos), closed `ArtPicker` cleanly on `UI.toggle()`/`UI.openTab()`, matched default `Frost` cursor swatch highlight, and synced `Move Strip` preview state with `/sf lock`.

## 0.1.0

- Initial release for WoW Forever (1.60.x, interface 16001) and Classic Era (1.15.x, interface 11509).
- **53-Overlay Visual Catalog & 4-Tab Visual Picker:** 30 authentic organic in-game Blizzard overlays via native `FileDataID` (default on WoW Forever, automatic `.tga` fallback on Classic Era) plus 23 custom Spell Forever VFX (13 Vertical Side Arcs + 10 Creative Horizontal Top/Bottom VFX). Any class can pick any overlay for any skill with live preview and orientation protection.
- **Native WoW Forever 1.60 / Midnight `AuraContainer` Engine (`Templates.xml` + `AuraEngine.lua`):** Secret-safe combat detection for both player buffs and target debuffs (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Top Arch), real-time `StatusBar` + `MaskTexture` duration draining (`Mask_V` / `Mask_H`), and dimmed `2 -> 1` spent-stack silhouettes for 2-charge procs like *Fingers of Frost* (`400670`/`400669`).
- **Safe Blizzard Cooldown Manager Auto-Hide:** Fades duplicate `BuffIconCooldownViewer` / `BuffBarCooldownViewer` icons via zero-taint `SetAlpha(0)` while active (auto-restores in Edit Mode or when disabled).
- **Streamlined 42-Rule Verified WoW Forever / Classic Era Database + 1-Click Spec Sets:** Audited every class against real WoW Forever 1.60 and Classic Era procs (zero dead Wrath/Cata bloat): Mage (8 real procs incl. *Hot Streak* cast-time ratio, *Fingers of Frost*, *Missile Barrage*, *Wake of Fire*, *Frozen Target Shatter*, *Clearcasting*, *Presence of Mind*, *Wit's End*) plus Warrior, Rogue (*Ghostly Strike*, *Riposte*, *Remorseless*, *5 CP*), Warlock, Priest (*Searing Light/Holy Purpose*, *Blackout*, *Inner Focus*, *Focused Casting*), Druid, Shaman (*Maelstrom Weapon*, *Eye of the Storm*, *Elemental Focus*), Paladin (*Unsealed Wrath*, *Infusion of Light*, *Hammer of Wrath*), Hunter, and racials/trinkets with concentric multi-layer side spacing (`LEFT_1..3` / `RIGHT_1..3`) and unique default art per skill.
- **Unobstructed 100% Frozen Previews & Clean Screenshot Mode (`/sf ss`):** Every preview mode (*Live Preview*, *Spec Set*, single-spell *Test*, *Visual Picker*, `/sf test`, and `/sf ss`) starts 100% full and frozen until you stop it or enter combat, with a floating top bar for toggling looping live drain and on-demand strip dragging, plus soft-feathered drain masks (`Mask_V` / `Mask_H`) and silky, slow-breathing animations across all overlays, Mouse HUD, and action bar glows.
- **Mouse Cursor HUD & Comet Sparkle Studio (Combat Indicator + Cast/Channel/GCD Ring):** Doubles as an instant **combat enter/leave indicator** right at your cursor (`PLAYER_REGEN_DISABLED` / `PLAYER_REGEN_ENABLED`) and renders a live inner circular **spell cast, channel, and GCD sweep** so you see the exact moment your casted spell is about to leave your hand without looking away. Unified across all classes by default (*Comet Starburst* + *Starlight Comet*, never overwritten by Spec Sets), with **14 selectable cores/rings**, a soft-glowing **Sparkle Comet Head**, and **12 zero-GC shooting-star particle trails** (*Starlight Comet*, *Fairy Stardust*, *Rainbow Prism*, *Phoenix Flame*, *Frost Crystals*, *Arcane Orbs*, *Storm Lightning*, *Void Rift Wisps*, *Seraphim Gleam*, *Emerald Spirit*, *Crimson Fury*, or *Off*) across 4 trail lengths.
- **Hardened WoW Forever 1.60 / Classic Era 1.15.9 Engine:** Shared secret-value-first guards (`ns.isSecret` checking `issecretvalue`/`issecrettable`/`canaccessvalue`), WoW 10.2+ spell macro scanning (`GetActionInfo` `subType == "spell"`), Bars 6–8 + ElvUI 1–15 support, combat-lockdown deferral for `AuraEngine` & Blizzard CDM viewers, `RegisterUnitEvent` raid CPU throttling, hostile-alive target gating for `AuraEngine`, automatic preview cancellation on combat entry, and paginated Custom Rules.
- **Zero-Taint Action Bar Glow Engine:** Screen-coordinate overlays under `UIParent` supporting Blizzard bars, Bartender4, ElvUI, Dominos, and Macros (4 selectable styles) with zero `COMBAT_LOG_EVENT_UNFILTERED` usage.
- **Draggable Active Proc Strip, Live Buff Catcher & Session Reaction Analytics.**
- **Full English and Turkish interface** in the Forever family `PortraitFrame` style (`/sf lang tr` | `/sf lang en`, `/sf harf`).
