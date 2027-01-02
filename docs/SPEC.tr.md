# Pulse · spec v0.2

Durum: v1 maddeleri yazıldı, günlük kullanım denemesi bekleniyor (2026-12-31).
İşaretler: **[K]** kullanıcının kararı, **[Ö]** öneri (ayrıca onaylanmadı), **[D]** denemeyle kesinleşecek.

## 1. Amaç
kitty'nin görünüşü ile Konsole'un rahatlığını tek terminalde birleştirmek. Blood ile yazılır. [K]
Başarı ölçüsü: kullanıcı kopyala-yapıştır için Konsole'a, TUI için kitty'ye geçme ihtiyacı duymaz. [Ö]

Hedef ortam: Fedora, KDE, Wayland. [Ö]
İlk sürümlerde yok: Windows ve macOS, uzak WebSocket oturumu, eklenti sistemi, ajan yan paneli. [Ö]

## 2. Görünüş
- Arka plan `#000000`. Varsayılan ANSI renkleri kitty varsayılanlarıyla yan yana karşılaştırılıp ayarlanır. [K: siyah ve canlı renk; D: palet]
- Programların bastığı renkler değiştirilmez. Efektler çerçevede, imleçte ve geçişlerde olur; tek istisna kısa hata glitch'idir. [Ö]
- Pulse teması: siyah zemin, kan kırmızısı yalnız vurgularda. [K]
- Pencere başlığını masaüstü değil Pulse çizer (Wayland'da client-side). Taşıma, kenardan boyutlandırma, küçültme, büyütme ve kapatma da Pulse'ındır. [K]
- Başlık çubuğu ile üst çubuk aynı şeydir: siyah zemin, altında kan kırmızısı bir kalp atışı çizgisi. Çizgi çubuk inerken soldan sağa çizilir. [Ö] Çubuk açıkken nabız gerçekten atar: dakikada 50 atış (`heart_rate`, 0-120; 0 durgun çizgi), çubuk gizliyken hiçbir şey çizilmez. [K: animasyon; Ö: hız]
- `ui` paketi Linux'ta bunu desteklemediği için küçük yamalı bir [fork](https://github.com/dethrandir/blood/tree/pulse/client-side-frame) kullanılır. X11'de masaüstünün başlığı kalır. [D]
- Çubuk üst kenarın 14 puan yakınında iner. Fare aşağı inince 0,35 saniye, pencereden çıkınca 1,5 saniye bekler. Hızlı bir hareketle üstten taşmak da çubuğu çağırır. [K: kolay olması; Ö: sayılar]
- Üst çubuk gizlidir, fare üst kenara gidince üstte belirir. Belirirken terminal satırları kaymaz. [K; kaymama Ö]
- Kitty resim protokolü çalışır. [K]
- Simge, emoji ve prompt karakterleri boş kutu çıkmaz. Fork'umuz emojiyi cairo ile renkli çizer; fontta olmayan karakter için fontconfig'e hangi fontta olduğunu sorar. Arapça harfler çıkar ama henüz birleşmez. [D]

## 3. Geri bildirim dili
Her hareketin tek anlamı var; süs için kullanılmaz. [Ö]

| Olay | Aktif panelde | Başka sekme veya alanda |
|---|---|---|
| Uzun iş bitti | Kenar bir kez atar | Sekme iki kez atar, bakılana kadar kısık kırmızı kalır |
| Komut hata verdi | Kısa glitch [K] | Sekme kısaca titrer, bakılana kadar hata simgesi kalır |
| Girdi bekliyor | Bir şey olmaz | Sekme yavaşça nefes alır |
| Çalışıyor | Bir şey olmaz | Küçük sabit nokta |

- Başka sekmede biten işi uygulama içinde gösterme isteği [K]; biçimleri öneridir.
- "Uzun" eşiği 10 saniye, ayarlanabilir. [Ö]
- Durum yalnız renkle anlatılmaz; hata ve bekleme için ayrıca simge vardır. [Ö]

### Glitch kuralları [Ö]
- 300 ms sürer [K]. Yalnız biten komutun bloğunu ve panel kenarını etkiler; metin kaymaz, seçim bozulmaz, yazma beklemez.
- Kullanıcının kestiği (130) ve askıya aldığı (148) komutlarda çalışmaz.
- `grep` gibi "bulunamadı" için 1 döndüren komutlar ayarlanabilir istisna listesindedir.
- Elle art arda yazılan her hatada oynar, saniyede en çok üç kez. Ekran geneli parlayıp sönmez.
- `reduced_motion` açıksa titreme yerine bloğun soluna 1,2 saniye durağan kırmızı bir çizgi konur. Şiddet ayarı (kapalı, hafif, tam) ve sistemin "hareketi azalt" tercihini izlemek sonraya kaldı.
- Dayanak: `vt` paketi OSC 133 ile komut sonunu ve çıkış kodunu tutuyor. Efekt, asıl metnin arkasına kaydırılmış kırmızı ve camgöbeği kopyalar çizilerek `ui` ile yapılabiliyor; asıl metin yerinden oynamıyor (`src/feedback.blood`, `src/effect.blood`). zsh ve bash, kullanıcının kendi ayar dosyalarına dokunmadan bu işaretleri verecek şekilde başlatılır (`src/shell.blood`). [D]

## 4. Digest
- Bakılmayan olaylar tek listede toplanır: sekme, komut, süre, sonuç. [K: kanal; Ö: içerik]
- Pencerenin altında ince bir şeritte haber bandı gibi kayarak geçer. [K]
- Olay yokken şerit görünmez. Olay gelince paneller 22 puan kısalır, böylece şerit prompt'u örtmez. [Ö]
- Her panelin en fazla bir haberi olur, en yenisi. Haber sağdan kayarak girer ve soldaki yerinde durur. Sığmayan bant üç tur döner, sonra durur. Fare üstüne gelince bekler. [Ö]
- Habere tıklamak veya Alt+J (en eski haber) o panele götürür. Sağdaki çarpı hepsini siler. [Ö]
- Bakılan olay kendiliğinden düşer. [Ö]
- Sonra: pencereye dönünce kısa özet. [Ö]
- Pencere odakta değilken aynı haberler masaüstü bildirimi olarak gelir. [K] Panel başına bir bildirim olur. Soru, bakılana veya cevaplanana kadar kalır; Pulse'a dönünce hepsi kalkar. Tıklayınca pencere öne gelir ve ilgili panel açılır. `notify-send` kullanır, yoksa bildirim çıkmaz.
- Ayar dosyasından kapatılır (`notifications = false`). [K]

## 5. Klavye ve fare
### Akıllı tuşlar [K]
| Tuş | Davranış |
|---|---|
| Ctrl+C | Seçim varsa kopyalar ve seçimi kaldırır, yoksa programı keser |
| Ctrl+V | Metni yapıştırır; panoda yalnız resim varsa tuşu uygulamaya iletir |
| Ctrl+Z | Prompt'ta geri alır; program çalışırken askıya alır ve "Geri getir" düğmesi gösterir |

- Ctrl+Shift+C/V de çalışır. Tam ekran bir program fareyi kendisi yönetiyorsa Shift ile seçim yapılır. [Ö]
- Ctrl+Z ayrımı kabuk entegrasyonuna dayanır; entegrasyon yoksa tuş olduğu gibi iletilir. [Ö]
- Prompt'ta Ctrl+Z, kabuğa Ctrl+_ yollar. zsh'in vi modunda bu tuş boşsa Pulse geri almaya bağlar. [D]
- Alternatif ekrandaki ve kitty klavye protokolü kullanan programlar Ctrl+Z'yi kendisi alır. [D]
- "Geri getir" düğmesi yalnız Ctrl+Z'ye basıldıysa ve kabuk "durduruldu" (148) dediyse çıkar. Tıklama veya Ctrl+Shift+Z `fg` yazar. Tuş `bring_back` ayarıyla değişir. [Ö]
- Düğme yalnız boş prompt'a yazar. Satırda yazı varsa soluk görünür ve bir şey yapmaz. Başka bir komut çalışınca kaybolur. [D]
- Kabuğun cevap vermediği bir tuştan sonra, kabuk yeniden yazana kadar düğme soluk kalır. vi komut modunda ilk deneme yalnız yazma moduna dönebilir, ikincisi programı geri getirir. [D]
- powerlevel10k gibi temalar prompt'u yeniden yazar; Pulse yazmanın başladığı işareti satır düzenleyici açılırken geri koyar. [D]
- Askıya alınan program hata sayılmaz: glitch ve haber yoktur. [D]
- Kenardaki komut işareti askıya alınan komutta soluk gridir. `clear` ve Ctrl+L silinen satırların işaretlerini de siler. [D]
- Çok satırlı yapıştırmada, program bracketed paste desteklemiyorsa onay sorulur. [Ö]
- Onay kutusu satır sayısını ve ilk dört satırı gösterir. Enter veya "Yapıştır" gönderir, Esc veya "Vazgeç" bırakır. Cevap gelene kadar yazılanlar hiçbir yere gitmez. [D]
- Bracketed paste açıksa hiç sorulmaz. Sondaki satır sonu atılır. Yapıştırılan metindeki ESC boşluğa çevrilir, böylece bracketed paste'ten çıkamaz. [D]

### Sağ tık [K]
Kopyala, yapıştır, ara, bağlantıyı aç, son komutun çıktısını kopyala. Ayrıca paneli böl ve kapat. [son ikisi Ö]

- İlk beşi hazır, bölme ve kapatma panellerle birlikte gelir. Kullanılamayan madde soluk görünür. [D]
- Fareyi kendisi yöneten programda menü Shift + sağ tıkla açılır. Yön tuşları, Enter ve Esc de çalışır. [Ö]
- Menünün dili sistem dilini izler: Türkçe veya İngilizce. [Ö]

### Hyprland usulü düzen [K]
Yeni panel açılınca alan kendiliğinden bölünür, 1-9 çalışma alanları vardır, ana tuş Alt. Çalışma alanı ile sekme aynı şeydir: her alan üst çubukta bir sekmedir. [K]

Hiçbir şey yazılmamış ve program çalışmayan alan, ondan çıkılınca kendiliğinden kapanır. Birden çok sekme varken sekmedeki X alanı kapatır. [K] X etkin sekmede hep, diğerlerinde üzerine gelince görünür. Komut satırını bildirmeyen kabukta alan kendiliğinden kapanmaz. [Ö]
Aşağıdaki tuşlar öneridir ve hepsi değiştirilebilir: [Ö]

| Tuş | İş |
|---|---|
| Alt+Q | Yeni panel |
| Alt+Shift+Q | Paneli kapat |
| Alt+oklar | Panele geç |
| Alt+Shift+oklar | Paneli taşı |
| Alt+1-9 | Çalışma alanına geç |
| Alt+Shift+1-9 | Paneli o alana gönder |
| Alt+Z | Paneli büyüt veya geri al |
| Alt+J | En eski habere git |
| Alt+sol/sağ sürükle | Paneli taşı / boyutlandır |

Şu an böyle çalışır: [Ö]

- Yeni panel, seçili panelin uzun kenarını ikiye böler ve onunla aynı klasörde açılır.
- Seçili panelin çevresinde ince kırmızı bir çizgi vardır. Tek panelde çizgi çizilmez. Pencere odakta değilken bu çizgi soluklaşır.
- Pencerenin ve açılır uçbirimin ince bir çerçevesi vardır, `border` ile kapanır. [K] Odaktayken kırmızı, değilken gridir; ekranı kaplayan pencerede çizilmez. Birden çok panel varken daha koyudur, odaktaki panel öne çıkar. [Ö]
- Panel tıklayınca seçilir. Tekerlek, seçili olmasa da farenin altındaki paneli kaydırır.
- Paneller arasındaki boşluk sürüklenince boyut değişir. Alt+sol sürükleme iki panelin yerini değiştirir.
- Tek panel varken Alt+oklar ve Alt+Z kabuğa gider.
- Alt+rakam üst çubuğu 0,9 saniye gösterir. Boş bir alana geçince orada bir kabuk açılır.
- Bir alanın son paneli kapanınca en yakın dolu alana geçilir. Son panel kapanınca pencere de kapanır.
- Kapatılan kabuk arka planda biter, diğer paneller beklemez. [D]
- Ctrl+Q pencereyi kapatmaz, programa gider. [D]

Başka sekmeden haber gelince: [Ö]

- Üst çubuk 1,8 saniye iner ve sekme tablodaki hareketi yapar. Aynı sekmeden aynı türde yeni haber çubuğu tekrar indirmez.
- Çubuk gizlenince sekmenin yerinde, üst kenarda kısa ve hareketsiz bir kırmızı çizgi kalır.
- Panel ekrana gelince haber silinir. Büyütülmüş panelin arkasında kalanlar da haber verir.
- Bir alanda birkaç haber varsa en ağırı görünür: hata, sonra bekleme, sonra biten iş.
- Bekleme şimdilik programın zil sesinden veya bildiriminden (OSC 9, 777, 99) anlaşılır.

Çakışmalar: Alt+B, Alt+F, Alt+C ve Alt+Enter kabuk, fzf ve TUI'lerde kullanıldığı için alınmaz. Alt+oklar ve Alt+rakam da bazı programlarda kullanılır; denenip kesinleşecek. [D]

### Açılır uçbirim (drop-down)
Çalışıyor (2027-01-02). Yakuake ve Quake konsolu gibi ekranın üstünden inen uçbirim.

- Ayrı bir süreç ve pencere; normal Pulse pencereleri değişmez. Oturum başına bir tanedir, aynı anda gelen `toggle` çağrıları da ikincisini açmaz. [K]
- `pulse toggle` gösterir ya da gizler, çalışmıyorsa başlatıp gösterir. `pulse --drop-down --hidden` gizli başlatır (oturum açılışı). [K; adlar Ö]
- Etkin ekranın üstünde, varsayılan olarak ekranın %90'ı genişlikte, ortada ve yarım yükseklikte açılır. Her gösterimde o ekranın boyutu alınır, uçbirimler yeniden boyutlanır. [K]
- Gösterilince klavye ona geçer; gizlenince önceki uygulamaya döner. Animasyon yazmayı bekletmez. [K]
- Odak başka pencereye geçince gizlenir; başlık çubuğundaki iğne ya da Ctrl+Shift+P ile sabitlenirse kalır. Varsayılan sabit değildir, süreç yaşadıkça hatırlanır. [K]
- Gizliyken çalışma alanları, paneller ve programlar yaşar, çıktı okunur, hiçbir şey çizilmez. [K]
- Animasyon: uçbirim üst kenardan düz kayarak iner ve aynı yoldan çıkar. Açılış 260 ms, kapanış 180 ms. Yarıda gelen `toggle` yumuşakça geri döndürür. `reduced_motion` açıkken animasyon yoktur. [K: düz kayma, yanlarda pay; süreler Ö] Kalp atışlı açılış denendi, kullanıcı beğenmedi (2027-01-02).
- Boyutlandırma kenarı, taşıma, büyütme ve küçültme yoktur. Çarpı çıkmaz, gizler. Son panel kapanınca gizlenir, sonraki gösterimde yeni kabuk başlar; süreç kalır. [K]
- `[drop_down]`: `enabled` (varsayılan açık), `width` (30-100), `height` (20-100), yüzde olarak. `enabled = false` ise oturum açılışında başlamaz, `pulse toggle` kapalı olduğunu söyler. Çalışan süreç oturum kapanana dek yanıt verir. [K: ayarla açılıp kapanır; sınırlar Ö]
- Wayland ve layer-shell gerekir; yoksa (X11, GNOME) ileti yazıp hata koduyla çıkar, pencere açmaz. [K]
- `install.sh`, KDE'de F12'yi isteyen gizli bir masaüstü girdisi ve gizli başlatan bir XDG autostart girdisi kurar (`--no-autostart` bunu atlar). F12 başka bir uygulamadaysa alınmaz, nasıl değiştirileceği yazılır. [K]

## 6. Bildirim API'si
Çalışıyor (2026-12-31).

- **Komutlar:** `pulse notify METİN`, `pulse status DURUM [METİN]`, `pulse watch`. Durumlar: `working`, `waiting`, `done`, `failed`, `clear`; Türkçeleri de geçer: `çalışıyor`, `bekliyor`, `bitti`, `hata`, `temizle`.
- **Bulunması:** Pulse kendi panellerinde `pulse` komutunu PATH'in sonuna ekler. Kurulu bir `pulse` varsa o kullanılır.
- **Adres:** panelin içinde `PULSE_SOCKET` ve `PULSE_PANE` çağıranı kendi paneline bağlar. Dışarıdan gelen `notify` bütün pencerelere gider.
- **Soket:** her pencerenin `$XDG_RUNTIME_DIR/pulse-terminal/<pid>.sock` dosyası vardır, izni 0600'dır, pencere kapanınca silinir. Çöken pencereden kalan dosyayı sıradaki pencere temizler.
- **Biçim:** satır başına bir JSON. Giren: `{"call":"notify|status|watch","pane":1,"state":"waiting","text":"…"}`. Çıkan: `{"event":"…","window":pid,"pane":1,"workspace":2,"text":"…","ms":0}`.
- **Olaylar:** `working`, `waiting`, `done`, `failed`, `clear`, `message`, `seen`. Biten normal komutlar da `done` veya `failed` olarak çıkar. `seen`, haberi olan panele bakıldığını söyler.
- **SSH üstünden:** OSC 7501 aynı işi görür (`state=working|blocked|done|error|idle|clear`, `msg` ve `title` base64). OSC 9, 777 ve 99 bildirimleri de haber sayılır.
- **Ajanlar:** Codex CLI, Claude Code, OpenCode ve Antigravity CLI ayar istemez, OSC 7501'i kendileri gönderir. Mesaj yerine `kind` gelirse (`permission`, `question`, `auth`) Pulse bunu yazıya çevirir.
- **Digest'e yalnız önemli anlar düşer:** iş bitti, hata oldu, onay, cevap veya giriş bekleniyor. Tek tek araç çağrıları haber olmaz. [K]
- Durumunu kendisi bildiren programın zili ve bildirimleri ayrıca sayılmaz, aynı haber tekrarlanmaz. "Bitti" demeyen program, adını verdiği bir işten boşa geçince bitirmiş sayılır (OpenCode böyle bildirir).
- **Sınırlar:** API yalnız olay bildirir; komut çalıştıramaz, panele yazı yazamaz, ekran okuyamaz. Satır en çok 4096 bayt, aynı anda en çok 32 bağlantı, sessiz bağlantı 2 saniyede kapanır. Kontrol karakterleri bantta gösterilmez.
- Olay akışı ileride Hyprland üstünde bir pencere yöneticisi katmanına da kaynak olabilir. T3 ve ajan yan paneli bunun üstüne kurulur. [Ö]

## 7. Ayarlar
Çalışıyor (2026-12-31).

- **Dosya:** `~/.config/pulse-terminal/pulse.toml` (`XDG_CONFIG_HOME` varsa orada). `pulse` klasörü PulseAudio'nun olduğu için kullanılmaz. Dosya yoksa her şey varsayılandır.
- **Açmak:** sağ tık, Ayarlar ya da Ctrl+, (`settings`). Pencerenin içinde, uçbirimin üstünde bir ayar paneli açılır; açılır uçbirimde de aynıdır.
- **Panel:** bütün ayarlar dört bölümdedir: Genel, Efektler, Tuşlar, Açılır uçbirim. Fareyle ya da Tab, oklar, Enter ve boşlukla kullanılır; Esc veya Ctrl+, kapatır. Açıkken yazılan hiçbir şey programa gitmez, programlar arkada çalışmayı sürdürür. Odak gidince kapanmaz. Açılır uçbirim gizlenip dönünce panel yerindedir.
- **Tek kaynak dosyadır:** paneldeki her değişiklik `pulse.toml`'da yalnız o satırı değiştirir ve hemen uygulanır; yorumlar, sıra, boşluklar ve tanınmayan anahtarlar aynen kalır. Yazmadan hemen önce dosya yeniden okunur. Varsayılana dönen ayarın satırı yoruma çevrilir (`#border = true`). Güvenle değiştirilemiyorsa (ör. TOML bozuksa) hiçbir şey yazılmaz, panel nedenini söyler.
- **Metin dosyası:** paneldeki "Metin dosyasını aç" düğmesi eskisi gibidir: dosya yoksa açıklamalı bir örnek yazılır ve varsayılan düzenleyicide açılır.
- **Ayarlar:** `notifications`, `reduced_motion`, `font`, `font_size` (6-72), `max_fps` (0 ya da 10-1000), `heart_rate` (0-120). [K: bildirim, hareket, boyut, tuşlar; Ö: font]
- **`[keys]`:** `new_pane`, `close_pane`, `zoom`, `latest_news`, `bring_back`, `pin`, `settings`; oklarla `focus` ve `move`; 1-9 ile `workspace` ve `send`. `""` tuşu kapatır. `settings` için Ctrl+, seçildi: klasik uçbirimde kendine ait bir kodu yoktur, kabuklar ona iş vermez. Ctrl, Alt veya Super içermeyen tuş kabul edilmez (F1-F12 hariç), yoksa o harf yazılamaz.
- **Uygulanması:** Pulse dosyaya yarım saniyede bir bakar ve art arda iki bakışta aynı olan yeni içeriği uygular. Böylece yarım kaydedilmiş dosya okunmaz. Açık paneller kapanmaz.
- **Hata:** satır numarasıyla bantta yazar, Pulse arkadaysa bildirim de gelir. Yanlış ayar eski değerinde kalır, diğerleri uygulanır. TOML bozuksa hiçbir şey değişmez. Dosya düzelince mesaj kalkar.
- **Az hareket:** kayma, titreme, nabız, nefes alma ve menünün açılışı yoktur. Banda sığmayan haberler 5 saniyede bir sırayla gösterilir.

### Efektler
Çalışıyor. Kaybolan şeyin kopyası 0,3-0,4 saniye oynar. [K]

- Gerçek ekran hemen değişir. Yazılan ve basılan hiç beklemez.
- Efekt bitince hiçbir şey çizilmez, boşta işlemci 0'dır.
- `[effects]`: `clear`, `close_pane`, `close_window`. Her biri bir efekt adı ya da `"none"`.
- Hazır efektler: `drip`, `wipe`, `ash`, `tv`, `flatline`.
- Seçim yapılana kadar varsayılan: `drip`, `tv`, `flatline`. [Ö]
- `clear` yalnız kabukta temizleyince oynar: `clear` / `reset` komutu ya da istemde Ctrl+L. Kendini yeniden çizen programlar (vim, less, Claude Code) tetiklemez. `c=clear` gibi takma adlar tanınmaz. [D]
- Ctrl+L basılı tutulursa ilk efekt sürer.
- `exit` de aynı efektleri oynatır. Çalışma alanı son paneliyle kapanırsa sıradaki alan karanlıktan belirir; bir tuşa basınca hemen görünür. [K: exit; Ö: belirme]
- `close_window` en fazla 0,4 saniyedir. Kabuk hemen kapanır. Çizim takılsa da süreç kapanır. Süreç öldürülürse efekt yoktur.
- `reduced_motion` açıkken hiçbiri oynamaz.
- Kendi efektin: `~/.config/pulse-terminal/effects/<ad>.toml`, hazır efektlerle aynı model. Kod çalıştırmaz. Örnek: [effects/bleed.toml](effects/bleed.toml).
  - Kaydedince uygulanır. Aralık dışı sayı sınıra çekilir. Süre en fazla 1 saniye (pencere kapatmada 0,4), dosya en fazla 4 KB.
  - Hata satır numarasıyla bantta yazar, efekt eski halinde kalır. Hazır efekt adı her zaman hazır efekttir.
- `[effects.commands]`: komut **başarıyla** bitince oynayan efekt, örneğin `"git push" = "launch"`. Başlangıçta kural yoktur. [K]
  - Kalıp komutun kelimelerine baştan uyar. `*` kelime içinde her şeye uyar; tek başına bir kelimedir.
  - Birden fazla kalıp uyarsa kelimesi çok olan, sonra harfi çok olan kazanır. `"none"` istisna yazmaya yarar.
  - `launch` ve `burn` komut bloğunun kopyasını oynatır. Gerçek yazı kalır. Hatalı komutta glitch sürer.

## 8. Animasyon, hız ve bellek
- Animasyon tuş girişini ve çıktıyı bekletmez. Ekranda değişen bir şey yokken kare çizilmez. [K]
- Efektler, glitch, kalp atışı, haber şeridi, kaydırma ve yoğun çıktı, pencerenin bulunduğu ekranın tazeleme hızında çizilir; pencere başka ekrana taşınınca hız da değişir. `max_fps` (0: ekranı izle) bunu düşürür; yazılan ve tıklanan bu sınırı beklemez. Efektler her hızda aynı süre sürer, yalnız daha akıcı olur. [K]
- Hedef sayılar aynı makinede kitty, foot, Konsole ve bterm ölçülerek konur. [K: ölçme] Sonuçlar: [bench/README.md](../bench/README.md).
- Tuş gecikmesi ölçüldü: ortanca 1,9 ms (kitty 4,3, foot 2,0). İlk çıktı 222 ms'de görünür (kitty 184, foot 36); kabuk 33 ms'de çalışır.
- Çok çıktı gelirken Pulse okumayı sürdürür ve ekranı tazeleme başına bir kez çizer. 20 MB `cat` 130-160 ms sürer (kitty 160-180, foot 145-165).
- Boşta uyanmaz: ayar ve efekt dosyaları inotify ile izlenir, imleç zamanlayıcısı yalnız yanıp sönen imleç istenince çalışır.
- Kabuk, pencerenin boyutu ve yazı tipi belli olur olmaz başlar. GPU bu sırada ayrı bir iş parçacığında hazırlanır ve kabuğun sorularına ilk kareden önce yanıt verilir. İlk yazıya kalan süre Vulkan sürücüsünün hazırlanmasıdır. [K]
- Yalnız bileşikleştiricinin GPU'sunun Vulkan sürücüsü açılır; açılamazsa aynı açılışta bütün sürücüler denenir. Kullanıcı sürücü ya da aygıt seçtiyse dokunulmaz. Pulse'un koyduğu değişken kabuğa geçmez. [K]
- Önerilen çıta: açılış ve tuş gecikmesinde kitty'den kötü olmamak. [Ö]
- "Nefes alma" gibi sürekli animasyonlar düşük kare hızında çalışır ve pencere görünmüyorken durur. [Ö]

## 9. Teknik yol
- Panel daralınca veya genişleyince zsh istemi bozulmaz. Pulse istemi siler, zsh yeniden çizer. Bash isteminde bu yapılmaz. [K]
- Resimler kitty grafik protokolüyle çizilir. Resim metinle kayar, panelinin kenarında kesilir, `clear` ile silinir. [K]
- Program resmi doğrudan gönderebilir ya da dosya, geçici dosya veya paylaşımlı bellek adı verebilir. Yalnız normal dosyalar okunur. `/proc`, `/sys` ve `/dev` okunmaz. Geçici dosya yalnız adında `tty-graphics-protocol` geçiyorsa silinir. Paylaşımlı bellek okununca silinir. Bunu `ssh` ile bağlanılan uzak bir program da isteyebilir: dosya ekranda görünür, içeriği programa geri gitmez. kitty de böyledir. [K: protokol]
- `pty`, `vt` ve `ui.terminal` paketleri kullanılır. Pulse, `ui.terminal` üstünde kendi ince uygulamasıdır, bterm çatalı değildir. [K]
- Blood sürümü sabitlenir (şu an 0.0.28), yükseltme ayrı iş olarak yapılır. [Ö]
- Pulse oturana kadar kitty ve Konsole kurulu kalır. [Ö]

### Kurulum
- `./install.sh` derler ve yalnız geçerli kullanıcıya kurar; root istemez. `./install.sh --uninstall` kaldırır, ayarlar kalır.
- Program `~/.local/bin/pulse` olur. Menü girdisi ve simge `$XDG_DATA_HOME` (yoksa `~/.local/share`) altına gider.
- Pencerenin uygulama kimliği `pulse`'tır; KDE pencereyi bu girdiyle eşler.
- Açılır uçbirim için ayrıca `pulse-toggle.desktop` (F12) ve `$XDG_CONFIG_HOME/autostart/pulse-drop-down.desktop` kurulur.
- Yeni dosya yanına yazılıp adı değiştirilir; açık Pulse bozulmaz.
- Betiğin kurmadığı bir `pulse` dosyasının üstüne yazılmaz.

## 10. Aşamalar [Ö]
1. **Ölçüm ve deneme:** dört terminali ölç, boş kutu sorununun sebebini bul, glitch efektini tek başına dene.
2. **Günlük kullanılabilir çekirdek:** siyah tema, akıllı tuşlar, sağ tık, gizli çubuk, resim. Bir gün Konsole yerine kullanılır.
3. **Hyprland düzeni:** otomatik bölme, çalışma alanları, klavye ve fare.
4. **Pulse ruhu:** kalp atışı, glitch, sekme geri bildirimi, digest.
5. **API:** `pulse` komutu ve soket. Sonra ajan paneli değerlendirilir.

## 11. Açık sorular
- Alt tuşları günlük kullanılan TUI'lerle çakışıyor mu?
- Hata olunca bütün pencere de glitch'lensin mi? Şimdilik yalnız metin, sonra denenir. [K]
