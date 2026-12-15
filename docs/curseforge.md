# Spell Forever

**Advanced Spell Activation Overlay, reactive/overpower spell tracker, zero-taint action bar glows, and a Comet Sparkle Mouse HUD that doubles as an instant combat enter/leave indicator.** For **WoW Forever (1.60.x)** and **WoW Classic Era (1.15.x)** in one package.

Built from the ground up for **Mage** and **all 9 Classic/Forever classes**, Spell Forever brings crisp organic Blizzard overlays, 23 custom VFX, secret-safe combat detection, and a smooth, slow-breathing cursor HUD that lights up the exact moment you enter combat and disappears the exact moment combat drops.

## What it does

- **Instant Combat Enter / Leave Indicator (Mouse HUD):** In its default **Combat Only** mode, the Mouse HUD switches on the exact frame you enter combat (`PLAYER_REGEN_DISABLED`) and vanishes the exact frame combat ends (`PLAYER_REGEN_ENABLED`). You always know at a glance — right where your eyes already are — whether you are still stuck in combat or safe to drink, eat, mount, or stealth, without looking away at your portrait or combat text.
- **Live Spell Cast, Channel & GCD Ring Inside the Cursor HUD:** You don't even have to glance down at your cast bar — the inner circular sweep around your mouse cursor fills smoothly while casting (*Fireball*, *Frostbolt*, *Pyroblast*, heals, etc.) so you see the **exact moment your spell is about to leave your hand**, drains cleanly during channels (*Arcane Missiles*, *Evocation*, *Mind Flay*), and shows your **Global Cooldown (GCD)** between instant casts (with WoW Forever 1.60 / Midnight secret-safe duration fallback).
- **Mouse Cursor HUD & Comet Sparkle Studio:** Never lose your cursor in raids, dungeons, or PvP.
  - **14 selectable center rings & cores:** *Comet Starburst*, *Supernova Flare*, *Arcane Rune Ring*, *Combat Reticle*, *Twin Crescent*, *Luminous Halo*, *Minimal Ring*, *Glacial Snowflake*, *Solar Phoenix*, *Cosmic Void Spiral*, *Dalaran Hex Sigil*, *Spectral Orb*, *Trail Only (No Ring)*, and optional *Auto (By Class)*.
  - **Sparkle Comet Head + 12 shooting-star particle trails:** Soft-glowing starburst core right over the cursor tip paired with a zero-GC, smooth-gliding comet trail (*Starlight Comet*, *Fairy Stardust*, *Rainbow Prism*, *Phoenix Flame*, *Frost Crystals*, *Arcane Orbs*, *Storm Lightning*, *Void Rift Wisps*, *Seraphim Gleam*, *Emerald Spirit*, *Crimson Fury*, or *Off*) and 4 tail lengths (*Short*, *Medium*, *Long*, *Comet Tail*).
  - **Smart Blizzard-Compatible Behavior:** Automatically hides during Right-Click mouselook, Left-Click camera orbiting, item/spell dragging, ground AoE targeting, and World Map / Edit Mode / Flight Maps (zero trail snapping). In *Always Visible* mode, smoothly dims to 32% out of combat and fades out cleanly when stationary, blooming back to 100% on combat, cast, or proc — layered above panels & pickers (`FULLSCREEN`) while staying strictly below Blizzard tooltips (`TOOLTIP`).
  - **Unified across all classes & crisp sizing:** Your chosen cursor style, trail, and color stay consistent across every character and class (and Spec Sets never overwrite them), while *Auto (By Class)* remains available if you prefer per-class themes. Gently shifts to the active proc's color on procs (`36px` / `48px` / `62px` / `78px` pixel sizes, 9 color presets, opacity control).
- **53 Overlays in a 4-Tab Visual Picker (Any Class -> Any Skill):**
  - **30 Authentic Organic In-Game Blizzard Overlays** (16 Side Arcs + 14 Top/Bottom Arches loaded directly via WoW Forever's native `FileDataID`s, with automatic `.tga` fallback on Classic Era).
  - **23 Custom Spell Forever VFX** (13 Vertical Side Arcs + 10 Creative Top/Bottom VFX such as *Glacial Shatter Crest*, *Phoenix Solar Wings*, *Dalaran Astral Astrolabe*, *Frostfire Elemental Vortex*, *Crimson Reaper Blades*, *Seraphim Sunburst Halo*, *Emerald Spirit Wind*, *Cosmic Void Rift Eye*, *Maelstrom Lightning Arc*, and *Spectral Dragon Horns*).
  - Click **Skill Art** on any spell to browse all 53 visual cards and preview live on screen with automatic orientation protection.
- **Native WoW Forever 1.60 `AuraContainer` Engine:**
  - Tracks **both player procs** (*Fingers of Frost*, *Missile Barrage*, *Clearcasting*, *Wake of Fire*, etc.) **and hostile target debuffs** (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Top Arch!) natively inside Blizzard's secret-safe `Blizzard_AuraContainer` system during combat.
  - **Soft Feathered Real-Time Draining (`Mask_V` / `Mask_H`):** Overlays drain smoothly as remaining time counts down — no harsh square clipping.
  - **Dimmed 2 -> 1 Spent-Stack Silhouette:** On 2-charge procs like *Fingers of Frost*, spending 1 stack dims the spent side into a soft desaturated silhouette (`~34%`) instead of snapping away, while the remaining charge stays bright.
  - **Secret-Safe Combat Fallbacks:** Detects *Hot Streak* via `Pyroblast` / `Fireball` cast-time ratio and 5-stack *Maelstrom Weapon* via instant/zero-cost spell checks even when combat auras are locked.
- **Crisp, Balanced Countdown Timers & Non-Overlapping Badges:** Bold `FRIZQT__` countdowns (`12s`) framed by a soft-feathered dark `Timer_Pill` halo stay clear over bright spell effects and raid floors, with a live **Timer Size** (`14px`–`40px`) stepper on the **Display** tab. Alternating Left/Right badge placement keeps concurrent side procs cleanly separated on opposite arcs, and Top/Bottom crown timers sit snugly over the arch crest.
- **Auto-Hide Blizzard Duplicate Proc Icons:** Cleanly fades Blizzard's `BuffIconCooldownViewer` / `BuffBarCooldownViewer` via zero-taint `SetAlpha(0)` while Spell Forever is active (automatically restores in Edit Mode or when disabled).
- **49 Verified WoW Forever / Classic Era Procs & Active Synergies Across All 9 Classes + 1-Click Spec Sets:**
  - **Mage (8):** *Hot Streak*, *Fingers of Frost*, *Frost Nova / Frostbite (Shatter)*, *Missile Barrage*, *Clearcasting*, *Wake of Fire*, *Presence of Mind*, *Wit's End*.
  - **Warrior (6):** *Overpower* (5s dodge window + *Battle Stance* hint), *Bloodthrill* (Rend -> Overpower), *Raging Blow* (Enrage / Berserker Rage / Bloodrage), *Execute* (`<20%`), *Revenge* (5s window + *Defensive Stance* hint), *Victory Rush*.
  - **Rogue (5):** *Riposte*, *5 Combo Points*, *Ghostly Strike*, *Shank*, *Remorseless Attacks*.
  - **Warlock (3):** *Shadow Trance / Nightfall*, *Decimation*, *Drain Soul / Shadowburn* (`<25%`).
  - **Priest (4):** *Searing Light / Holy Purpose*, *Inner Focus*, *Blackout*, *Focused Casting / Martyrdom*.
  - **Druid (4):** *Eclipse (Starfire)*, *Omen of Clarity*, *Nature's Grace*, *5 Combo Points (Cat)*.
  - **Shaman (6):** *Maelstrom Weapon (5 stacks)*, *Stormstrike (+20% Nature debuff)*, *Flame Shock -> Lava Burst* (opt-in), *Elemental Mastery / Nature's Swiftness*, *Elemental Focus*, *Eye of the Storm*.
  - **Paladin (5):** *Hammer of Wrath* (`<20%`), *Infusion of Light*, *Unsealed Wrath (3-stack Echo)*, *Divine Favor*, *Exorcism* (Undead/Demon, multi-locale).
  - **Hunter (3):** *Counterattack*, *Mongoose Bite* (dodge / Expose Prey), *Rapid Killing / Quick Shots*.
  - **All / Enchants / Custom (5+):** *Elune's Light*, *Revelation* & *Insight* weapon enchants, *Bloodlust / Heroism*, *Crusader* — plus 1-click **Spec Sets** (*Frost*, *Fire*, *Arcane*, *Frostfire*, *Arms*, *Fury*, *Prot*, etc.) and concentric spaced multi-layer arcs (`LEFT_1..3` / `RIGHT_1..3`, `TOP_1..2` / `BOTTOM_1..2`).
- **Lightweight Universal Zero-Taint Action Bar Glow Engine (All Bar UIs + Native Secret-Safe Combat Glows):** 4 smooth animated styles (*Blizzard Glow*, *Pixel Chase*, *Autocast Sparkle*, *Soft Pulse*) automatically discovering buttons across **Blizzard** (Bars 1–8), **ElvUI** (Bars 1–15), **Bartender4**, **Dominos**, **FlareUI**, **DragonflightUI**, **Tukui**, **NDui**, **AzeriteUI**, **GW2_UI**, **ConsolePort**, **Neuron**, **Masque**-skinned bars, and conditional/ranked **Macros** (`[@mouseover,harm]`, `(Rank X)`, multi-clause `;`, `/use 13`). Directly wired into Blizzard's native `AuraContainer` on WoW Forever 1.60 so even secret target debuffs like **Frost Nova** and **Frostbite** immediately light up *Ice Lance*, *Cone of Cold*, *Deep Freeze*, and *Frostfire Bolt* on the very first cast in combat (including **Glow Only** mode), with zero FPS hit and a **Rescan Bars (`/sf scan`)** button.
- **Original WoW Proc Sounds Preserved by Default:** All 49 built-in rules keep WoW's original built-in proc audio untouched out of the box (optional extra chimes remain selectable per spell in the **Spells** tab).
- **Active Proc Strip, Live Buff Catcher & Session Reaction Analytics:** Crisp pixel-preset floating proc strip (`Small` / `Medium` / `Large`, click-through in combat), 1-click **Live Buff Catcher** to turn any buff/trinket/custom proc into a rule, and per-session analytics (fired, used, expired, use %, average reaction time).
- **Silky Animations & 100% Frozen Previews (`/sf ss`):** Smooth, slow-breathing animations across overlays, Mouse HUD, comet trails, and button glows. Every preview mode (*Live Preview*, *Spec Set*, single-spell *Test*, *Visual Picker*, `/sf test`, `/sf ss`) stays **100% full and frozen** until you stop it or enter combat, with a 1-click toggle for looping drain preview and strip positioning.

## Screenshot Gallery Walkthrough (see the Images tab)

- **Live Combat Showcase (Frost Mage in WoW Forever 1.60):** Real combat screenshot capturing a `5s` Frostbite/Frozen crown, `14s` Fingers of Frost bright left arc + dimmed `2 -> 1` spent-stack right silhouette, live Mouse HUD, Active Proc Strip, and secret-safe action bar glows lighting *Ice Lance* and *Cone of Cold* simultaneously.
- **Class & Spec Sets Live In-Game (Mage, Warrior, Paladin):** See **Mage Frost, Fire, Arcane, and Frostfire Sets**, **Warrior Arms & Fury Sets** (complete with live *Battle Stance* / *Defensive Stance* reminders under the arcs), and **Paladin Retribution & Protection Sets** (with `3/3` stack counters, concentric inner + outer rings, and glowing top crowns) running natively inside WoW Forever 1.60 alongside the floating Active Proc Strip and Mouse HUD.
- **4-Tab Live Visual Overlay Picker:** Click **Skill Art** on any spell and the picker automatically hides the main window and docks to the right edge so the center of your screen stays completely clear — browse **WoW Side (16)**, **WoW Top (14)**, **Custom Side (13)**, and **Custom Top (10)** and watch every click preview live around your character.
- **Mouse HUD & Comet Sparkle Studio (14 Cores + 12 Trails):** Pick any of the 14 cursor rings/cores (*Comet Starburst*, *Supernova Flare*, *Arcane Rune Ring*, *Combat Reticle*, *Twin Crescent*, *Luminous Halo*, *Glacial Snowflake*, *Solar Phoenix*, *Cosmic Void Spiral*, *Dalaran Hex Sigil*, *Spectral Orb*, *Trail Only*, etc.) and 12 comet/sparkle trails (*Starlight Comet*, *Fairy Stardust*, *Rainbow Prism*, *Phoenix Flame*, *Frost Crystals*, *Arcane Orbs*, *Storm Lightning*, *Void Rift Wisps*, *Seraphim Gleam*, *Emerald Spirit*, *Crimson Fury*) and test them live on your cursor immediately.
- **Display, Action Bar Glow & Settings Tabs:** Adjust overlay scale, opacity, arc spread, X/Y offset, **Timer Size (`14px`–`40px`)**, draining arc mask, 4 zero-taint action bar glow styles (*Blizzard Glow*, *Pixel Chase*, *Autocast Sparkle*, *Soft Pulse*), crisp `Small / Medium / Large` proc strip presets, Blizzard Cooldown Manager auto-hide, and 1-click **English / Turkish** language switching.

## Combat safety & zero-taint design

- Never registers restricted `COMBAT_LOG_EVENT_UNFILTERED`, never calls `ActionButton_ShowOverlayGlow`, and never parents frames to or writes fields onto Blizzard's secure action buttons.
- All overlays, glows, and Mouse HUD frames are click-through (`EnableMouse(false)`), drop to `0 CPU` when idle, guard every API value with `issecretvalue` / `canaccessvalue`, and log any blocked call to `/sf log`.
- WoW does not allow addons to remove the operating system's hardware cursor glove; Spell Forever layers cleanly under Blizzard tooltips (`FULLSCREEN`) and automatically hides during mouselook, dragging, AoE targeting, and map views.

## Getting started

1. Install and log in on any class — everything works out of the box.
2. Type `/sf` (or click the draggable Minimap medallion) to browse your class spells, try a 1-click **Spec Set**, or customize your **Mouse HUD & Comet Trail**.
3. Use `/sf test` (or right-click the Minimap icon) for an unobstructed 100% frozen preview, or `/sf ss` for a clean screenshot showcase with no UI chrome.

**Commands:** `/sf` (window), `/sf test` (preview), `/sf ss` (clean screenshot mode), `/sf scan` (rescan action bars), `/sf mouse` (toggle Mouse HUD), `/sf lock` (lock/unlock proc strip), `/sf on` | `/sf off`, `/sf lang tr` | `/sf lang en`, `/sf harf` (native Turkish letters for custom fonts), `/sf reset`, `/sf debug`, `/sf log`.
**Key bindings:** `Esc > Key Bindings > Spell Forever`. Full **English & Turkish** interface.

## Feedback

Bugs and ideas: https://github.com/aktalaybilisim/SpellForever/issues. If the game ever reports a blocked action, `/sf log` records the exact call and timestamp. Spell Forever is free. If it helps you, you can support its development on [Buy Me a Coffee](https://buymeacoffee.com/plusworks).

---

## Türkçe

**Gelişmiş Spell Activation Overlay, reaktif/overpower büyü takipçisi, sıfır-taint aksiyon barı parlatma ve savaşa girip çıktığınızı anında hissettiren Kuyruklu Yıldız Mouse HUD eklentisi.** Tek paketle hem **WoW Forever (1.60.x)** hem **WoW Classic Era (1.15.x)** üzerinde çalışır.

**Mage** ve **tüm 9 Classic/Forever sınıfı** için sıfırdan tasarlanan Spell Forever; 30 organik oyun içi Blizzard efektini, 23 özel VFX'i, savaş içi gizli aura motorunu ve savaşa girip çıktığınızı gözünüzü hedeften ayırmadan anında gösteren yumuşak animasyonlu Mouse HUD'u bir araya getirir.

### Neler yapar

- **Anlık Savaşa Giriş / Çıkış Göstergesi (Mouse HUD Artı Özelliği):** Varsayılan **Sadece Savaşta** modunda Mouse HUD, savaşa girdiğiniz milisaniyede (`PLAYER_REGEN_DISABLED`) anında açılır ve savaştan çıktığınız anda (`PLAYER_REGEN_ENABLED`) kaybolur. Karakter portresine veya savaş yazılarına bakmadan, doğrudan imlecinizden hâlâ combat'ta mısınız yoksa su içip bineğe binebilir / gizlenebilir misiniz anında anlarsınız.
- **İmleç İçinde Canlı Büyü Cast, Channel ve GCD Halkası:** Gözünüzü aşağı cast bar'a kaydırmadan, doğrudan farenizin içindeki dairesel dolum halkasıyla cast ettiğiniz büyünün (*Fireball*, *Frostbolt*, *Pyroblast*, heal vb.) **tam ne zaman elinizden çıkacağını** anlık görürsünüz. Kanalize büyülerde (*Arcane Missiles*, *Evocation*, *Mind Flay*) geriye doğru süzülür; anlık büyüler arasında ise **Global Cooldown (GCD)** süresini tam imlecinizin ucunda takip etmenizi sağlar.
- **Mouse İmleç HUD & Kuyruklu Yıldız Stüdyosu:** Raid, zindan ve PvP karmaşasında farenizi asla kaybetmeyin.
  - **14 seçilebilir merkez halka ve çekirdek:** *Kuyruklu Yıldız*, *Süpernova Işıltı*, *Rün Çemberi*, *Savaş Nişangahı*, *Çift Hilal*, *Parlayan Hale*, *Minimal Halka*, *Buz Kristali*, *Anka Güneşi*, *Kozmik Girdap*, *Dalaran Mührü*, *Spektral Küre*, *Sadece Kuyruk (Halkasız)* ve isteğe bağlı *Otomatik (Sınıf)*.
  - **Parıltı Çekirdeği + 12 kuyruklu yıldız / parıltı izi:** İmleç ucunda yumuşak nefes alan yıldız çekirdeği ve sıfır-GC, ipeksi süzülen 12 parçacık izi (*Kuyruklu Yıldız*, *Sihirli Parıltı*, *Gökkuşağı Kuyruk*, *Anka Ateşi*, *Buz Kristali*, *Arcane Küreler*, *Şimşek Kıvılcımı*, *Kozmik Void İzi*, *Kutsal Işıltı*, *Zümrüt Yapraklar*, *Kızıl Kıvılcım* veya *Kapalı*) + 4 kuyruk uzunluğu (*Kısa*, *Orta*, *Uzun*, *Uzun Kuyruk*).
  - **Akıllı Blizzard Uyumlu Davranış:** Sağ tıkla veya sol tıkla kamera çevirirken, eşya/büyü sürüklerken, alan büyüsü hedeflerken ve Dünya Haritası / Edit Mode / Uçuş Haritası açıkken otomatik gizlenir (dönüşte kuyruk zıplaması olmaz). *Her Zaman Görünür* modunda savaş dışında %32 yumuşak saydamlığa iner ve fare durunca pürüzsüzce solar; savaşa girince, büyü cast edince veya proc gelince anında %100 parlar — tüm panellerin üstünde ama Blizzard Tooltip’lerinin altında (`FULLSCREEN`) çalışır.
  - **Tüm sınıflarda tek tutarlı stil & net boyutlar:** Seçtiğiniz Mouse HUD stili, izi ve rengi tüm karakter ve sınıflarınızda aynı kalır (Spec Seti tıklamak seçiminizi bozmaz); isterseniz *Otomatik (Sınıf)* seçeneği hâlâ açıktır. Aktif proc rengine yumuşakça geçiş yapar (`36px` / `48px` / `62px` / `78px`, 9 renk paleti, saydamlık ayarı).
- **4 Sekmeli Görsel Seçicide 53 Overlay (Her Sınıf -> Her Büyü):**
  - **30 Organik Oyun İçi Blizzard Overlay'i** (16 Yan Yay + 14 Üst/Alt Kemer — WoW Forever 1.60'ta istemcinin kendi `FileDataID` dokuları, Classic Era'da otomatik yerel `.tga` yedeği).
  - **23 Özel Spell Forever VFX** (13 Yan Yay + 10 Yaratıcı Üst/Alt VFX: *Buz Yıldız Patlaması*, *Anka Ateş Kanatları*, *Dalaran Usturlabı*, *Frostfire Girdabı*, *Kızıl Biçici Kılıç*, *Serafim Işık Halesi*, *Zümrüt Ruh Rüzgarı*, *Kozmik Void Gözü*, *Fırtına Şimşek Yayı*, *Ejderha Boynuzu*).
  - Herhangi bir büyünün **Görsel (Skill)** butonuna tıklayıp 53 kartı görsel olarak gezin, tek tıkla atayıp ekranda canlı görün (yatay/dikey oran korumalı).
- **Yerel WoW Forever 1.60 `AuraContainer` Motoru:**
  - Savaşta auralar gizli olsa bile Blizzard'ın resmi `Blizzard_AuraContainer` motoruyla **hem oyuncu proc'larını** (*Fingers of Frost*, *Missile Barrage*, *Clearcasting*, *Wake of Fire* vb.) **hem hedef debuff'larını** (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Üst Taç!) sıfır-taint ile yakalar.
  - **Yumuşak Kenarlı Gerçek Zamanlı Erime (`Mask_V` / `Mask_H`):** Kalan süre azaldıkça sert kesilme olmadan pürüzsüz biçimde erir.
  - **2 -> 1 Yükte Solgun Siluet:** *Fingers of Frost* gibi 2 yüklü büyülerde ilk yük harcandığında o taraf aniden yok olmaz; kalan son yük parlarken harcanan taraf solgun siluet (`%34`) olarak durur.
  - **Gizli Değer Korumalı Yedek Algılama:** Kilitli savaşta bile `Pyroblast`/`Fireball` cast süresi oranıyla *Hot Streak*'i ve bedava/anlık kontrolle 5 yük *Maelstrom Weapon*'ı yakalar.
- **Net, Dengeli Geri Sayım Sayaçları & Çakışmasız Yerleşim:** Yumuşak kenarlı koyu `Timer_Pill` kapsüllü kalın `FRIZQT__` geri sayım sayıları (`12s`) parlak efektlerin üstünde bile zahmetsizce okunur ve **Görünüm** sekmesinden canlı **Süre Yazı Boyutu** (`14px`–`40px`) ile ayarlanabilir. İki yan proc aynı anda açıldığında sayaçlar sol ve sağ yaylara dönüşümlü yerleştirilir; üst taç sayaçları tacın hemen üzerinde hizalanır.
- **Blizzard Kopya İkonlarını Otomatik Gizleme:** Spell Forever aktifken Blizzard Cooldown Manager ikonlarını güvenli `SetAlpha(0)` ile gizler (Edit Mode açılınca veya eklenti kapanınca otomatik geri gelir).
- **Tüm 9 Sınıfta 49 Doğrulanmış WoW Forever / Classic Era Proc ve Aktif Kritik/Sinerji Kuralı + Tek Tıkla Spec Setleri:**
  - **Mage (8):** *Hot Streak*, *Fingers of Frost*, *Frost Nova / Frostbite (Donmuş Hedef Shatter)*, *Missile Barrage*, *Clearcasting*, *Wake of Fire*, *Presence of Mind*, *Wit's End*.
  - **Warrior (6):** *Overpower* (5 sn dodge penceresi + *Battle Stance* uyarısı), *Bloodthrill* (Rend -> Overpower), *Raging Blow* (Enrage / Berserker Rage / Bloodrage), *Execute* (`<%20`), *Revenge* (5 sn pencere + *Defensive Stance* uyarısı), *Victory Rush*.
  - **Rogue (5):** *Riposte*, *5 Kombo Puanı*, *Ghostly Strike*, *Shank*, *Remorseless Attacks*.
  - **Warlock (3):** *Shadow Trance / Nightfall*, *Decimation*, *Drain Soul / Shadowburn* (`<%25`).
  - **Priest (4):** *Searing Light / Holy Purpose*, *Inner Focus*, *Blackout*, *Focused Casting / Martyrdom*.
  - **Druid (4):** *Eclipse (Starfire)*, *Omen of Clarity*, *Nature's Grace*, *5 Kombo Puanı (Kedi)*.
  - **Shaman (6):** *Maelstrom Weapon (5 yük)*, *Stormstrike (+%20 Doğa hedef debuff)*, *Flame Shock -> Lava Burst* (isteğe bağlı), *Elemental Mastery / Nature's Swiftness*, *Elemental Focus*, *Eye of the Storm*.
  - **Paladin (5):** *Hammer of Wrath* (`<%20`), *Infusion of Light*, *Unsealed Wrath (3 yük Echo)*, *Divine Favor*, *Exorcism* (Undead/Demon, çoklu dil).
  - **Hunter (3):** *Counterattack*, *Mongoose Bite* (dodge / Expose Prey), *Rapid Killing / Quick Shots*.
  - **Genel / Silah Büyüleri / Özel (5+):** *Elune's Light*, *Revelation* & *Insight* silah büyüleri, *Bloodlust / Heroism*, *Crusader* — ayrıca tek tıkla **Spec Setleri** (*Frost*, *Fire*, *Arcane*, *Frostfire*, *Arms*, *Fury*, *Prot* vb.) ve mesafeli çok katmanlı yerleşim (`LEFT_1..3` / `RIGHT_1..3`, `TOP_1..2` / `BOTTOM_1..2`).
- **Hafif Evrensel Sıfır-Taint Aksiyon Barı Parlatma (Tüm Bar UI'ları + Savaş İçi Yerel `AuraContainer` Parlamaları):** **Blizzard** (Bar 1–8), **ElvUI** (Bar 1–15), **Bartender4**, **Dominos**, **FlareUI**, **DragonflightUI**, **Tukui**, **NDui**, **AzeriteUI**, **GW2_UI**, **ConsolePort**, **Neuron**, **Masque** kaplamalı barlar ve koşullu/rank'lı **Makro** (`[@mouseover,harm]`, `(Rank X)`, çoklu `;`, `/use 13`) butonları için 4 akıcı parlama stili (*Klasik Parlama*, *Piksel Çerçeve*, *Yıldız Parıltısı*, *Yumuşak Nabız*). WoW Forever 1.60'ta doğrudan yerel `AuraContainer` motoruna bağlıdır; **Frost Nova** veya **Frostbite** ile sabitlenen hedeflerde bile savaşın ilk atışından itibaren *Ice Lance*, *Cone of Cold*, *Deep Freeze* ve *Frostfire Bolt* butonlarını anında parlatır (Sadece Parlat modunda da çalışır, sıfır FPS yükü ve **Barları Tara (`/sf scan`)** butonu ile).
- **Varsayılan Olarak Orijinal Oyun Sesleri:** Tüm 49 yerleşik kural WoW'un kendi orijinal büyü proc seslerini bozmadan korur; dileyen oyuncular **Büyüler** sekmesinden belirli büyülere isteğe bağlı ekstra uyarı sesi ekleyebilir.
- **Aktif Proc Çubuğu, Canlı Buff Yakalayıcı ve Oturum İstatistikleri:** Net piksel boyutlu sürüklenebilir Proc Çubuğu (`Küçük` / `Orta` / `Büyük`, savaşta tıklama geçirgen), gördüğünüz herhangi bir buff/trinket'i tek tıkla kurala çeviren **Canlı Buff Yakalayıcı** ve tepki süresi / kullanım verimi analizi.
- **Yumuşak & Yavaş Animasyonlar + %100 Sabit Önizleme (`/sf ss`):** Tüm yaylar, Mouse HUD, kuyruk izi ve aksiyon parlamaları göz yormayan yumuşak tempodadır. Her önizleme modu (*Canlı Önizle*, *Spec Seti*, tekil *Test*, *Görsel Seçici*, `/sf test`, `/sf ss`) siz kapatana kadar **%100 dolu ve sabit** kalır; isterseniz tek tıkla döngülü erime akışına geçebilirsiniz.

### Ekran Görüntüleri Rehberi (Images sekmesine göz atın)

- **Canlı Savaş Karesi (WoW Forever 1.60 Frost Mage):** Gerçek savaş içinde `5s` Frostbite/Donma tacı, `14s` Fingers of Frost parlak sol yay + `2 -> 1` solgun harcanmış sağ siluet, canlı Mouse HUD, Aktif Proc Çubuğu ve *Ice Lance* ile *Cone of Cold* aksiyon butonlarında eşzamanlı parlamalar.
- **Sınıf & Spec Setleri Oyun İçinde Canlı (Mage, Warrior, Paladin):** **Mage Frost, Fire, Arcane ve Frostfire Setleri**, yayların altında canlı *Battle Stance / Defensive Stance* uyarılarıyla **Warrior Arms & Fury Setleri** ve `3/3` yük sayaçlı, iç içe çift katmanlı **Paladin Retribution & Protection Setleri** WoW Forever 1.60 içinde Aktif Proc Çubuğu ve Mouse HUD ile birlikte canlı olarak görülür.
- **4 Sekmeli Canlı Görsel Overlay Seçici:** Herhangi bir büyüde **Görsel (Skill)** butonuna bastığınızda ana pencere otomatik gizlenir ve seçici sağ kenara yaslanır — **Oyun İçi Yan (16)**, **Oyun İçi Üst (14)**, **Özel Yan (13)** ve **Özel Üst (10)** sekmelerinden tıkladığınız her efekt karakterinizin etrafında anında canlı önizlenir.
- **Mouse HUD & Kuyruklu Yıldız Stüdyosu (14 Çekirdek + 12 İz):** 14 imleç halkası/çekirdeği ve 12 kuyruklu yıldız/parıltı izini (*Kuyruklu Yıldız*, *Sihirli Parıltı*, *Gökkuşağı*, *Anka Ateşi*, *Buz Kristali*, *Arcane Küreler*, *Şimşek*, *Void*, *Kutsal Işıltı*, *Zümrüt Yapraklar*, *Kızıl Kıvılcım*) kartlara tıklayarak farenizin üzerinde anında deneyin.
- **Görünüm, Aksiyon Barı Parlatma ve Ayarlar Sekmeleri:** Overlay ölçeği, saydamlık, yay açıklığı, X/Y konumu, **Süre Yazı Boyutu (`14px`–`40px`)**, eriyen süre maskesi, 4 sıfır-taint aksiyon barı parlama stili (*Klasik Parlama*, *Piksel Çerçeve*, *Yıldız Parıltısı*, *Yumuşak Nabız*), `Küçük / Orta / Büyük` proc çubuğu, Blizzard Cooldown Manager gizleme ve tek tıkla **Türkçe / İngilizce** dil değişimi.

### Savaş güvenliği ve sıfır-taint tasarım

- Kısıtlı `COMBAT_LOG_EVENT_UNFILTERED` olayını asla kaydetmez, `ActionButton_ShowOverlayGlow` çağırmaz ve Blizzard'ın güvenli aksiyon butonlarına ebeveyn bağlamaz ya da alan yazmaz.
- Tüm çerçeveler tıklama geçirgendir (`EnableMouse(false)`), boştayken `0 CPU` harcar, gizli değerlere (`issecretvalue` / `canaccessvalue`) karşı korumalıdır ve engellenen olası bir çağrıyı `/sf log` defterine kaydeder.
- WoW motoru eklentilerin işletim sistemi eldiven imlecini tamamen silmesine izin vermez; Spell Forever efektleri Blizzard Tooltip’lerinin altında (`FULLSCREEN`) temizce çalışır ve kamera çevirme, sürükleme, AoE hedefleme ile harita ekranlarında otomatik gizlenir.

### Başlarken

1. Kurun ve herhangi bir karakterle oyuna girin — eklenti hemen çalışır.
2. `/sf` yazın (veya Minimap madalyonuna tıklayın); sınıf büyülerinizi inceleyin, tek tıkla **Spec Seti** deneyin veya **Mouse HUD** sekmesinden imleç halkanızı ve kuyruklu yıldız izinizi seçin.
3. Ekranda engelsiz, %100 sabit önizleme için `/sf test` (veya Minimap'e sağ tık), tamamen barsız ekran görüntüsü için `/sf ss` yazabilirsiniz.

**Komutlar:** `/sf` (pencere), `/sf test` (önizleme), `/sf ss` (temiz ekran görüntüsü), `/sf scan` (barları tara), `/sf mouse` (Mouse HUD aç/kapat), `/sf lock` (çubuk kilidi), `/sf on` | `/sf off`, `/sf lang tr` | `/sf lang en`, `/sf harf` (özel fontlarda gerçek ş/ğ/ı), `/sf reset`, `/sf debug`, `/sf log`.
**Tuş atamaları:** `Esc > Key Bindings > Spell Forever`. Tam **Türkçe & İngilizce** arayüz.

### Geri bildirim

Hata ve öneriler: https://github.com/aktalaybilisim/SpellForever/issues. Oyun herhangi bir engelleme gösterirse `/sf log` tam çağrıyı ve zaman damgasını kaydeder. Spell Forever ücretsizdir; işine yaradıysa geliştirmeyi [Buy Me a Coffee](https://buymeacoffee.com/plusworks) üzerinden destekleyebilirsin.
