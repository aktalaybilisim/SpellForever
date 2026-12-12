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

*(In-game screenshots coming soon — below are the custom `.tga` Spell Activation Overlay assets, Mouse HUD styles, and combat HUD composite previews.)*

### 20 Custom Hand-Painted Spell Overlays + Button Glows & Logo

<p align="center"><img src="media/asset_gallery.png" alt="Spell Forever 20-Asset Pack"></p>

### 1-Click Class & Talent Spec Sets (Mage Frost / Fire / Arcane / Frostfire + All Classes)

<p align="center"><img src="media/spec_sets_gallery.png" alt="Spell Forever Class and Spec Sets"></p>

### Simulated In-Game Combat HUD (Mage, Warrior & Other Classes)

<p align="center"><img src="media/ingame_mockups.png" alt="Spell Forever In-Game HUD Mockups"></p>

### Mouse Cursor HUD Styles & 9-Class Presets

<p align="center"><img src="media/cursor_hud_preview.png" alt="Spell Forever Mouse Cursor HUD"></p>

---

## Features

- **Bespoke Warcraft-Style Overlays (Zero Missing Textures):** 9 high-resolution power-of-two `.tga` spell arcs and crowns (`Arc_Fire`, `Arc_Frost`, `Arc_Arcane`, `Arc_Blade`, `Arc_Shadow`, `Arc_Holy`, `Arc_Nature`, `Crown_Frostfire`, `Crown_Execute`). Side arcs mirror cleanly for Left + Right pairs, and crowns flip for Top / Bottom positions.
- **Smart Non-Overlapping Slot Cascade:** When multiple procs fire together (e.g., *Hot Streak* + *Fingers of Frost* + *Brain Freeze*), the highest-priority spell claims its preferred slot and secondary procs automatically cascade into open screen slots instead of stacking illegibly.
- **Live Countdown, Urgency Flash & Action Keybind:** Each active overlay displays remaining duration (`4.2s`, flashing red under `2.5s`), stack progress (`2/2`, `5/5`), stance hints (*Battle Stance* when *Overpower* procs in Berserker/Defensive stance!), and the actual hotkey bound on your action bar (`[Q]`, `[S-F]`).
- **Stance-Aware Combat-Log Reactive Windows:** Tracks `SWING_MISSED` / `SPELL_MISSED` (`DODGE`, `PARRY`, `BLOCK`) in real time to open exact 5-second windows for *Overpower*, *Revenge*, *Riposte*, *Counterattack*, and *Mongoose Bite* — even before you switch stance.
- **Zero-Taint Action Bar Glow Engine:** 4 selectable animated glow styles (`Blizzard Glow`, `Pixel Chase`, `Autocast Sparkle`, `Soft Pulse`) supporting Blizzard action bars, **Bartender4**, **ElvUI**, **Dominos**, and **Macros** (`#showtooltip`). Uses non-secure sibling overlays and never writes fields onto Blizzard's secure buttons.
- **Draggable Active Proc Strip:** Crisp pixel presets (`Small` / `Medium` / `Large`, no blurry `SetScale`) showing active procs sorted by priority and shortest remaining time with depleting progress bars.
- **Live Buff Catcher & Custom Rule Builder:** Automatically captures recent buffs/procs seen on your character so you can turn any WoW Forever custom proc, tier set bonus, or trinket into a glowing overlay in one click — or enter any Spell ID / Name manually.
- **Session Proc Analytics:** Tracks procs fired, used vs. expired, use efficiency %, and average reaction time in seconds.
- **Forever Family UI + Bilingual EN/TR:** Native Blizzard portrait-framed tabbed window (`Spells`, `Mouse HUD`, `Custom`, `Display`, `Stats`, `Settings`), draggable Minimap button, Addon Compartment support, Esc > Options > AddOns entry, and full English & Turkish interface (`/sf lang tr` | `/sf lang en`, `/sf harf` for custom fonts).

---

## Mouse Cursor HUD

Keep track of your cursor and procs in chaotic raids and PvP:

- **Automatic Class Themes (`Auto by Class`):** Tailored ring geometry and class color out of the box for all 9 classes (e.g., Arcane Rune Ring for Mage, Combat Reticle for Warrior/Hunter, Twin Crescent for Rogue/Druid, Luminous Halo for Priest/Paladin, Fel/Storm Rune Ring for Warlock/Shaman).
- **5 Selectable Geometries:** Switch live anytime between **Arcane Rune Ring**, **Combat Reticle**, **Twin Crescent**, **Luminous Halo**, and **Minimal Ring**.
- **Dynamic Proc Flare & Mini Badge:** When a proc or reactive ability activates, the cursor ring flares into the spell's color, speeds up its spin, and optionally displays a compact active proc icon + countdown + keybind right beside the mouse.
- **Inner Circular GCD & Cast Sweep:** Optional circular cooldown sweep tracking your Global Cooldown and active spell casts/channels.
- **Flexible Visibility & Sizing:** Show `Always`, `Combat Only`, or `Proc Active Only` in `36px`, `48px`, `62px`, or `78px` crisp presets with custom color swatches and opacity control.

---

## Supported Classes & Spells

| Class | Built-In Procs, Reactives, Executes & Bursts |
|---|---|
| **Mage** | Hot Streak, Heating Up, Fingers of Frost, Brain Freeze, Missile Barrage, Clearcasting, Presence of Mind, Frozen Target (Shatter), Impact, Firestarter, Arcane Blast (3+ stacks), Arcane Power, Combustion, Low Mana (Evocation) |
| **Warrior** | Overpower (5s dodge window + Battle Stance hint), Execute (`<20%`), Revenge (5s block/dodge/parry window), Sudden Death, Bloodsurge / Slam!, Sword and Board, Victory Rush, Enrage / Death Wish / Recklessness |
| **Rogue** | Riposte (5s parry window), 5 Combo Points Finisher, Remorseless Attacks, Adrenaline Rush / Blade Flurry |
| **Warlock** | Shadow Trance (Nightfall), Backlash, Molten Core, Decimation, Drain Soul / Shadowburn (`<25%`) |
| **Priest** | Surge of Light, Serendipity, Inner Focus, Focused Casting (Martyrdom), Power Infusion |
| **Druid** | Clearcasting (Omen of Clarity), Eclipse (Lunar), Eclipse (Solar), Nature's Grace, Predatory Swiftness, 5 Combo Points (Cat), Berserk / Nature's Swiftness |
| **Shaman** | Maelstrom Weapon (5 stacks), Elemental Focus (Clearcasting), Tidal Waves, Elemental Mastery / Nature's Swiftness |
| **Paladin** | Hammer of Wrath (`<20%`), The Art of War, Infusion of Light, Divine Favor, Exorcism (Undead/Demon) |
| **Hunter** | Counterattack (5s parry window), Mongoose Bite (5s dodge window), Lock and Load, Quick Shots / Improved Steady Shot, Kill Shot (`<20%`) |
| **All / Custom** | Elune's Light (WoW Forever racial), Holy Strength (Crusader), Bloodlust / Heroism, plus unlimited 1-click Live Buff Catcher & custom rules |

---

## Installation

1. Download `SpellForever-<version>.zip` from [Releases](https://github.com/aktalaybilisim/SpellForever/releases).
2. Extract the `SpellForever` folder into your game's `Interface\AddOns\` directory:
   - WoW Forever: `World of Warcraft\_forever_\Interface\AddOns\SpellForever`
   - Classic Era: `World of Warcraft\_classic_era_\Interface\AddOns\SpellForever`
3. Restart the game or type `/reload`, then open settings with `/sf` or click the Minimap medallion.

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
| `/sf log` | Show recent action / block debug log entries |

**Key Bindings (`Esc > Key Bindings > Spell Forever`):**
- Open / close Spell Forever window
- Toggle live overlay preview
- Lock / unlock active proc strip

---

## Combat Safety & Zero-Taint Design

- Never calls Blizzard's `ActionButton_ShowOverlayGlow` and never writes custom fields onto Blizzard's secure action button frames.
- All overlays, glows, and Mouse HUD frames are non-secure, click-through (`EnableMouse(false)`), and stop their `OnUpdate` handlers whenever idle (`0 CPU` when nothing is active).
- Guards all event varargs and aura reads with `issecretvalue` checks for modern client lockdown safety, and logs any `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` event to `/sf log`.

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

# Regenerate logo, overlays, and Mouse HUD TGA assets
python tools\make_logo.py
python tools\build_tga_assets.py
python tools\make_cursor_hud.py
```

Licensed under the [MIT License](LICENSE).
