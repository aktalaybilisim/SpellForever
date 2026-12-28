<p align="center"><img src="media/SpellForever_logo.png" width="320" alt="Spell Forever"></p>

# Spell Forever

[English](README.md) | **Türkçe**

World of Warcraft için **Mage** ve **diğer tüm sınıflara** özel geliştirilmiş **Spell Activation Overlay**, overpower/reaktif büyü takipçisi, sıfır-taint aksiyon barı parlatma motoru ve **Kuyruklu Yıldız Mouse HUD** eklentisi.

**Oyunun kendi Edit Mode'unda taşınır ve boyutlandırılır:** proc görselleri tek grup olarak ya da her yan ayrı ayrı, proc çubuğu kendi kutusunda (`Esc > Edit Mode`).

**Tek paketle her iki istemcide de çalışır:**

| Oyun | İstemci | İndirme |
|---|---|---|
| **WoW Forever** | 1.60 (interface 16001) | `SpellForever-<version>.zip` |
| **WoW Classic Era** | 1.15 (interface 11509) | `SpellForever-<version>.zip` |

Sürüm 0.4.0. Her şey tamamen oyun içinde çalışır; masaüstü uygulaması veya internet bağlantısı gerektirmez.

---

## İçindekiler

1. [Oyun İçi Ekran Görüntüleri ve Görsel Önizlemeler](#oyun-i̇çi-ekran-görüntüleri-ve-görsel-önizlemeler)
2. [Özellikler](#özellikler)
3. [Mouse İmleç HUD & Kuyruklu Yıldız Stüdyosu](#mouse-i̇mleç-hud--kuyruklu-yıldız-stüdyosu)
4. [Desteklenen Sınıflar ve Büyüler](#desteklenen-sınıflar-ve-büyüler)
5. [Kurulum](#kurulum)
6. [Komutlar ve Tuş Atamaları](#komutlar-ve-tuş-atamaları)
7. [Savaş Güvenliği ve Sıfır-Taint Tasarım](#savaş-güvenliği-ve-sıfır-taint-tasarım)
8. [Geliştiriciler İçin](#geliştiriciler-i̇çin)

---

## Oyun İçi Ekran Görüntüleri ve Görsel Önizlemeler

### WoW Forever 1.60 Canlı Savaş — Frostbite Tacı + Fingers of Frost (2 → 1 Solgun Yük) + Gizli Aura Güvenli Aksiyon Barı Parlaması (`Ice Lance` & `Cone of Cold`) + Mouse HUD

<p align="center"><img src="media/shot_mage_frost_combat.png" alt="Spell Forever canlı Frost Mage savaşı — Frostbite tacı, Fingers of Frost, solgun harcanmış yay, Mouse HUD ve parlayan Ice Lance ile Cone of Cold butonları"></p>

**WoW Forever 1.60** içinden canlı çekilmiş ekran görüntüleri — Mage (*Frost*, *Fire*, *Arcane*, *Frostfire*), Warrior (*Arms*, *Fury* ve duruş uyarıları), Paladin (*Ret*, *Prot*) Spec Setleri, mesafeli çok katmanlı yaylar, üst taçlar, aktif proc çubuğu ve Mouse HUD:

| Mage — Frost Set | Mage — Fire Set |
|---|---|
| <p align="center"><img src="media/shot_mage_frost.png" alt="Spell Forever Mage Frost Set oyun içi"></p> | <p align="center"><img src="media/shot_mage_fire.png" alt="Spell Forever Mage Fire Set oyun içi"></p> |

| Mage — Arcane Set | Mage — Frostfire Set |
|---|---|
| <p align="center"><img src="media/shot_mage_arcane.png" alt="Spell Forever Mage Arcane Set oyun içi"></p> | <p align="center"><img src="media/shot_mage_frostfire.png" alt="Spell Forever Mage Frostfire Set oyun içi"></p> |

| Warrior — Arms Set | Warrior — Fury Set |
|---|---|
| <p align="center"><img src="media/shot_warrior_arms.png" alt="Spell Forever Warrior Arms Set oyun içi"></p> | <p align="center"><img src="media/shot_warrior_fury.png" alt="Spell Forever Warrior Fury Set oyun içi"></p> |

| Paladin — Ret Set | Paladin — Prot Set |
|---|---|
| <p align="center"><img src="media/shot_paladin_ret.png" alt="Spell Forever Paladin Ret Set oyun içi"></p> | <p align="center"><img src="media/shot_paladin_prot.png" alt="Spell Forever Paladin Prot Set oyun içi"></p> |

### Canlı Görsel Overlay Seçici, Mouse HUD Stüdyosu ve Ayar Penceresi

| 5 Sekmeli Görsel Seçici: Oyunun Çerçevelerinde Buff'ın Kendi İkonu |
|---|
| <p align="center"><img src="media/shot_ui_picker_icon.png" alt="Spell Forever görsel seçici, Buff İkonu sekmesi: içinde buff ikonu olan 25 oyun çerçevesi"></p> |

| Mouse HUD — 14 İmleç Halkası ve Çekirdek Stili | Mouse HUD — 12 Kuyruklu Yıldız & Parıltı İzi |
|---|---|
| <p align="center"><img src="media/shot_ui_cursor_styles.png" alt="Spell Forever 14 İmleç Stili"></p> | <p align="center"><img src="media/shot_ui_comet_trails.png" alt="Spell Forever 12 Kuyruklu Yıldız İzi"></p> |

| Görünüm, Aksiyon Barı Parlatma & Proc Çubuğu | Genel Ayarlar ve Türkçe / İngilizce Dil Seçimi |
|---|---|
| <p align="center"><img src="media/shot_ui_display.png" alt="Spell Forever Görünüm Ayarları"></p> | <p align="center"><img src="media/shot_ui_settings.png" alt="Spell Forever Genel Ayarlar"></p> |

### Oyunun Edit Mode'unda Tek Grup ya da Her Görsel Ayrı

<p align="center"><img src="media/gallery/12_settings.gif" alt="Spell Forever proc görselleri oyunun Edit Mode'unda tek kutu: aç, sürükle, kaydet"></p>

### Kalkan Çubuğu, Barlar, Açık Mühür ve Kamera

<p align="center"><img src="media/gallery/13_shield.jpg" alt="Kalkanınızın ne kadarı kaldı"></p>

<p align="center"><img src="media/gallery/14_bars.gif" alt="Koruma büyülerinin de barı var"></p>

<p align="center"><img src="media/gallery/15_seal.jpg" alt="Açık mühür, çerçevede saniyesiyle"></p>

<p align="center"><img src="media/gallery/17_mana.gif" alt="Paladin'ler, mananız boşa gitmesin: mührün düğmesi geriye sayar, son saniyelere kadar tuşu bir şey atmaz, sonra parlar"></p>

<p align="center"><img src="media/gallery/18_seals.jpg" alt="Bütün mühürlerde çalışır: Büyüler sekmesindeki ayarları"></p>

<p align="center"><img src="media/gallery/19_switch.jpg" alt="Mühürler arasında geçiş serbest: yalnız açık olan mühür kilitlidir"></p>

<p align="center"><img src="media/gallery/20_keep.gif" alt="Ne zaman yeniden basacağını bil: Battle Shout, Slice and Dice ve totemler düğmelerinde geri sayar, son saniyelerde parlar"></p>

Aynı geri sayım, kilitsiz olarak, warrior'ın Battle Shout'unda, rogue'un Slice and Dice'ında ve shaman'ın totemlerinde de var: **Büyüler** sekmesinde sınıfın ilk satırı.

<p align="center"><img src="media/gallery/16_camera.jpg" alt="Kamerayı izleyen görseller ve barlar"></p>

### 110 Görsel: Oyunun Proc Görselleri, Buff'ın Kendi İkonu İçin Çerçeveler ve Bizimkiler

<p align="center"><img src="media/gallery/08_pictures.jpg" alt="Spell Forever görselleri: oyunun kendi proc görselleri ve içinde buff ikonu olan çerçeveleri"></p>

### Tek Tıkla Sınıf & Spec Setleri (Mage Frost / Fire / Arcane / Frostfire + Tüm Sınıflar)

<p align="center"><img src="media/spec_sets_gallery.png" alt="Spell Forever Sınıf ve Spec Setleri"></p>

Her sınıfın, spec'i ne olursa olsun kullanabileceği bir seti daha var; hepsi oyunun kendi proc görsellerinden (WoW Forever):

<p align="center"><img src="media/class_sets.jpg" alt="Spell Forever sınıf setleri: Rün, Kan, Gece, Kıyamet, Hiçlik, Tutulma, Element, Alevli Kılıç ve Ok"></p>

### Mouse HUD & Kuyruklu Yıldız Stüdyosu Önizlemeleri

<p align="center"><img src="media/cursor_hud_preview.png" alt="Spell Forever Mouse HUD"></p>

---

## Özellikler

- **5 Sekmeli Görsel Seçici — Toplam 110 Görsel (Her Sınıf -> Her Büyü):**
  - **İçinde Buff'ın Kendi İkonu Olan 25 Oyun Çerçevesi** (üstte veya altta; 18'i Classic Era 1.15'te de var).
  - **62 Organik Oyun İçi Blizzard Overlay'i** (37 Yan Yay + 25 Üst/Alt Kemer — WoW Forever 1.60'ta doğrudan istemcinin gömülü `FileDataID` dokularıyla sıfır yapaylık; Classic Era 1.15'te otomatik yerel `.tga` yedeği).
  - **23 Özel Spell Forever VFX** (13 Dikey Yan Yay + 10 Yaratıcı Üst/Alt VFX: *Buz Yıldız Patlaması*, *Anka Ateş Kanatları*, *Dalaran Usturlabı*, *Frostfire Girdabı*, *Kızıl Biçici Kılıç*, *Serafim Işık Halesi*, *Zümrüt Ruh Rüzgarı*, *Kozmik Void Gözü*, *Fırtına Şimşek Yayı* ve *Ejderha Boynuzu*).
  - Herhangi bir büyünün satırındaki **Görsel (Skill)** butonuna tıklayıp bütün kartları önizleyebilir, beğendiğinizi tek tıkla atayıp ekranda canlı görebilirsiniz; yatay/dikey oranlar otomatik korunur.
- **Yerel WoW Forever 1.60 / Midnight `AuraContainer` Motoru:**
  - Blizzard'ın resmi `Blizzard_AuraContainer` C++ motorunu kullanarak savaşta auralar gizli olsa bile **hem oyuncu buff'larını** (*Fingers of Frost*, *Missile Barrage*, *Clearcasting*, *Wake of Fire* vb.) **hem de hedef debuff'larını** (*Frostbite*, *Frost Nova*, *Freeze*, *Deep Freeze* -> Üst Kemer!) sıfır-taint ile yakalar.
  - **Gerçek Zamanlı Eriyen Süre Maskesi (`Mask_V` / `Mask_H`):** Kalan süre azaldıkça efekt pürüzsüz biçimde erir.
  - **2 -> 1 Yükte Solgun Siluet:** *Fingers of Frost* gibi 2 yüklü proc'larda her iki taraf parlak yanar; ilk büyü atıldığında harcanan taraf aniden kaybolmak yerine **solgun bir siluete (`%34`)** dönüşür, kalan son yük parlak kalır.
  - **Gizli Değer Güvenli `Hot Streak` & `Maelstrom Weapon` Algılama:** Savaşta `Pyroblast`/`Fireball` cast süresi oranıyla *Hot Streak*'i ve anında/bedava büyü kontrolüyle 5 yük *Maelstrom Weapon*'ı yakalar.
- **Çift Proc İkonu Yok:** WoW Forever'da procları oyunun kendi Cooldown Manager ikonları gösterir, Spell Forever aynısını bir daha çizmez. **Görünüm > Proc İkonları** ile Spell Forever çubuğuna geçebilir (o zaman oyunun ikonları gizlenir) ya da ikisini de kapatabilirsiniz. Classic Era'da Cooldown Manager yoktur, orada çubuk kullanılır.
- **Mesafeli Çok Katmanlı Yerleşim, Net Geri Sayım Sayaçları & Tek Tıkla Spec Setleri:** Aynı anda birden fazla yan proc geldiğinde üst üste binmek yerine mesafeli yan yana katmanlarda (`LEFT_1..3` / `RIGHT_1..3`, `TOP_1..2` / `BOTTOM_1..2`) dizilir; 1. katman sayacı solda, 2. katman sayacı sağda açılarak sıfır çakışma sağlar. Yumuşak koyu kapsüllü kalın `FRIZQT__` sayaçlar ve **Görünüm** sekmesindeki canlı **Süre Yazı Boyutu** (`14px`–`40px`) ayarıyla her zemin üstünde rahatça okunur. Her sınıf için ayrı skill görsellerine sahip tek tıkla Spec Setleri hazırdır.
- **Duruş Farkındalıklı Reaktif ve Execute Pencereleri:** Kısıtlı `COMBAT_LOG_EVENT_UNFILTERED` olmadan `UNIT_COMBAT` (`DODGE`, `PARRY`, `BLOCK`) ve `UNIT_SPELLCAST_SUCCEEDED` üzerinden *Overpower*, *Revenge*, *Riposte*, *Counterattack* ve *Mongoose Bite* için tam 5 sn pencere + *Battle Stance / Defensive Stance* ipucu verir.
- **Hafif Evrensel Sıfır-Taint Aksiyon Barı Parlatma (Tüm Bar UI'ları + Savaş İçi Yerel `AuraContainer` Desteği):** **Blizzard**, **ElvUI**, **Bartender4**, **Dominos**, **FlareUI**, **DragonflightUI**, **Tukui**, **NDui**, **AzeriteUI**, **GW2_UI**, **ConsolePort**, **Neuron**, **Masque** kaplamalı barlar ve koşullu/rank'lı **Makro** (`[@mouseover,harm]`, `(Rank X)`, çoklu `;`, `/use 13`) butonları için oyunun kendi görsellerinden 6 animasyonlu parlama stili (`WoW Proc Parlaması`, `WoW Yumuşak Parlama`, `WoW Yıldız Parıltısı`, `WoW Rün Parlaması`, `WoW Klasik Karınca`, `WoW Buton Işığı`); aynı butonu birden çok proc isterse her biri için renkli küçük bir nokta çıkar. WoW Forever 1.60'ta doğrudan yerel `AuraContainer` motoruyla beslendiği için **Frost Nova / Frostbite** ile donan hedeflerde bile savaşın ilk anından itibaren *Ice Lance*, *Cone of Cold*, *Deep Freeze* ve *Frostfire Bolt* butonlarını anında parlatır (Sadece Parlat modunda da çalışır, sıfır FPS yükü).
- **Oyunun Edit Mode'unda Yerleştirme:** `Esc > Edit Mode`, sonra **Spell Forever** kutusuna tıklayın. Tüm proc görselleri ve sayaçları tek grup olarak taşınır ve büyür; sol, sağ, üst ve alt görselin ayrıca kendi kutusu vardır (yer, boyut): sol ve sağ birlikte gider, `Shift` ile sürüklenen tek başına. **Yan görseller** iki yanda çıkan procları tek yana alır; *Fingers of Frost*'un iki görseli de orada durur, altında `2/2`, sonra `1/2` yazar. **Hepsini kilitle** her şeyi birlikte taşıyan tek kutu bırakır. Açıksa Aktif Proc Çubuğu'nun kendi kutusu vardır (yer, boyut, sol / orta / sağ), Kalkan Çubuğu'nun ve diğer her çubuğun (yer, boyut, sol / sağ), her Buff İkonu çerçevesinin de (yer, boyut). Hepsi ızgaraya, ekranın ortasına ve diğer çerçevelere yapışır, bir tarafın çubukları birlikte taşınır (`Shift` ile sürüklenen tek başına), siz yerleştirirken örnek gösterir ve her Edit Mode düzeni için yerini ayrı hatırlar.
- **Kamerayı İzler:** Kamera yaklaşınca görseller ve çubuklar karakterin üstüne binmez; onunla birlikte büyür ve dışarı açılır. Duvarların kamerayı yaklaştırdığı kapalı mekânlarda baştan biraz dışarıda dururlar. Binekteyken yukarı, bineğin gövdesinin üstüne çıkarlar. Ayarları, proc görsellerinin Edit Mode'daki kutusundadır.
- **İkonlu Çerçeveler:** Geri sayım buff'ın ikonunun içindedir, üstünde oyunun cooldown gölgesi döner. Büyü bitince çerçeve yıldızla, parlayıp dağılarak, içine çekilerek, sönüp düşerek ya da yumuşakça kaybolur: **Edit Mode > Bitiş efekti**.
- **Kalkan Çubuğu (WoW Forever):** Karakterinizin yanındaki görsel, kalkanınız harcandıkça yukarıdan aşağı boşalır; altında kalan miktar yazar. Savaşta da çalışır. Mage (%100 dolu bir *Ice Barrier*'dır, üstüne *Fire Ward* ya da *Frost Ward* atılsa da; tek başına bir ward yalnız kendi çubuğunda görünür) ve Priest (*Power Word: Shield*) için açık gelir; diğer sınıflar **Çubuklar** sekmesinden açıp üzerlerindeki her kalkanı görebilir. **Çubuklar** sekmesindeki **Altında süre** kutusu kalan saniyeyi de yazar; oyunun Cooldown Manager'ı kapalıysa orada saniyesiyle kalkanın ikonu durur. Bir ward da açıksa her çubuk yalnız kendi miktarını gösterir.
- **Tek Buff Çubukları:** Sınıfınızın savunma büyüleri için aynı türden çubuklar: *Fire Ward*, *Frost Ward*, *Mana Shield* ve *Ice Block* (Mage), *Inner Fire* (Priest), *Holy Shield* ve *Divine Shield* (Paladin), *Lightning Shield* ve *Earth Shield* (Shaman), *Shield Block* ve *Shield Wall* (Warrior), *Evasion* (Rogue), *Barkskin* ve *Frenzied Regeneration* (Druid), *Deterrence* (Hunter). Kalan süreye ya da yüke göre boşalırlar. WoW Forever'da iki ward ne kadar hasar daha emeceğini savaşta da gösterir: *Fire Ward* yalnız ateş, *Frost Ward* yalnız buz hasarıyla azalır, geri kalan her şey *Ice Barrier*'dan düşer. Bir vuruşu ikisi de alabiliyorsa önce attığınız kalkan önce harcanır.
- **Çubuklar Sekmesi:** Sınıfınızın her çubuğu için aç / kapat, görsel ve taraf seçimi. Sayılar kapatılabilir; oyunun Cooldown Manager'ı kapalıyken onun yerine çıkan ikonlar da. Bir tarafın çubukları sabit boşlukla tek sırada durur: ilk açılan karakterinizin yanında, sonraki onun arkasındadır. Biri bitince arkasındakiler öne kayar, yeniden açılınca yerine döner. Proc görselleri her iki yanda iki çubuğa yer bırakır. **Karakterin iki yanına diz** iki sırayı karakterinizden aynı uzaklığa koyar. Her çubuğun Edit Mode'da kendi kutusu vardır.
- **Aktif Proc Çubuğu, Canlı Buff Yakalayıcı ve Oturum İstatistikleri:** Net piksel boyutlu Proc Çubuğu (`Küçük` / `Orta` / `Büyük`), tek tıkla özel proc/trinket ekleyen Canlı Buff Yakalayıcı (görseli ve yeri ekledikten sonra da değişir) ve tepki süresi / kullanım verimi analizi.
- **Yumuşak & Yavaş Animasyonlar + %100 Sabit Önizleme (`/sf ss`):** Tüm yaylar, Mouse HUD, kuyruk izi ve buton parlamaları göz yormayan akıcı hızdadır; erime maskeleri (`Mask_V` / `Mask_H`) yumuşak kenarlıdır. Tüm önizlemeler (*Canlı Önizle*, *Spec Seti*, tekil *Test*, *Görsel Seçici*, `/sf test`, `/sf ss`) siz kapatana kadar %100 dolu ve sabit kalır.
- **Forever Ailesi Arayüz & Türkçe / İngilizce Destek:** `PortalForever` çizgisinde Blizzard portre pencereli 7 sekmeli ayar ekranı (`Büyüler`, `Mouse HUD`, `Özel / Yakala`, `Görünüm`, `Çubuklar`, `İstatistik`, `Ayarlar`), sürüklenebilir Minimap madalyonu (`Shift` + sol tık gizler, `/sf minimap` geri getirir), Addon Compartment, `Esc > Options > AddOns` sayfası ve oyun fontlarına uyumlu Türkçe harf desteği (`/sf harf`).

---

## Mouse İmleç HUD & Kuyruklu Yıldız Stüdyosu

Kalabalık raid'lerde, zindanlarda ve PvP'de **14 seçilebilir imleç halkası/çekirdeği** ve **12 kuyruklu yıldız / parıltı parçacık iziyle** farenizi asla kaybetmeyin — tüm sınıflarda tutarlı ve yumuşak animasyonlu:

- **Anlık Savaşa Giriş / Çıkış Göstergesi:** Savaşa girdiğiniz anda (`PLAYER_REGEN_DISABLED`) gecikmesiz açılır, savaştan çıktığınız anda (`PLAYER_REGEN_ENABLED`) kaybolur (varsayılan `Sadece Savaşta`; isteğe bağlı `Her Zaman Görünür` veya `Sadece Proc Aktifken`). Gözünüzü portreye çevirmeden, doğrudan imlecinizden hâlâ savaşta mısınız yoksa su içip bineğe binebilir / gizlenebilir misiniz anında anlarsınız.
- **İmleç İçinde Canlı Büyü Cast, Channel ve GCD Halkası:** Aşağıdaki cast bar'a bakmadan, doğrudan farenizin içindeki dairesel dolum halkasıyla cast ettiğiniz büyünün (*Fireball*, *Frostbolt*, *Pyroblast*, heal vb.) **tam ne zaman elinizden çıkacağını** canlı görün. Kanalize büyülerde (*Arcane Missiles*, *Evocation*, *Mind Flay*) geriye doğru süzülür; anlık büyüler arasında ise **Global Cooldown (GCD)** süresini tam imlecinizin ucunda takip edersiniz (WoW Forever 1.60 / Midnight gizli süre desteği dahil).
- **14 İmleç Halkası ve Çekirdek Stili (Tüm Sınıflarda Tek Tutarlı Stil):** Seçtiğiniz stil, renk ve iz tüm karakter ve sınıflarda aynı kalır (Spec Setleri seçiminizi ezmez): **Kuyruklu Yıldız** (varsayılan), **Süpernova Işıltı**, **Rün Çemberi**, **Savaş Nişangahı**, **Çift Hilal**, **Parlayan Hale**, **Minimal Halka**, **Buz Kristali**, **Anka Güneşi**, **Kozmik Girdap**, **Dalaran Mührü**, **Spektral Küre**, **Sadece Kuyruk (Halkasız)** veya isteğe bağlı **Otomatik (Sınıf)**.
- **Parıltı Çekirdeği + 12 Kuyruklu Yıldız İzi:** *(WoW motoru eklentilerin işletim sistemi eldiven imlecini tamamen silmesine izin vermez; Parıltı Çekirdeği + Kuyruklu Yıldız İzi doğrudan imlecin üzerine yumuşakça biner.)* Sıfır-GC parçacık havuzuyla 12 farklı iz: **Kuyruklu Yıldız**, **Sihirli Parıltı**, **Gökkuşağı Kuyruk**, **Anka Ateşi**, **Buz Kristali**, **Arcane Küreler**, **Şimşek Kıvılcımı**, **Kozmik Void İzi**, **Kutsal Işıltı**, **Zümrüt Yapraklar**, **Kızıl Kıvılcım** veya **Kapalı** + **4 kuyruk uzunluğu** (`Kısa`, `Orta`, `Uzun`, `Uzun Kuyruk`) ve tek tıkla hızlı ön ayarlar.
- **Akıllı Blizzard Uyumlu Görünürlük (`Sağ tık / sürükleme / haritada gizle` + `Savaş dışı kıs & sol`):** Sağ tıkla veya sol tıkla kamera çevirirken, eşya/büyü sürüklerken, alan büyüsü (AoE) hedeflerken veya Dünya Haritası / Edit Mode / Uçuş Haritası açıkken otomatik gizlenir ve dönüşte kuyruk zıplaması yapmaz. *Her Zaman Görünür* modunda savaş dışında %32 yumuşak saydamlığa iner ve fare sabit kalınca pürüzsüzce solar; savaşa girince, büyü cast edince veya proc gelince anında %100 parlar. Tüm panellerin üstünde ama Blizzard Tooltip’lerinin altında (`FULLSCREEN`) çalışır.
- **Dinamik Proc Parlaması & Net Piksel Boyutları:** Proc geldiğinde halka o büyünün rengine yumuşakça geçiş yapar (açılıp kapatılabilir); `36px`, `48px`, `62px`, `78px` boyutları, 9 renk paleti ve saydamlık kontrolü.

---

## Desteklenen Sınıflar ve Büyüler

Tüm dahili kurallar yalnızca gerçek **WoW Forever 1.60** ve **Classic Era 1.15** proc'ları ve aktif kritik/sinerji pencereleri için doğrulanmıştır (51 gerçek kural, boş genişleme paketi kalabalığı yok):

| Sınıf | Doğrulanmış WoW Forever / Classic Era Proc, Sinerji, Reaktif ve Execute Kuralları |
|---|---|
| **Mage (8)** | Hot Streak (`400625` + cast-süresi oranı), Fingers of Frost (`400670`/`400669`, 1/2 yük solma), Frost Nova / Frostbite Shatter (`122`/`12494`, Üst -> *Ice Lance*, *Cone of Cold*, *Deep Freeze*, *Frostfire Bolt*), Missile Barrage (`400589`/`400588`), Wake of Fire (`11078`), Presence of Mind (`12043`), Clearcasting (`12536`), Wit's End (`1300140`) |
| **Warrior (6)** | Overpower (5 sn dodge penceresi + Battle Stance uyarısı), Bloodthrill (`1289681`, Rend -> Overpower), Raging Blow (Enrage / Berserker Rage / Bloodrage), Execute (`<%20`), Revenge (5 sn block/dodge/parry penceresi + Defensive Stance uyarısı), Victory Rush (`402927`) |
| **Rogue (5)** | Riposte (5 sn parry penceresi), 5 Kombo Puanı (Bitirici), Ghostly Strike (`1329326`), Shank (`1329283`), Remorseless Attacks (`14143`) |
| **Warlock (3)** | Shadow Trance / Nightfall (`17941`), Decimation (`440873`), Drain Soul / Shadowburn (`<%25`, yalnızca Classic Era: WoW Forever hedefin canını gizliyor) |
| **Priest (4)** | Searing Light / Holy Purpose (`1284536`), Inner Focus (`14751`), Blackout hedef sersemletme (`15269`), Focused Casting / Martyrdom (`27828`/`14743`) |
| **Druid (4)** | Eclipse Starfire (`408255`), Clearcasting / Omen of Clarity (`16870`), Nature's Grace (`16886`), 5 Kombo Puanı Kedi (`22568`) |
| **Shaman (6)** | Maelstrom Weapon 5 yük (`408505`), Stormstrike hedef debuff (+%20 Doğa, `17364`), Flame Shock -> Lava Burst (isteğe bağlı), Elemental Mastery / Nature's Swiftness (`16166`/`16188`), Elemental Focus Clearcasting (`16246`), Eye of the Storm (`29063`) |
| **Paladin (7 + Seal)** | Hammer of Wrath (`<%20`), Infusion of Light (`437063`/`53672`), Unsealed Wrath 3 yük Echo (`1311703`/`1311701`/`1311704`/`1311705`), Vengeance (`20050`, 5 yüke kadar), Reckoning (`1326084`, 4 ek vuruşa kadar), Divine Favor (`20216`), Exorcism (Undead/Demon). *Açık Mühür* (işaretleyene kadar kapalı): üzerinizde hangi Seal varsa çerçevede onun simgesi ve kalan süresi |
| **Hunter (3)** | Counterattack (5 sn parry penceresi), Mongoose Bite (dodge / Expose Prey), Rapid Killing / Quick Shots (`415407`/`6150`) |
| **Genel / Büyüler (5+)** | Elune's Light (`460001`), Revelation Silah Büyüsü (`1248808`+), Insight Silah Büyüsü (`1299796`), Bloodlust / Heroism (`2825`/`32182`), Crusader ve Grand silah büyüleri (`20007`, `1231124`+), her silaha bir çerçeve + sınırsız tek tıkla Canlı Buff Yakalayıcı & özel kurallar |

---

## Kurulum

1. [Releases](https://github.com/aktalaybilisim/SpellForever/releases) sayfasından `SpellForever-<sürüm>.zip` dosyasını indirin.
2. İçindeki `SpellForever` klasörünü oyunun `Interface\AddOns\` dizinine çıkarın:
   - WoW Forever: `World of Warcraft\_forever_\Interface\AddOns\SpellForever`
   - Classic Era: `World of Warcraft\_classic_era_\Interface\AddOns\SpellForever`
3. Oyunu yeniden başlatın; ayarları `/sf` komutuyla ya da Minimap madalyonuna tıklayarak açın.
4. Görselleri ya da proc çubuğunu taşımak için oyunun Edit Mode'unu açın (`Esc > Edit Mode`) ve **Spell Forever** kutusunu sürükleyin.

---

## Komutlar ve Tuş Atamaları

| Komut | İşlev |
|---|---|
| `/sf` veya `/spellforever` | Ana ayar penceresini aç / kapat |
| `/sf test` | %100 sabit canlı önizlemeyi aç / kapat (üstte Sabit/Akış barı ile) |
| `/sf ss` | Tamamen temiz, barsız ekran görüntüsü modunu aç / kapat |
| `/sf scan` | Tüm üçüncü parti UI addon'ları ve makrolar için aksiyon barlarını yeniden tara |
| `/sf mouse` | Mouse HUD'u aç / kapat |
| `/sf minimap` | Minimap butonunu gizle / göster |
| `/sf on` / `/sf off` | Spell Forever'ı aç / kapat |
| `/sf lang tr` / `/sf lang en` | Arayüz dilini değiştir (Türkçe / İngilizce) |
| `/sf harf` | Özel fontlar için gerçek Türkçe harfleri (`ş ğ ı`) aç / kapat |
| `/sf reset` | Görselleri, çubuğu ve ayar penceresini ilk yerine ve boyutuna döndür |
| `/sf debug` | Canlı aura, `AuraEngine` ve Cooldown Manager tanı bilgisi yazdır |
| `/sf log` | Son hata/engelleme kayıtlarını göster |

**Tuş Atama (`Esc > Key Bindings > Spell Forever`):**
- Ayar penceresini aç / kapat
- Canlı önizlemeyi aç / kapat

---

## Savaş Güvenliği ve Sıfır-Taint Tasarım

- Kısıtlı `COMBAT_LOG_EVENT_UNFILTERED` olayını asla kaydetmez, Blizzard'ın `ActionButton_ShowOverlayGlow` fonksiyonunu çağırmaz ve güvenli aksiyon butonlarına ebeveyn (parent) bağlamaz ya da alan yazmaz.
- Aksiyon barı parlamaları `UIParent` altındaki güvenli olmayan çerçevelerde salt-okunur ekran koordinatlarıyla (`GetCenter` / `GetWidth` / `GetHeight`) konumlanır.
- WoW Forever 1.60'ta savaş içi gizli auralar için Blizzard'ın resmi `Blizzard_AuraContainer` motorunu kullanır; Blizzard Cooldown Manager ikonlarına dokunmaz; yalnız Spell Forever çubuğunu ya da ikonsuz görünümü seçerseniz onları `:Hide()` yerine güvenli `SetAlpha(0)` ile gizler.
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

[MIT Lisansı](LICENSE) ile lisanslanmıştır. Düzen Modu desteği [LibEditMode](https://github.com/p3lim-wow/LibEditMode) ile (kendi lisansı klasöründe).
