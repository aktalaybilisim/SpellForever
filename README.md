<p align="center"><img src="media/SpellForever_logo.png" width="320" alt="Spell Forever"></p>

# Spell Forever

**English** | [Türkçe](README.tr.md)

An advanced **Spell Activation Overlay**, reactive/overpower spell tracker, zero-taint action bar glow engine, and class-themed **Mouse Cursor HUD** for World of Warcraft — crafted for **Mage** and **all other Classic/Forever classes**.

**Works across clients from one package:**

| Game | Client | Download |
|---|---|---|
| **WoW Forever** | 1.60 (interface 16001) | `SpellForever-<version>.zip` |
| **WoW Classic Era** | 1.15 (interface 11509) | `SpellForever-<version>.zip` |

Version 0.1.0. Everything runs inside the game. No external desktop app and no internet connection required.

---

## Contents

1. [Visual Asset Pack & HUD Previews](#visual-asset-pack--hud-previews)
2. [Features](#features)
3. [Mouse Cursor HUD](#mouse-cursor-hud)
4. [Supported Classes & Spells](#supported-classes--spells)
5. [Installation](#installation)
6. [Commands & Key Bindings](#commands--key-bindings)
7. [Combat Safety & Zero-Taint Design](#combat-safety--zero-taint-design)
8. [For Developers](#for-developers)

---

## Visual Asset Pack & HUD Previews

*(Real in-game screenshots coming soon — below are the custom `.tga` VFX gallery, 1-click Spec Set pairings, and Mouse HUD styles. On WoW Forever 1.60, all 30 authentic organic in-game Blizzard overlays are also built in natively via `FileDataID`!)*

### 30 Native Organic Blizzard Overlays + 23 Custom Spell Forever VFX

<p align="center"><img src="media/asset_gallery.png" alt="Spell Forever 53-Overlay Catalog"></p>

### 1-Click Class & Talent Spec Sets (Mage Frost / Fire / Arcane / Frostfire + All Classes)

<p align="center"><img src="media/spec_sets_gallery.png" alt="Spell Forever Class and Spec Sets"></p>

### Mouse Cursor HUD Styles & 9-Class Presets

<p align="center"><img src="media/cursor_hud_preview.png" alt="Spell Forever Mouse Cursor HUD"></p>

---

## Features

- **53 Selectable Overlays in a 4-Tab Visual Picker (Any Class -> Any Skill):**
  - **30 Authentic Organic In-Game Blizzard Overlays** (16 Side Arcs + 14 Top/Bottom Arches loaded directly from WoW Forever's embedded `FileDataID`s with automatic local `.tga` fallback on Classic Era 1.15).
  - **23 Custom Spell Forever VFX** (13 Vertical Side Arcs + 10 Creative Top/Bottom VFX including *Glacial Shatter Crest*, *Phoenix Solar Wings*, *Dalaran Astral Astrolabe*, *Frostfire Elemental Vortex*, *Crimson Reaper Blades*, *Seraphim Sunburst Halo*, *Emerald Spirit Wind*, *Cosmic Void Rift Eye*, *Maelstrom Lightning Arc*, and *Spectral Dragon Horns*).
  - Click any skill's **Skill Art** button to browse all 53 cards visually, preview live on screen, and auto-protect aspect ratios so horizontal and vertical art never stretches or squishes.
- **Native WoW Forever 1.60 / Midnight `AuraContainer` Engine:**
  - Uses Blizzard's native `Blizzard_AuraContainer` API in combat so **both player buffs** (*Fingers of Frost*, *Missile Barrage*, *Clearcasting*, *Wake of Fire*, etc.) **and target debuffs** (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Top Arch!) work even when combat auras are secret — with zero taint.
  - **Real-Time Draining Duration Mask (`Mask_V` / `Mask_H`):** Overlays smoothly drain proportionally as remaining duration ticks down.
  - **Dimmed Spent-Stack Silhouette (2 -> 1 Stacks):** On 2-charge procs like *Fingers of Frost*, both sides light brightly at 2 stacks; spending 1 stack dims the spent side into a clean faded silhouette (`~34%`) instead of vanishing abruptly, while the remaining stack stays bright until spent.
  - **Secret-Safe `Hot Streak` & `Maelstrom Weapon` Detection:** Tracks *Hot Streak* via cast-time ratio (`Pyroblast` vs `Fireball`) and 5-stack *Maelstrom Weapon* via instant/zero-cost spell checks even in locked combat.
- **Hide Duplicate Blizzard Cooldown Manager Icons:** Automatically fades Blizzard's `BuffIconCooldownViewer` / `BuffBarCooldownViewer` via zero-taint `SetAlpha(0)` while Spell Forever is active (restores immediately when Edit Mode opens or disabled; toggleable in **Display**).
- **Concentric Spaced Multi-Layer Layout & 1-Click Spec Sets:** Multiple simultaneous side procs sit side-by-side in spaced concentric rings (`LEFT_1..3` / `RIGHT_1..3`) and stacked crowns (`TOP_1..2` / `BOTTOM_1..2`) without stealing each other's slots. Every class also gets 1-click Spec Sets (*Frost*, *Fire*, *Arcane*, *Frostfire*, *Arms*, *Fury*, *Prot*, etc.) with distinct art per skill.
- **Stance-Aware Reactive & Execute Windows:** Tracks `UNIT_COMBAT` (`DODGE`, `PARRY`, `BLOCK`) and `UNIT_SPELLCAST_SUCCEEDED` (never registers restricted `COMBAT_LOG_EVENT_UNFILTERED`) for exact 5-second windows on *Overpower*, *Revenge*, *Riposte*, *Counterattack*, and *Mongoose Bite* — including *Battle Stance* / *Defensive Stance* hints.
- **Zero-Taint Action Bar Glow Engine:** 4 selectable animated glow styles (`Blizzard Glow`, `Pixel Chase`, `Autocast Sparkle`, `Soft Pulse`) supporting Blizzard bars, **Bartender4**, **ElvUI**, **Dominos**, and **Macros** (`#showtooltip`). Uses screen-coordinate overlays parented to `UIParent` and never touches Blizzard's secure buttons.
- **Draggable Active Proc Strip, Live Buff Catcher & Session Analytics:** Crisp pixel-preset Active Proc Strip (`Small` / `Medium` / `Large`), 1-click Live Buff Catcher for custom WoW Forever procs/trinkets, and Session Proc Reaction Analytics (fired, used, expired, efficiency %, avg reaction time).
- **Forever Family UI + Bilingual EN/TR:** Native Blizzard portrait-framed 6-tab window (`Spells`, `Mouse HUD`, `Custom`, `Display`, `Stats`, `Settings`), draggable Minimap medallion, Addon Compartment, `Esc > Options > AddOns` entry, and full English & Turkish interface (`/sf lang tr` | `/sf lang en`, `/sf harf` for custom fonts).

---

## Mouse Cursor HUD

Keep track of your cursor in raids, dungeons, and PvP with a clean, distraction-free ring:

- **Combat-First Activation:** Activates immediately on `PLAYER_REGEN_DISABLED` with zero lag (default `Combat Only`, also selectable as `Always Visible` or `Proc Active Only`) and previews live whenever the **Mouse HUD** tab is open.
- **Automatic Class Themes (`Auto by Class`):** Tailored ring geometry and class color out of the box for all 9 classes.
- **5 Selectable Geometries:** Switch live anytime between **Arcane Rune Ring**, **Combat Reticle**, **Twin Crescent**, **Luminous Halo**, and **Minimal Ring**.
- **Dynamic Proc Flare & Inner GCD / Cast Sweep:** Flares into the active proc's color and speeds up rotation on procs, with an optional inner circular GCD and spell cast/channel sweep.
- **Crisp Pixel Sizing:** `36px`, `48px`, `62px`, or `78px` presets with custom color swatches and opacity control.

---

## Supported Classes & Spells

| Class | Built-In Procs, Reactives, Executes & Bursts |
|---|---|
| **Mage** | Hot Streak, Heating Up, Fingers of Frost (`400670`/`400669`, 1/2 stack dim), Brain Freeze, Missile Barrage (`400588`/`400589`), Wake of Fire (`11078`), Clearcasting, Presence of Mind, Frozen Target / Frostbite Shatter (Top), Impact, Firestarter, Arcane Blast (3+ stacks), Arcane Power, Combustion, Low Mana (Evocation) |
| **Warrior** | Overpower (5s dodge window + Battle Stance hint), Execute (`<20%`), Revenge (5s block/dodge/parry window), Sudden Death, Bloodsurge / Slam!, Sword and Board, Victory Rush, Enrage / Death Wish / Recklessness |
| **Rogue** | Riposte (5s parry window), 5 Combo Points Finisher, Remorseless Attacks, Adrenaline Rush / Blade Flurry |
| **Warlock** | Shadow Trance (Nightfall), Backlash, Molten Core, Decimation, Drain Soul / Shadowburn (`<25%`) |
| **Priest** | Surge of Light / Searing Light, Serendipity, Inner Focus, Focused Casting (Martyrdom), Power Infusion |
| **Druid** | Clearcasting (Omen of Clarity), Eclipse (Lunar), Eclipse (Solar), Nature's Grace, Predatory Swiftness, 5 Combo Points (Cat), Berserk / Nature's Swiftness |
| **Shaman** | Maelstrom Weapon (5 stacks), Elemental Focus (Clearcasting), Tidal Waves, Elemental Mastery / Nature's Swiftness |
| **Paladin** | Hammer of Wrath (`<20%`), The Art of War, Infusion of Light, Divine Favor, Exorcism (Undead/Demon) |
| **Hunter** | Counterattack (5s parry window), Mongoose Bite (5s dodge window), Lock and Load, Rapid Killing / Quick Shots, Kill Shot (`<20%`) |
| **All / Custom** | Elune's Light (WoW Forever racial), Holy Strength (Crusader), Bloodlust / Heroism, plus unlimited 1-click Live Buff Catcher & custom rules |

---

## Installation

1. Download `SpellForever-<version>.zip` from [Releases](https://github.com/aktalaybilisim/SpellForever/releases).
2. Extract the `SpellForever` folder into your game's `Interface\AddOns\` directory:
   - WoW Forever: `World of Warcraft\_forever_\Interface\AddOns\SpellForever`
   - Classic Era: `World of Warcraft\_classic_era_\Interface\AddOns\SpellForever`
3. Restart the game, then open settings with `/sf` or click the Minimap medallion.

---

## Commands & Key Bindings

| Command | Action |
|---|---|
| `/sf` or `/spellforever` | Open / close the main configuration window |
| `/sf test` | Toggle live preview mode (overlays + proc strip + Mouse HUD) |
| `/sf mouse` | Toggle Mouse Cursor HUD on / off |
| `/sf lock` | Lock / unlock the draggable Active Proc Strip |
| `/sf on` / `/sf off` | Enable / disable Spell Forever |
| `/sf lang tr` / `/sf lang en` | Switch interface language (Turkish / English) |
| `/sf harf` | Toggle native Turkish letters (`ş ğ ı`) for custom fonts |
| `/sf reset` | Reset overlay offsets and strip position to defaults |
| `/sf debug` | Print live aura, `AuraEngine`, and Cooldown Manager diagnostics |
| `/sf log` | Show recent action / block debug log entries |

**Key Bindings (`Esc > Key Bindings > Spell Forever`):**
- Open / close Spell Forever window
- Toggle live overlay preview
- Lock / unlock active proc strip

---

## Combat Safety & Zero-Taint Design

- Never registers restricted `COMBAT_LOG_EVENT_UNFILTERED`, never calls Blizzard's `ActionButton_ShowOverlayGlow`, and never parents frames to or writes fields onto Blizzard's secure action buttons.
- Action bar glows live under a non-secure `UIParent` root positioned strictly by read-only `GetCenter()` / `GetWidth()` / `GetHeight()` coordinates.
- On WoW Forever 1.60, uses Blizzard's official `Blizzard_AuraContainer` API for secret-safe combat overlays and only fades Blizzard's duplicate Cooldown Manager viewers via safe `SetAlpha(0)` (never `:Hide()`).
- All overlays, glows, and Mouse HUD frames are click-through (`EnableMouse(false)`), stop `OnUpdate` whenever idle (`0 CPU`), guard all values with `issecretvalue` / `canaccessvalue`, and log any `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` event to `/sf log`.

---

## For Developers

```powershell
# Run Lua 5.1 syntax check, unit tests, and combat-guarded fake-game simulation
Set-Location tools\test
npm install
npm test
npm run globals:strict

# Rebuild release zip (.release/SpellForever-<version>.zip)
powershell -NoProfile -File tools\package.ps1

# Regenerate logo, overlays, drain masks, and Mouse HUD TGA assets
python tools\make_logo.py
python tools\build_tga_assets.py
python tools\make_cursor_hud.py
```

Licensed under the [MIT License](LICENSE).
