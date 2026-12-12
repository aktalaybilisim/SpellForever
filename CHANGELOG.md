# Changelog

## 0.1.0

- Initial release for WoW Forever (1.60.x, interface 16001) and Classic Era (1.15.x, interface 11509).
- **53-Overlay Visual Catalog & 4-Tab Visual Picker:** 30 authentic organic in-game Blizzard overlays via native `FileDataID` (default on WoW Forever, automatic `.tga` fallback on Classic Era) plus 23 custom Spell Forever VFX (13 Vertical Side Arcs + 10 Creative Horizontal Top/Bottom VFX). Any class can pick any overlay for any skill with live preview and orientation protection.
- **Native WoW Forever 1.60 / Midnight `AuraContainer` Engine (`Templates.xml` + `AuraEngine.lua`):** Secret-safe combat detection for both player buffs and target debuffs (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Top Arch), real-time `StatusBar` + `MaskTexture` duration draining (`Mask_V` / `Mask_H`), and dimmed `2 -> 1` spent-stack silhouettes for 2-charge procs like *Fingers of Frost* (`400670`/`400669`).
- **Safe Blizzard Cooldown Manager Auto-Hide:** Fades duplicate `BuffIconCooldownViewer` / `BuffBarCooldownViewer` icons via zero-taint `SetAlpha(0)` while active (auto-restores in Edit Mode or when disabled).
- **Complete 9-Class Database + 1-Click Spec Sets:** Mage (15 rules including WoW Forever *Fingers of Frost*, *Missile Barrage*, *Wake of Fire*, secret-safe *Hot Streak* cast-time ratio, and *Frozen Target Shatter*) plus Warrior, Rogue, Warlock, Priest, Druid, Shaman, Paladin, Hunter, and racials/trinkets with concentric multi-layer side spacing (`LEFT_1..3` / `RIGHT_1..3`).
- **Combat-Immediate Clean Mouse Cursor HUD:** Activates instantly on `PLAYER_REGEN_DISABLED`, with 5 selectable geometries (`Rune Ring`, `Combat Reticle`, `Twin Crescent`, `Luminous Halo`, `Minimal Ring`), 9-class auto themes, dynamic proc flare, and optional inner circular GCD/Cast sweep.
- **Zero-Taint Action Bar Glow Engine:** Screen-coordinate overlays under `UIParent` supporting Blizzard bars, Bartender4, ElvUI, Dominos, and Macros (4 selectable styles) with zero `COMBAT_LOG_EVENT_UNFILTERED` usage.
- **Draggable Active Proc Strip, Live Buff Catcher & Session Reaction Analytics.**
- **Full English and Turkish interface** in the Forever family `PortraitFrame` style (`/sf lang tr` | `/sf lang en`, `/sf harf`).
