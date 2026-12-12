<p align="center"><img src="media/SpellForever_logo.png" width="320" alt="Spell Forever"></p>

# Spell Forever

[English](README.md) | **Türkçe**

World of Warcraft için **Mage** ve **diğer tüm sınıflara** özel geliştirilmiş **Spell Activation Overlay**, overpower/reaktif büyü takipçisi, sıfır-taint aksiyon barı parlatma motoru ve sınıf temalı **Mouse HUD** eklentisi.

**Tek paketle her iki istemcide de çalışır:**

| Oyun | İstemci | İndirme |
|---|---|---|
| **WoW Forever** | 1.60 (interface 16001) | `SpellForever-<version>.zip` |
| **WoW Classic Era** | 1.15 (interface 11509) | `SpellForever-<version>.zip` |

Sürüm 0.1.0. Her şey tamamen oyun içinde çalışır; masaüstü uygulaması veya internet bağlantısı gerektirmez.

---

## İçindekiler

1. [Görsel Asset Paketi ve HUD Önizlemeleri](#görsel-asset-paketi-ve-hud-önizlemeleri)
2. [Özellikler](#özellikler)
3. [Mouse İmleç HUD Sistemi](#mouse-i̇mleç-hud-sistemi)
4. [Desteklenen Sınıflar ve Büyüler](#desteklenen-sınıflar-ve-büyüler)
5. [Kurulum](#kurulum)
6. [Komutlar ve Tuş Atamaları](#komutlar-ve-tuş-atamaları)
7. [Savaş Güvenliği ve Sıfır-Taint Tasarım](#savaş-güvenliği-ve-sıfır-taint-tasarım)
8. [Geliştiriciler İçin](#geliştiriciler-i̇çin)

---

## Görsel Asset Paketi ve HUD Önizlemeleri

*(Gerçek oyun içi ekran görüntüleri yakında eklenecek — aşağıda özel hazırlanan `.tga` VFX galerisi, tek tıkla Spec Set eşleşmeleri ve Mouse HUD stilleri yer almaktadır. WoW Forever 1.60'ta ayrıca Blizzard'ın 30 organik oyun içi efekti de doğrudan `FileDataID` üzerinden dahili olarak gelir!)*

### 30 Organik Oyun İçi Blizzard Overlay + 23 Özel Spell Forever VFX

<p align="center"><img src="media/asset_gallery.png" alt="Spell Forever 53 Efekt Kataloğu"></p>

### Tek Tıkla Sınıf & Spec Setleri (Mage Frost / Fire / Arcane / Frostfire + Tüm Sınıflar)

<p align="center"><img src="media/spec_sets_gallery.png" alt="Spell Forever Sınıf ve Spec Setleri"></p>

### Mouse HUD Stilleri ve 9 Sınıf Teması

<p align="center"><img src="media/cursor_hud_preview.png" alt="Spell Forever Mouse HUD"></p>

---

## Özellikler

- **4 Sekmeli Görsel Overlay Seçici — Toplam 53 Efekt (Her Sınıf -> Her Büyü):**
  - **30 Organik Oyun İçi Blizzard Overlay'i** (16 Yan Yay + 14 Üst/Alt Kemer — WoW Forever 1.60'ta doğrudan istemcinin gömülü `FileDataID` dokularıyla sıfır yapaylık; Classic Era 1.15'te otomatik yerel `.tga` yedeği).
  - **23 Özel Spell Forever VFX** (13 Dikey Yan Yay + 10 Yaratıcı Üst/Alt VFX: *Buz Yıldız Patlaması*, *Anka Ateş Kanatları*, *Dalaran Usturlabı*, *Frostfire Girdabı*, *Kızıl Biçici Kılıç*, *Serafim Işık Halesi*, *Zümrüt Ruh Rüzgarı*, *Kozmik Void Gözü*, *Fırtına Şimşek Yayı* ve *Ejderha Boynuzu*).
  - Herhangi bir büyünün satırındaki **Görsel (Skill)** butonuna tıklayıp 53 kartı önizleyebilir, beğendiğinizi tek tıkla atayıp ekranda canlı görebilirsiniz; yatay/dikey oranlar otomatik korunur.
- **Yerel WoW Forever 1.60 / Midnight `AuraContainer` Motoru:**
  - Blizzard'ın resmi `Blizzard_AuraContainer` C++ motorunu kullanarak savaşta auralar gizli olsa bile **hem oyuncu buff'larını** (*Fingers of Frost*, *Missile Barrage*, *Clearcasting*, *Wake of Fire* vb.) **hem de hedef debuff'larını** (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Üst Kemer!) sıfır-taint ile yakalar.
  - **Gerçek Zamanlı Eriyen Süre Maskesi (`Mask_V` / `Mask_H`):** Kalan süre azaldıkça efekt pürüzsüz biçimde erir.
  - **2 -> 1 Yükte Solgun Siluet:** *Fingers of Frost* gibi 2 yüklü proc'larda her iki taraf parlak yanar; ilk büyü atıldığında harcanan taraf aniden kaybolmak yerine **solgun bir siluete (`%34`)** dönüşür, kalan son yük parlak kalır.
  - **Gizli Değer Güvenli `Hot Streak` & `Maelstrom Weapon` Algılama:** Savaşta `Pyroblast`/`Fireball` cast süresi oranıyla *Hot Streak*'i ve anında/bedava büyü kontrolüyle 5 yük *Maelstrom Weapon*'ı yakalar.
- **Blizzard Cooldown Manager İkonlarını Otomatik Gizleme:** Spell Forever aktifken Blizzard'ın kafa karıştıran `BuffIconCooldownViewer` / `BuffBarCooldownViewer` ikonlarını güvenli `SetAlpha(0)` ile gizler (Edit Mode açıldığında veya eklenti kapatıldığında anında geri gelir; **Görünüm** sekmesinden açıp kapatabilirsiniz).
- **Mesafeli Çok Katmanlı Yerleşim & Tek Tıkla Spec Setleri:** Aynı anda birden fazla yan proc geldiğinde üst üste binmek yerine mesafeli yan yana katmanlarda (`LEFT_1..3` / `RIGHT_1..3`, `TOP_1..2` / `BOTTOM_1..2`) dizilir. Her sınıf için ayrı skill görsellerine sahip tek tıkla Spec Setleri hazırdır.
- **Duruş Farkındalıklı Reaktif ve Execute Pencereleri:** Kısıtlı `COMBAT_LOG_EVENT_UNFILTERED` olmadan `UNIT_COMBAT` (`DODGE`, `PARRY`, `BLOCK`) ve `UNIT_SPELLCAST_SUCCEEDED` üzerinden *Overpower*, *Revenge*, *Riposte*, *Counterattack* ve *Mongoose Bite* için tam 5 sn pencere + *Battle Stance / Defensive Stance* ipucu verir.
- **Sıfır-Taint Aksiyon Barı Parlatma:** Blizzard barları, **Bartender4**, **ElvUI**, **Dominos** ve **Makro** (`#showtooltip`) butonları için 4 animasyonlu parlama stili (`Klasik Parlama`, `Piksel Çerçeve`, `Yıldız Parıltısı`, `Yumuşak Nabız`).
- **Sürüklenebilir Aktif Proc Çubuğu, Canlı Buff Yakalayıcı ve Oturum İstatistikleri:** Net piksel boyutlu Proc Çubuğu (`Küçük` / `Orta` / `Büyük`), tek tıkla özel proc/trinket ekleyen Canlı Buff Yakalayıcı ve tepki süresi / kullanım verimi analizi.
- **Forever Ailesi Arayüz & Türkçe / İngilizce Destek:** `PortalForever` çizgisinde Blizzard portre pencereli 6 sekmeli ayar ekranı (`Büyüler`, `Mouse HUD`, `Özel / Yakala`, `Görünüm`, `İstatistik`, `Ayarlar`), sürüklenebilir Minimap madalyonu, Addon Compartment, `Esc > Options > AddOns` sayfası ve oyun fontlarına uyumlu Türkçe harf desteği (`/sf harf`).

---

## Mouse İmleç HUD Sistemi

Kalabalık raid'lerde, zindanlarda ve PvP'de sade ve net bir imleç halkasıyla farenizi asla kaybetmeyin:

- **Savaş Başlar Başlamaz Devreye Girer:** `PLAYER_REGEN_DISABLED` anında gecikmesiz açılır (varsayılan `Sadece Savaşta`; isteğe bağlı `Her Zaman Görünür` veya `Sadece Proc Aktifken`) ve **Mouse HUD** sekmesi açıkken savaş dışında da canlı önizlenir.
- **Sınıfa Göre Otomatik Tema (`Otomatik (Sınıfa Göre)`):** Tüm 9 sınıf için hazır stil ve sınıf rengi.
- **5 Seçilebilir Geometri:** **Rün Çemberi**, **Savaş Nişangahı**, **Çift Hilal Yörünge**, **Parlayan Hale** ve **Minimal Halka**.
- **Dinamik Proc Parlaması & İç GCD / Cast Halkası:** Proc geldiğinde halka o büyünün rengine parlayıp dönüşünü hızlandırır; isteğe bağlı iç dairesel GCD ve cast ilerleme halkası içerir.
- **Net Piksel Boyutları:** `36px`, `48px`, `62px`, `78px` boyutları, özel renk paleti ve saydamlık kontrolü.

---

## Desteklenen Sınıflar ve Büyüler

| Sınıf | Hazır Proc, Reaktif, Execute ve Burst Kuralları |
|---|---|
| **Mage** | Hot Streak, Heating Up, Fingers of Frost (`400670`/`400669`, 1/2 yük solma), Brain Freeze, Missile Barrage (`400588`/`400589`), Wake of Fire (`11078`), Clearcasting, Presence of Mind, Donmuş Hedef / Frostbite Shatter (Üst), Impact, Firestarter, Arcane Blast (3+ yük), Arcane Power, Combustion, Düşük Mana (Evocation) |
| **Warrior** | Overpower (5 sn dodge penceresi + Battle Stance uyarısı), Execute (`<%20`), Revenge (5 sn block/dodge/parry penceresi), Sudden Death, Bloodsurge / Slam!, Sword and Board, Victory Rush, Enrage / Death Wish / Recklessness |
| **Rogue** | Riposte (5 sn parry penceresi), 5 Kombo Puanı (Bitirici), Remorseless Attacks, Adrenaline Rush / Blade Flurry |
| **Warlock** | Shadow Trance (Nightfall), Backlash, Molten Core, Decimation, Drain Soul / Shadowburn (`<%25`) |
| **Priest** | Surge of Light / Searing Light, Serendipity, Inner Focus, Focused Casting (Martyrdom), Power Infusion |
| **Druid** | Clearcasting (Omen of Clarity), Eclipse (Ay), Eclipse (Güneş), Nature's Grace, Predatory Swiftness, 5 Kombo Puanı (Kedi), Berserk / Nature's Swiftness |
| **Shaman** | Maelstrom Weapon (5 yük), Elemental Focus (Clearcasting), Tidal Waves, Elemental Mastery / Nature's Swiftness |
| **Paladin** | Hammer of Wrath (`<%20`), The Art of War, Infusion of Light, Divine Favor, Exorcism (Undead/Demon) |
| **Hunter** | Counterattack (5 sn parry penceresi), Mongoose Bite (5 sn dodge penceresi), Lock and Load, Rapid Killing / Quick Shots, Kill Shot (`<%20`) |
| **Genel / Özel** | Elune's Light (WoW Forever ırksal), Holy Strength (Crusader), Bloodlust / Heroism + sınırsız tek tıkla Canlı Buff Yakalayıcı & özel kurallar |

---

## Kurulum

1. [Releases](https://github.com/aktalaybilisim/SpellForever/releases) sayfasından `SpellForever-<sürüm>.zip` dosyasını indirin.
2. İçindeki `SpellForever` klasörünü oyunun `Interface\AddOns\` dizinine çıkarın:
   - WoW Forever: `World of Warcraft\_forever_\Interface\AddOns\SpellForever`
   - Classic Era: `World of Warcraft\_classic_era_\Interface\AddOns\SpellForever`
3. Oyunu yeniden başlatın; ayarları `/sf` komutuyla ya da Minimap madalyonuna tıklayarak açın.

---

## Komutlar ve Tuş Atamaları

| Komut | İşlev |
|---|---|
| `/sf` veya `/spellforever` | Ana ayar penceresini aç / kapat |
| `/sf test` | Canlı önizlemeyi aç / kapat (yaylar + çubuk + Mouse HUD) |
| `/sf mouse` | Mouse HUD'u aç / kapat |
| `/sf lock` | Sürüklenebilir Aktif Proc Çubuğu kilidini aç / kapat |
| `/sf on` / `/sf off` | Spell Forever'ı aç / kapat |
| `/sf lang tr` / `/sf lang en` | Arayüz dilini değiştir (Türkçe / İngilizce) |
| `/sf harf` | Özel fontlar için gerçek Türkçe harfleri (`ş ğ ı`) aç / kapat |
| `/sf reset` | Overlay ve çubuk konumlarını varsayılana sıfırla |
| `/sf debug` | Canlı aura, `AuraEngine` ve Cooldown Manager tanı bilgisi yazdır |
| `/sf log` | Son hata/engelleme kayıtlarını göster |

**Tuş Atama (`Esc > Key Bindings > Spell Forever`):**
- Ayar penceresini aç / kapat
- Canlı önizlemeyi aç / kapat
- Proc çubuğunu kilitle / aç

---

## Savaş Güvenliği ve Sıfır-Taint Tasarım

- Kısıtlı `COMBAT_LOG_EVENT_UNFILTERED` olayını asla kaydetmez, Blizzard'ın `ActionButton_ShowOverlayGlow` fonksiyonunu çağırmaz ve güvenli aksiyon butonlarına ebeveyn (parent) bağlamaz ya da alan yazmaz.
- Aksiyon barı parlamaları `UIParent` altındaki güvenli olmayan çerçevelerde salt-okunur ekran koordinatlarıyla (`GetCenter` / `GetWidth` / `GetHeight`) konumlanır.
- WoW Forever 1.60'ta savaş içi gizli auralar için Blizzard'ın resmi `Blizzard_AuraContainer` motorunu kullanır; Blizzard Cooldown Manager ikonlarını `:Hide()` yerine güvenli `SetAlpha(0)` ile gizler.
- Tüm overlay, parlama ve Mouse HUD çerçeveleri tıklama geçirgendir (`EnableMouse(false)`), boştayken `OnUpdate` durdurulur (`0 CPU`), tüm değerler `issecretvalue` / `canaccessvalue` korumalıdır ve herhangi bir `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` olayı `/sf log` defterine kaydedilir.

---

## Geliştiriciler İçin

```powershell
# Lua 5.1 sözdizimi kontrolü, birim testleri ve savaş korumalı sahte oyun simülasyonu
Set-Location tools\test
npm install
npm test
npm run globals:strict

# Yayın zip paketini oluştur (.release/SpellForever-<sürüm>.zip)
powershell -NoProfile -File tools\package.ps1

# Logo, overlay, erime maskesi ve Mouse HUD .tga dokularını yeniden üret
python tools\make_logo.py
python tools\build_tga_assets.py
python tools\make_cursor_hud.py
```

[MIT Lisansı](LICENSE) ile lisanslanmıştır.
