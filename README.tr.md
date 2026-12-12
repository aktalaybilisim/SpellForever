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

*(Oyun içi gerçek ekran görüntüleri yakında eklenecek — aşağıda özel hazırlanan `.tga` büyü aktivasyon yayları, Mouse HUD çeşitleri ve savaş HUD önizlemeleri yer almaktadır.)*

### 20 Özel El Çizimi Büyü Aktivasyon Yayı / Tacı + Parlama Dokuları ve Logo

<p align="center"><img src="media/asset_gallery.png" alt="Spell Forever 20 Asset Paketi"></p>

### Tek Tıkla Sınıf & Spec Setleri (Mage Frost / Fire / Arcane / Frostfire + Tüm Sınıflar)

<p align="center"><img src="media/spec_sets_gallery.png" alt="Spell Forever Sınıf ve Spec Setleri"></p>

### Oyun İçi Savaş HUD Önizlemeleri (Mage, Warrior ve Diğer Sınıflar)

<p align="center"><img src="media/ingame_mockups.png" alt="Spell Forever Oyun İçi HUD Önizlemeleri"></p>

### Mouse HUD Stilleri ve 9 Sınıf Teması

<p align="center"><img src="media/cursor_hud_preview.png" alt="Spell Forever Mouse HUD"></p>

---

## Özellikler

- **Özel Warcraft Tarzı Büyü Yayları (Eksik Doku Sorunu Yok):** 9 adet yüksek çözünürlüklü, 2'nin kuvveti boyutlu şeffaf `.tga` yay ve taç (`Arc_Fire`, `Arc_Frost`, `Arc_Arcane`, `Arc_Blade`, `Arc_Shadow`, `Arc_Holy`, `Arc_Nature`, `Crown_Frostfire`, `Crown_Execute`). Yan yaylar oyun içinde otomatik aynalanarak Sol + Sağ çifti oluşturur; taçlar hem Üst hem Alt yuva olarak kullanılır.
- **Çakışmasız Akıllı Yuva Yerleşimi:** Aynı anda birden fazla proc açıldığında (örneğin *Hot Streak* + *Fingers of Frost* + *Brain Freeze*), en yüksek öncelikli büyü ana yuvasını alır, diğerleri üst üste binmek yerine otomatik olarak boş yuvalara yerleşir.
- **Canlı Geri Sayım, Acil Yanıp Sönme ve Kısayol Tuşu:** Her aktif overlay kalan süreyi (`4.2 sn`, `2.5 sn` altında kırmızı acil uyarı), yük (stack) sayısını (`2/2`, `5/5`), duruş ipucunu (örneğin Berserker/Defensive Stance'te *Overpower* gelince *Battle Stance!* uyarısı) ve aksiyon barınızdaki gerçek kısayol tuşunu (`[Q]`, `[S-F]`) gösterir.
- **Duruş Farkındalıklı Savaş Günlüğü Takibi:** `SWING_MISSED` / `SPELL_MISSED` (`DODGE`, `PARRY`, `BLOCK`) olaylarını anlık yakalayarak *Overpower*, *Revenge*, *Riposte*, *Counterattack* ve *Mongoose Bite* için tam 5 saniyelik geri sayım açar.
- **Sıfır-Taint Aksiyon Barı Parlatma:** Blizzard barları, **Bartender4**, **ElvUI**, **Dominos** ve **Makro** (`#showtooltip`) butonları için 4 animasyonlu parlama stili (`Klasik Parlama`, `Piksel Çerçeve`, `Yıldız Parıltısı`, `Yumuşak Nabız`). Güvenli Blizzard butonlarını asla kirletmez (taint yapmaz).
- **Sürüklenebilir Aktif Proc Çubuğu:** Net piksel boyut seçenekleriyle (`Küçük` / `Orta` / `Büyük` — bulanık `SetScale` yok) aktif proc'ları öncelik ve en kısa kalan süreye göre mikro süre çubuğuyla listeler.
- **Canlı Buff Yakalayıcı ve Özel Kurallar:** Karakterinize gelen son buff/proc'ları otomatik yakalar; herhangi bir WoW Forever özel büyüsünü, set bonusunu veya trinket proc'unu tek tıkla overlay kuralına dönüştürebilir ya da Spell ID / Ad ile manuel ekleyebilirsiniz.
- **Oturum Proc İstatistikleri:** Kaç proc tetiklendi, kaçı kullanıldı, kaçı süresi dolup boşa gitti, kullanım verimi (%) ve ortalama tepki süreniz (sn) anlık hesaplanır.
- **Forever Ailesi Arayüz & Türkçe / İngilizce Destek:** `PortalForever` ile aynı çizgide Blizzard portre pencereli 6 sekmeli ayar ekranı (`Büyüler`, `Mouse HUD`, `Özel / Yakala`, `Görünüm`, `İstatistik`, `Ayarlar`), sürüklenebilir Minimap butonu, Addon Compartment ve `Esc > Options > AddOns` sayfası. Oyun fontlarıyla uyumlu Türkçe harf desteği (`/sf harf`).

---

## Mouse İmleç HUD Sistemi

Kalabalık raid'lerde ve PvP'de hem imlecinizi kaybetmeyin hem de proc'ları gözünüzü imleçten ayırmadan yakalayın:

- **Sınıfa Göre Otomatik Tema (`Otomatik (Sınıfa Göre)`):** Her sınıfın kendi imzası olan stil ve renk hazır gelir (Mage: Rün Çemberi, Warrior/Hunter: Savaş Nişangahı, Rogue/Druid: Çift Hilal Yörünge, Priest/Paladin: Parlayan Hale, Warlock/Shaman: Fel/Fırtına Rünü).
- **5 Seçilebilir Geometri:** Oyuncular istedikleri zaman **Rün Çemberi**, **Savaş Nişangahı**, **Çift Hilal Yörünge**, **Parlayan Hale** veya **Minimal Halka** arasında tek tıkla geçiş yapabilir.
- **Dinamik Proc Tepkisi ve İmleç Yanı Mini İkon:** Bir proc veya Overpower tetiklendiğinde imleç halkası anında o büyünün rengine parlar, dönüşü hızlanır ve isteğe bağlı olarak imlecin hemen yanında aktif büyü ikonu + kalan süre + kısayol tuşu görünür.
- **İç GCD / Cast İlerleme Halkası:** Global Cooldown ve aktif cast/channel ilerlemesini imlecin içinde dairesel olarak gösterir.
- **Esnek Görünürlük ve Boyut:** `Her Zaman Görünür`, `Sadece Savaşta` veya `Sadece Proc Aktifken` modları; `36px`, `48px`, `62px`, `78px` boyutları, özel renk paleti ve saydamlık ayarı.

---

## Desteklenen Sınıflar ve Büyüler

| Sınıf | Hazır Proc, Reaktif, Execute ve Burst Kuralları |
|---|---|
| **Mage** | Hot Streak, Heating Up, Fingers of Frost, Brain Freeze, Missile Barrage, Clearcasting, Presence of Mind, Donmuş Hedef (Shatter), Impact, Firestarter, Arcane Blast (3+ yük), Arcane Power, Combustion, Düşük Mana (Evocation) |
| **Warrior** | Overpower (5 sn dodge penceresi + Battle Stance uyarısı), Execute (`<%20`), Revenge (5 sn block/dodge/parry penceresi), Sudden Death, Bloodsurge / Slam!, Sword and Board, Victory Rush, Enrage / Death Wish / Recklessness |
| **Rogue** | Riposte (5 sn parry penceresi), 5 Kombo Puanı (Bitirici), Remorseless Attacks, Adrenaline Rush / Blade Flurry |
| **Warlock** | Shadow Trance (Nightfall), Backlash, Molten Core, Decimation, Drain Soul / Shadowburn (`<%25`) |
| **Priest** | Surge of Light, Serendipity, Inner Focus, Focused Casting (Martyrdom), Power Infusion |
| **Druid** | Clearcasting (Omen of Clarity), Eclipse (Ay), Eclipse (Güneş), Nature's Grace, Predatory Swiftness, 5 Kombo Puanı (Kedi), Berserk / Nature's Swiftness |
| **Shaman** | Maelstrom Weapon (5 yük), Elemental Focus (Clearcasting), Tidal Waves, Elemental Mastery / Nature's Swiftness |
| **Paladin** | Hammer of Wrath (`<%20`), The Art of War, Infusion of Light, Divine Favor, Exorcism (Undead/Demon) |
| **Hunter** | Counterattack (5 sn parry penceresi), Mongoose Bite (5 sn dodge penceresi), Lock and Load, Quick Shots / Improved Steady Shot, Kill Shot (`<%20`) |
| **Genel / Özel** | Elune's Light (WoW Forever ırksal), Holy Strength (Crusader), Bloodlust / Heroism + sınırsız tek tıkla Canlı Buff Yakalayıcı & özel kurallar |

---

## Kurulum

1. [Releases](https://github.com/aktalaybilisim/SpellForever/releases) sayfasından `SpellForever-<sürüm>.zip` dosyasını indirin.
2. İçindeki `SpellForever` klasörünü oyunun `Interface\AddOns\` dizinine çıkarın:
   - WoW Forever: `World of Warcraft\_forever_\Interface\AddOns\SpellForever`
   - Classic Era: `World of Warcraft\_classic_era_\Interface\AddOns\SpellForever`
3. Oyunu yeniden başlatın veya `/reload` yazın; ayarları `/sf` komutuyla ya da Minimap madalyonuna tıklayarak açın.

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
| `/sf log` | Son hata/engelleme kayıtlarını göster |

**Tuş Atama (`Esc > Key Bindings > Spell Forever`):**
- Ayar penceresini aç / kapat
- Canlı önizlemeyi aç / kapat
- Proc çubuğunu kilitle / aç

---

## Savaş Güvenliği ve Sıfır-Taint Tasarım

- Blizzard'ın `ActionButton_ShowOverlayGlow` fonksiyonunu çağırmaz ve güvenli aksiyon butonlarına hiçbir özel alan yazmaz.
- Tüm overlay, parlama ve Mouse HUD çerçeveleri tıklama geçirgendir (`EnableMouse(false)`), güvenli (secure) değildir ve boştayken `OnUpdate` döngüsünü durdurur (`0 CPU`).
- Modern istemci gizli değer (`issecretvalue`) korumaları ve `ADDON_ACTION_BLOCKED` / `ADDON_ACTION_FORBIDDEN` kayıt defteri (`/sf log`) dahildir.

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

# Logo, overlay ve Mouse HUD .tga dokularını yeniden üret
python tools\make_logo.py
python tools\build_tga_assets.py
python tools\make_cursor_hud.py
```

[MIT Lisansı](LICENSE) ile lisanslanmıştır.
