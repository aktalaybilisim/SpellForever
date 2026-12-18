# Changelog

## 0.1.9

- **Dying While the Group Still Fights a Boss (`AuraEngine.lua`, `Core.lua`), WoW Forever:**
  - No more error in the chat (`calling 'GetParent' on bad self`). The game keeps its aura buttons closed to addons until the boss fight is over, also for a player who is dead and out of combat; the addon now waits for that. The same goes for PvP matches.
  - A setting you change in the fight is put on when the game opens the buttons again. It was lost until the next change or `/reload`.
  - After a `/reload` in that state the addon starts as usual. It stopped half way, without `/sf` and without alerts.

## 0.1.8

- **Button Glows Made of the Game's Own Art (`Glow.lua`, `AuraEngine.lua`, `Data.lua`, `Parser.lua`, `UI.lua`):**
  - Six glows instead of four: **WoW Proc Glow**, **WoW Soft Aura**, **WoW Autocast**, **WoW Alt Proc**, **WoW Classic Ants** and **WoW Button Flash**. They sit exactly on the button and no longer spill onto the ones next to it.
  - When two or more procs want the same button, a small dot in the color of each shows in its corner. On WoW Forever the game does not tell the addon which of them is up, so there a dot can also show for one proc on a button that several share. Switch: **Multi-Proc Pips** in the **Display** tab.
  - Procs that often come together have colors that are easy to tell apart. A **Build Set** now brings three matching colors and a glow of its own.
  - Once after this update: **Soft Pulse** becomes **WoW Proc Glow**, and if you use a Build Set, its new colors and glow are put on. Pictures and places stay as you set them, and you can change all of it again.
- **Minimap button (`UI.lua`, `Core.lua`):**
  - `Shift` + left-click hides it, and a chat line says how to bring it back: `/sf minimap`, or **Show Minimap Button** in the **Settings** tab.
  - New command `/sf minimap`: hides / shows the button.
  - Its tooltip now names every click, how to hide it, and that it can be dragged.
  - On a square minimap (from another addon) it moves along the edge, and it follows when the minimap changes its size.
  - On a new install it starts at the upper left of the minimap, so it no longer covers the buttons of our other addons. A place you already have is kept.
- **Alerts in the Right Place and at the Right Time (`AuraEngine.lua`, `Glow.lua`, `Core.lua`, `Parser.lua`, `Data.lua`):**
  - WoW Forever: when a form, stance or page change in a fight puts another spell on a button, the button glow goes with the spell. It stayed on the old button until the fight was over. If the game does not let the glow be moved in a fight, it is hidden and the addon's other glow, which follows the buttons, takes its place.
  - **Execute** and **Hammer of Wrath** work on WoW Forever. The game hides the target's health from addons there, so they go by whether the spell can be cast right now.
  - **Drain Soul / Shadowburn** stays off on WoW Forever: Drain Soul can be cast at any health, so there is nothing to go by. It works in Classic Era as before.
  - **Overpower** goes out when you change the target, and another player's dodged attack no longer lights it in Battle Stance.
  - The **Stats** tab no longer counts a proc as ended and started again because a fight on WoW Forever began or ended.
- **Less Work in a Fight (`Core.lua`, `Parser.lua`, `Glow.lua`, `Overlay.lua`, `UI.lua`):**
  - The spells on your bars are compared with the rules once per change of the bars, not for every proc on every check. The game is asked about the 100 to 200 spells it might highlight once a second and when it says that something changed, not on every check; one that is lit is still asked for every time.
  - Mana, rage and energy start a check only if an alert of your class depends on them. With **Show Only in Combat** on, nothing is worked out before the fight.
  - After login the addon no longer looks at every frame of the game when the game's own action bars are on the screen. `/sf scan` still does, and if it finds buttons of a bar addon we do not know, the addon looks for them after every login.
  - The picture picker loads the pictures of the open tab only, and lets them go when it is closed. The countdowns on the **Active Proc Strip** are written when they change, not on every frame.
- **Cooldown Manager (`Core.lua`):** the first time a tracked buff of the game is hidden because **Hide Blizzard Cooldown Manager icons** is on, one chat line says so and where to switch it off.
- **Smaller Download:** two pictures that nothing used are gone.

## 0.1.7

- **Reliable First-Cast Target Debuffs & Split-Charge Procs (`Templates.xml`, `AuraEngine.lua`, `Data.lua`):**
  - Directional slot templates now ship with built-in sizes, anchors, and a visible-by-default container for non-stack procs (`apps < 2`), so **Frost Nova**, **Frostbite**, **Freeze**, **Blackout**, and **Stormstrike** appear with their full overlay and action bar glows on the very first cast after `/reload` (even when triggered mid-combat).
  - **Fingers of Frost** Left wing no longer binds `SetApplicationBar` — single-charge / 0-application procs (`#400670` / `#74396`) stay lit with their countdown and action bar glows until expired or spent, while the Right wing (`minApplications = 2`) cleanly fades to a dimmed silhouette after the first charge is cast.
  - Added **Frostbolt** to **Frost Nova / Frostbite (Shatter)** button glows (for the classic *Frostbolt → Ice Lance* shatter combo) and **Frostfire Bolt** to **Fingers of Frost** button glows.
  - Untimed next-spell buffs (*Presence of Mind*, *Inner Focus*, *Elemental Mastery / Nature's Swiftness*, *Divine Favor*) detach the drain mask cleanly so they never collapse to invisible.
- **Cross-Class Accuracy, CDM Refresh & Multi-Clause Macros (`Core.lua`, `Parser.lua`, `Glow.lua`, `Overlay.lua`):**
  - Stripped passive talent/rune IDs from proc aura lists (*Fingers of Frost*, *Hot Streak*, *Missile Barrage*, *Decimation*, *Blackout*, *Infusion of Light*), added missing `Ghostly Strike` aura name matching, added all 5 *Maelstrom Weapon* talent ranks (`51528`–`51532`), enforced `mineOnly` filtering on Lua target debuffs (*Stormstrike*, *Flame Shock*), and added cooldown checks so reactive/execute alerts (*Overpower*, *Revenge*, *Riposte*, *Hammer of Wrath*, *Counterattack*, *Mongoose Bite*) stay quiet while on cooldown.
  - Fixed *Hot Streak* cast-time fallback when *Fireball* is also instant (*Brain Freeze*) and prevented false triggers while *Presence of Mind* is active.
  - Split server activation overlays from button glows so global `SPELL_ACTIVATION_OVERLAY_HIDE(nil)` never wipes active button glows, prevented *Frostfire Bolt* glows from hijacking target-debuff rules, and stopped suppressing Lua fallback when an unknown custom Spell ID matches by name.
  - Cooldown Manager fallback now reads live cooldown timestamps, resets on buff refresh or stack gain, avoids permanent negative caching on early login, and stays full instead of collapsing past estimated duration; raid aura scanning cap raised from 40 to 100.
  - Multi-clause conditional macros (e.g. `/cast [mod:alt] Pyroblast; Ice Lance`) now glow for every branch under both Classic and WoW Forever 1.60 spell-macro formats, `[combat]` hidden bars deduplicate properly, and overlay slot shifts preserve fade-in opacity cleanly with zero extra combat GC allocations.

## 0.1.6

- **Pictures (`Data.lua`, `UI.lua`, `Overlay.lua`, `AuraEngine.lua`, `Templates.xml`):**
  - **Saved Custom Rules** in the **Custom** tab now have an **Art** and a **Slot** button: change the picture and the place of a buff after you have added it. The list turns to the buff you just added.
  - New picture tab **Buff Icon**: 25 of the game's extra button frames with the buff's own icon in the middle, for the top or the bottom. 18 of them are in Classic Era too. A frame stays whole until the buff ends, also on a buff of an hour: the number tells the time.
  - 29 more of the game's own proc pictures: 19 for the sides (moon, sun, shield, skulls, claws, arrows, flaming sword...) and 10 for the top and bottom. 107 pictures in all.
  - The game's **Blood Surge** is a wide picture that was squeezed onto the sides. It is a top picture now, and the sides get **Blood Boil** in its place.
  - A buff whose slot was changed stands in the right ring at once, not only after a reload.
- **Live Buff Catcher (`Core.lua`, `Parser.lua`, `UI.lua`):**
  - The list in the **Custom** tab now starts with the buffs that are on you, world buffs and other long ones too. Before, five short procs were enough to push Warchief's Blessing or Rallying Cry off the list for good. What was seen before comes after them.
  - It has pages: the arrows over it, or the mouse wheel. Long buffs show minutes and hours instead of seconds.
- **Edit Mode (`EditMode.lua`, `Snap.lua`, `Overlay.lua`, `AuraEngine.lua`, `Parser.lua`):**
  - The proc pictures are in the game's Edit Mode as one group. Dragging its box moves left, right, top, bottom, all outer rings and the countdowns together; **Size** grows or shrinks the pictures, the gaps between them and the countdowns in the same proportion. The box snaps to the grid, the middle of the screen and other frames, and example pictures show on every side while Edit Mode is open.
  - The place is kept for each Edit Mode layout. **Size** there and **Scale** in the **Display** tab are the same setting. **Reset To Default Position** and **Reset To Default** in Edit Mode bring back the middle of the screen and 100%.
  - The **Active Proc Strip** has a box of its own there: move it, choose its size, and let its icons stand on the left, in the middle or on the right. Example icons show in it while Edit Mode is open.
  - Each **Buff Icon** frame has a box of its own there, with the buff's name on it: put it anywhere, in its own size. One you never moved stays with the group; **Reset To Default Position** brings it back there.
  - Edit Mode is now the only place to move things. Removed: **Offset X / Y**, **Lock Position** and **Reset Positions** in the **Display** tab, **Move Strip** in the preview bar, `/sf lock` and its key binding. What you had placed stays where it is. `/sf reset` still puts everything back, the settings window too.
  - **Scale** in the **Display** tab now sizes the whole group instead of the pictures alone. Existing profiles look the same as before until it is changed.
  - New files: quit the game and start it again after this update; `/reload` is not enough.
- **Less Memory Churn (`Core.lua`, `Parser.lua`):**
  - Player and target auras are read again only after an aura, target, combat, or aura secrecy change (and at least once a second), instead of on every power, usability, and combat-tick update.
  - Prepared rules are reused between updates and rebuilt as soon as one of their settings changes. Measured outside the game, an update where no aura changed now creates about 15 KB of temporary data instead of 83 KB in combat, and 20 KB instead of 122 KB while a Blizzard spell glow is active.

## 0.1.5

- **Lightweight Universal Zero-Taint Action Bar Discovery Engine (`Glow.lua`, `Core.lua`, `UI.lua`):**
  - Action bar button glows now automatically discover and light up buttons across **Blizzard**, **ElvUI**, **Bartender4**, **Dominos** (incl. Bar 2+ `DominosActionButton13..168`), **FlareUI**, **DragonflightUI**, **Tukui**, **NDui**, **AzeriteUI**, **GW2_UI**, **ConsolePort**, **Neuron**, and **Masque**-skinned bars — with zero taint and zero FPS impact.
  - **3-Tier Discovery & 4-Way Spell Extraction:** Uses `LibStub` `LibActionButton*` registries with real `CallbackHandler-1.0` callbacks + an O(1) signature filter (0 rescans on cooldown/range ticks), fast-gated named prefixes (0 wasted loops when an addon isn't installed), and a one-time out-of-combat cached `EnumerateFrames()` fallback (blacklisting spellbooks, bags, and click-casting unit frames). Extracts spells via `GetSpellId()`, `GetAction()`, paged action slots, wildcard `SecureActionButton` attributes (`*type1` / `*macrotext1`), and `GetMacroBody()` fallback for conditional (`[@mouseover,harm]`), ranked (`(Rank X)` / `()`), trinket-prefixed (`/use 13`), and multi-clause (`;`) macros.
  - **Smart Layering & Visibility:** Climbs above Masque/ElvUI button borders (`FrameLevel` up to `9000`), suppresses ghost glows on `UIHider`/`HiddenParent` replaced Blizzard buttons and permanently disabled third-party bars, mirrors Mouseover Fade alpha cleanly, supports `[combat]` `statehidden` bars, resyncs on `UI_SCALE_CHANGED` / `DISPLAY_SIZE_CHANGED`, and adds **`/sf scan`** plus a **Rescan Bars** button on the **Display** tab.
- **Frost Nova First-Cast Combat Fix & 49 Verified WoW Forever 1.60 Procs & Active Synergies (`AuraEngine.lua`, `Data.lua`, `Parser.lua`):**
  - Fixed lazy mid-combat `targetContainer` slot initialization so **Frost Nova** (and *Frostbite* / *Freeze*) attaches native secret-safe action bar glows immediately on the very first cast after `/reload` without ever needing to leave combat first; added **Frostfire Bolt** alongside *Ice Lance*, *Cone of Cold*, and *Deep Freeze* for Shatter windows, filtered `AuraContainer` `includeSpellIDs` to existing client spells, and added `HARMFUL|PLAYER` (`mineOnly`) support.
  - Expanded verified WoW Forever 1.60 / Classic Era coverage from 42 to **49 rules** across all 9 classes + enchants: **Warrior** (*Bloodthrill* Rend -> Overpower, *Raging Blow* on Enrage / Berserker Rage / Bloodrage), **Rogue** (*Shank* counter + Garrote R5/R6 IDs), **Shaman** (*Stormstrike* +20% Nature target debuff, optional *Flame Shock -> Lava Burst* synergy), **Hunter** (*Expose Prey* + dodge *Mongoose Bite*), and WoW Forever **Revelation** & **Insight** weapon enchant procs.
- **2-Agent Performance & Stability Hardening (`Core.lua`, `AuraEngine.lua`, `CursorHUD.lua`, `Overlay.lua`, `Templates.xml`, `UI.lua`):**
  - Coalesced rapid `ACTIONBAR_SLOT_CHANGED` bursts (50–120 events -> 1 scan) and high-frequency raid events (`UNIT_HEALTH` only for execute classes, `UNIT_POWER_UPDATE`, `UNIT_AURA("target")`, `SPELL_UPDATE_USABLE`), skipped target debuff scans on non-hostile targets, cached scanned player/target aura lists (`auraCache`) and prepared effective rules (`preparedRule`) across evaluations to cut combat GC churn, and throttled Lua glow geometry checks from 144 Hz to ~8 Hz.
  - Prevented starting preview mode mid-combat (so real procs are never paused), fixed `AuraEngine` pooled-slot frame/animation reuse (`SetParent`) and `enableMouse="false"` in `Templates.xml`, auto-resolved name-only custom rules into Spell IDs for WoW Forever combat, fixed `CursorHUD` `cursorProcReact = false` / OOC trail alpha clamp / redundant GCD refresh, and fixed `BACKSPACE` keybind shortening, `#id`/spell-link custom parsing, Classic Era ArtPicker labels, and EditBox focus cleanup.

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
