# Çizle — Tasarım Belgesi

*Tarih: 2026-12-01 · Durum: Onay bekliyor*

> "Çizle" adı geçici bir öneridir (çiz + Wordle). Değiştirilebilir.

## 1. Amaç ve neden

Bir sosyal destek grubu, yüksek işlevli otizmi olan 14 yaşında bir gençle düzenli olarak oyun oynuyor. Gencin en sevdiği iki oyun Gartic.io ve Wordle. Gözlemlenenler:

- Kendi çizimiyle kelime buldurmaktan çok hoşlanıyor.
- Grubun çizimle anlattığı kelimeleri tahmin ederek "beyin jimnastiği" yapmayı seviyor.
- Wordle'ın harf-renk geri bildirimiyle kelime tahmin etme düzeneğini çok beğeniyor.

Amaç, iki oyunun sevilen yanlarını birleştiren **ayrı bir oyun** yapmak. Oyunu yalnızca grup oynayacak. Genç, grupla birlikte ama onlara karşı oynayıp puan toplayacak.

**Başarı ölçütü:** Grup, farklı cihazlardan (bilgisayar, tablet, telefon) 120 puanlık bir oyunu baştan sona takılmadan, ekranlar arasında kopukluk olmadan oynar. Oyun bitince genç "bir daha" demek ister.

## 2. Hedefler, kapsam dışı olanlar, istenmeyenler

**Hedefler**
- Çizerek anlatma ile Wordle tarzı harf geri bildirimini birleştiren, sıra tabanlı ve çok oyunculu bir oyun.
- Profesyonel düzeyde eşzamanlılık: Çizim anlık akar. Oyun durumu tek bir kaynaktan, yani sunucudan yönetilir. Bağlantı koparsa kaldığın yerden devam edilir.
- Pratikte tükenmeyen kelime hazinesi: geniş bir doğrulama sözlüğü, büyük bir çizim havuzu ve grubun kendi eklediği kelimeler.
- Hosting Supabase'de, kaynak kod GitHub'da (herkese açık depo), arayüz GitHub Pages'te.

**Kapsam dışı (ilk sürüm)**
- Yabancılarla eşleşme, herkese açık oda listesi.
- Kalıcı "tüm zamanlar" sıralaması (raunt sonu sıralaması var).
- Serbest yazılı sohbet (bkz. §11, açık soru).
- Kova ile boyama, şekil araçları.
- Türkçe dışında arayüz dili.

**İstenmeyenler (çalışsa bile başarısızlık sayılacak durumlar)**
- Gizli kelimenin tarayıcı geliştirici araçlarından görülebilmesi.
- İki oyuncunun ekranında farklı puan, farklı tur ya da farklı kalan süre görünmesi.
- Yanıp sönen, ürkütücü, ani sesli ya da sert "kaybettin" geri bildirimleri. Oyuncu bir gençtir ve duyusal hassasiyeti olabilir.
- Oyuna girmek için hesap, e-posta ya da kişisel veri istenmesi.
- Grup üyelerinin oyunu kurmak için teknik bir şey yapmak zorunda kalması.

## 3. Oyun kuralları

### 3.1 Oda
- Biri oda açar ve 5 karakterlik bir **oda kodu** alır, örneğin `KRT4Z`. Kodda karıştırılabilecek karakterler (0/O, 1/I/İ) kullanılmaz.
- Diğerleri kodu girer, takma ad ve renk seçip katılır. Hesap ya da şifre yoktur.
- Odalar **kalıcıdır**: Grup her hafta aynı kodu kullanabilir ve eklediği özel kelimeler odada kalır. 60 gün hiç kullanılmayan oda silinir. *(Kurucunun kararı.)*
- Bir odada en az 2, en fazla 8 oyuncu olur.
- Odayı açan kişi **oda sahibi** olur: ayarları değiştirir ve oyunu başlatır.
  - Oda sahibinin bağlantısı lobide 2 dakikadan uzun süre koparsa rol, bağlı oyuncular arasında en eski katılana geçer.
  - Eski sahip geri döndüğünde rol kendiliğinden geri gelmez. Mevcut sahip rolü istediği oyuncuya devredebilir.
  - Oyun sırasında oda sahipliği geçişi yapılmaz, çünkü oyunun akışı sunucuda yürür.
- **Oyuncu kimliği ve 8 kişi sınırı** *(kurucunun kararı)*:
  - Sınıra yalnızca **etkin** oyuncular sayılır: bağlı olanlar ve oyun sürerken son 2 dakikada bağlantısı kopanlar.
  - Bağlı olma durumu, istemcinin 5 saniyede bir gönderdiği sunucu sinyaliyle (heartbeat) belirlenir. Veritabanı Presence bilgisini göremediği için bu gerekli. 5 saniye seçildi, çünkü çizenin 15 saniyelik kopma kuralının en az 3 kaçırılmış sinyale dayanması gerekiyor.
  - Odaya katılan kişi, o odada şu an bağlı olmayan bir oyuncunun takma adını girerse "Bu sen misin?" sorusu gelir. Onaylarsa o oyuncunun kaydını devralır. Böylece telefondan tablete geçen kişi kimliğini kaybetmez. Grup güvenilir olduğu için ek doğrulama yok.
  - Oda sahibi bağlı olmayan oyuncuları listeden çıkarabilir. 30 gün görünmeyen oyuncu kayıtları kendiliğinden silinir.
- Oda ayarları:
  - Tur süresi: 60 / **90** / 120 sn.
  - Hedef puan: varsayılan **120**.
  - Kelime kategorileri: varsayılan **Genel**, yani tüm kategoriler işaretli ve karışık. Oda sahibi istediği kategorilerin işaretini kaldırabilir. Bundan başka mod yok.

### 3.2 Bir tur
Oyunun bütünü (hedef puana kadar) **raunt**, tek bir çizim sırası **tur** olarak adlandırılır.

1. **Seçim (15 sn):** Sıradaki çizene havuzdan 3 kelime sunulur: biri kolay, biri orta, biri zor. Çizen birini seçer. Süre dolarsa kolay olan kendiliğinden seçilir. O odada son 500 turda kullanılmış kelimeler bir daha sunulmaz.
2. **Çizim ve tahmin (tur süresi):**
   - Herkes kelimenin kaç harfli olduğunu görür: `_ _ _ _ _`.
   - Çizen çizer, diğerleri canlı izler.
   - Her tahmin edenin **6 hakkı** vardır. Tahmin, kelimeyle aynı uzunlukta olmalı ve geçerli bir kelime olmalıdır (§4.3). Geçersiz bir tahmin hak harcatmaz, yalnızca uyarı gösterilir.
   - Her tahmin Wordle renkleriyle döner: 🟩 doğru yerde, 🟨 kelimede var ama yeri yanlış, ⬜ kelimede yok. Tekrarlanan harfler Wordle'daki gibi doğru sayılır (iki geçişli algoritma).
   - **Görünürlük (karar A):** Her oyuncu kendi tahminlerinin harflerini görür. Diğer oyuncuların yalnızca renk desenini görür (🟩🟨⬜, harfler gizli).
   - Ekran klavyesindeki tuşlar, o oyuncunun kendi tahminlerine göre renklenir.
   - **İpucu:** Sürenin %50'sinde rastgele bir harf herkese açılır. 6–7 harfli kelimelerde sürenin %75'inde ikinci bir harf daha açılır.
   - Çizen kişi tahmin yapamaz.
3. **Erken bitiş:** Tahmin edenlerin hepsi kelimeyi bulur ya da haklarını bitirirse tur hemen biter.
4. **Gösterim (6 sn):** Kelime herkese gösterilir. Kim kaçıncı denemede buldu ve kim kaç puan aldı listelenir.
5. Sıra, oturma sırasına göre bir sonraki **bağlı** oyuncuya geçer. Bağlantısı olmayanlar atlanır.

### 3.3 Puanlama
- **Tahmin eden:** 1. denemede 10, 2.'de 8, 3.'te 6, 4.'te 5, 5.'te 4, 6.'da 3 puan alır.
- **Hız bonusu:** Kelimeyi sürenin ilk üçte birinde bulan +2, ikinci üçte birinde bulan +1 puan alır.
- **Çizen:** Kelimeyi bulan her oyuncu için +2 puan alır, bir turda en fazla 10. Kimse bulamazsa çizen 0 alır.
- **Raunt sonu:** Bir tur bittiğinde biri hedef puana (120) ulaşmış ya da geçmişse raunt biter ve **sıralama tablosu** açılır. Eşit puandakiler aynı sırayı paylaşır. Tablodan "Tekrar oyna" seçilebilir: puanlar sıfırlanır, oyuncular ve oda aynı kalır.
- Tahmini süre: 4 oyuncuyla bir raunt yaklaşık 18 tur sürer, bu da 30–35 dakika eder.

*(Puan tablosu kurucunun kararıdır. Sayılar, oyun test edildikten sonra kolayca ayarlanabilecek tek bir yapılandırma dosyasında tutulur.)*

### 3.4 Kopma ve yeniden bağlanma
- Kopan oyuncu aynı cihazdan geri döndüğünde (anonim oturum tarayıcıda saklanır) otomatik olarak aynı oyuncu kimliğiyle odaya girer. Puanı ve o turdaki tahminleri korunur.
- Çizenin bağlantısı 15 saniyeden uzun süre koparsa tur erken biter ve sıra bir sonraki oyuncuya geçer. O tur kelimeyi bulmuş olanlar **puanlarını korur**: Ekranda görülmüş bir puan asla geri alınmaz. Bu kural çizen için de geçerlidir: Kopmadan önce kazandığı puanlar kalır, koptuktan sonra yeni puan almaz. Puanlar, kelime bulunduğu anda yazılır.
- Odaya sonradan katılan ya da yeniden bağlanan oyuncu, o anki çizimi tam olarak görür (§5.4).

## 4. Kelimeler

### 4.1 Türkçe harf işleme
- Bütün kelimeler **Türkçe büyük harfle** saklanır ve karşılaştırılır (`tr-TR`): i→İ, ı→I.
- Alfabe 29 harftir (Q, W, X yok). Şapkalı harfler düzleştirilir: â→A, î→İ, û→U. Boşluk ve noktalama kabul edilmez.
- Aynı normalleştirme kuralı hem istemcide hem veritabanında **aynı şekilde** uygulanır. Bu kural için ortak test vakaları yazılır.
- Ekran klavyesi Türkçe Q düzenindedir ve Ç, Ğ, İ, Ö, Ş, Ü tuşlarını içerir. Fiziksel klavye de çalışır.

### 4.2 Üç kaynak
1. **Doğrulama sözlüğü:** On binlerce Türkçe kelime içerir ve tahminin "gerçek kelime" olup olmadığını kontrol etmeye yarar. Yalnızca sözlük maddeleri (kökler ve sözlükte ayrı madde olarak geçen türemiş kelimeler) kabul edilir, çekimli halleri (KEDİM, EVLER) kabul edilmez. *(Kurucunun kararı: Türkçe Wordle uyarlamalarında da yaygın kural budur.)* Liste, açık lisanslı bir kaynaktan alınmalı ve herkese açık depoda paylaşılabilmelidir. Kaynak seçimi geliştiriciye bırakılmıştır; lisans README'de belirtilir.
2. **Çizim havuzu:** Somut, çizilebilir, 4–7 harfli, çocuğa uygun isimlerden oluşur. Hedef en az 1.500 kelimedir. Her kelimenin kategorisi (hayvan, yiyecek, eşya, meslek, doğa, ulaşım, spor, mekân…) ve zorluk derecesi (kolay / orta / zor) vardır. Havuzdaki her kelime doğrulama sözlüğünde de bulunmalıdır.
3. **Odanın özel kelimeleri (karar: gizli liste + izleyici):**
   - Odadaki herkes kelime ekleyebilir. Eklenen kelime 4–7 harfli olmalı ve yalnızca Türkçe harf içermelidir.
   - Sözlükte olması gerekmez, çünkü grubun kendi şakaları ya da isimler de eklenebilmeli. Eklenen kelime o odada hem çizim havuzuna katılır hem de geçerli tahmin sayılır.
   - **Liste gizlidir:** Herkes yalnızca kendi eklediği kelimeleri ve odadaki toplam özel kelime sayısını görür.
   - Bir kişi yalnızca kendi eklediği kelimeleri silebilir. Oda sahibi de dahil olmak üzere kimse başkasının listesini göremez.
   - Özel kelimeler, çizene sunulan 3 seçeneğin arasına karışık gelir. Bir turda en fazla 1 özel kelime sunulur.
   - **İzleyici kuralı:** Seçilen kelime, o tur tahmin edenlerden birinin eklediği bir kelimeyse, o kişiye "Bu kelime senin! Bu tur izliyorsun." mesajı gösterilir. Tahmin yapamaz. Kelimeyi bulan her oyuncu için +1 puan alır.
   - Ekleyeni çizen kişinin kendisiyse sorun yoktur, kelimeyi zaten çizen bilir.
   - Erken bitiş kuralında izleyici, tahmin edenlerden sayılmaz.

### 4.3 Geçerli tahmin
Bir tahminin geçerli sayılması için doğru uzunlukta olması ve şu kaynaklardan birinde bulunması gerekir: doğrulama sözlüğü, çizim havuzu ya da odanın özel kelimeleri.

## 5. Teknik mimari (seçilen yol: 2 — Supabase yönetir)

### 5.1 Genel yapı
```
 Tarayıcı (GitHub Pages, statik)            Supabase
 ┌────────────────────────┐     RPC        ┌─────────────────────────────┐
 │ arayüz + çizim tuvali  │ ─────────────▶ │ Postgres: tablolar + RLS     │
 │                        │                │ SECURITY DEFINER fonksiyonlar│
 │                        │ ◀── yayın ──── │ (kurallar, puan, süre)       │
 │                        │                │ tetikleyici → realtime.send  │
 │                        │ ◀─ Realtime ─▶ │ Realtime: Broadcast+Presence │
 └────────────────────────┘  (çizgiler)    │ pg_cron: süre güvenlik ağı   │
                                           └─────────────────────────────┘
```
- **Kuralların tek kaynağı veritabanıdır.** İstemci hiçbir zaman puan, süre ya da sonuç belirlemez, yalnızca istekte bulunur.
- Bütün yazma işlemleri `SECURITY DEFINER` RPC fonksiyonlarıyla yapılır. Tablolara doğrudan yazma izni yoktur. Okuma izni RLS ile oda üyeleriyle sınırlıdır.
- **Kimlik:** Supabase anonim girişi kullanılır (`signInAnonymously`). Oturum tarayıcıda kalır ve yeniden bağlanmayı sağlar.

### 5.2 Veri modeli (özet)
| Tablo | İçerik | Okuma |
|---|---|---|
| `rooms` | kod, sahip, durum (lobby/playing/finished), ayarlar, `version`, son etkinlik | oda üyeleri |
| `players` | oda, auth kullanıcısı, takma ad, renk, puan, oturma sırası, katılma zamanı | oda üyeleri |
| `turns` | oda, tur no, çizen, kelime uzunluğu, aşama (choosing/drawing/reveal), başlangıç ve bitiş zamanları, açılan ipucu harfleri | oda üyeleri |
| `turn_secrets` | tur, gizli kelime, 3 seçenek, ipucu pozisyonları | **kimse** (yalnızca fonksiyonlar) |
| `guesses` | tur, oyuncu, deneme no, tahmin metni, desen, zaman | yalnızca kendi satırları |
| `guess_patterns` (görünüm) | oyuncu, deneme no, desen (**metin yok**) | oda üyeleri |
| `dictionary` | kelime, uzunluk | kimse (fonksiyonlarla kontrol edilir) |
| `word_pool` | kelime, kategori, zorluk | kimse |
| `room_words` | oda, kelime, ekleyen | yalnızca ekleyen (toplam sayı bir fonksiyonla alınır) |
| `room_used_words` | oda, kelime, zaman | kimse |

### 5.3 Fonksiyonlar (RPC)
`create_room`, `join_room`, `leave_room`, `heartbeat`, `update_settings`, `transfer_owner`, `kick_player`, `start_game`, `choose_word`, `submit_guess`, `tick`, `get_room_state`, `add_room_word`, `remove_room_word`, `play_again`, `server_now`.

- **Bütün okumalar da fonksiyonlarla yapılır.** Tablolarda RLS açıktır ama hiçbir okuma kuralı tanımlanmaz. `get_room_state`, her oyuncuya kendine özel görünümü döner: herkesin renk desenleri, oyuncunun kendi tahminleri, çizense gizli kelime, kendi özel kelimeleri. Böylece yukarıdaki tablodaki "Okuma" sütunu, satır kuralları yerine fonksiyonların içinde uygulanır.

- `submit_guess`: Tahmini normalleştirir ve geçerli olup olmadığını kontrol eder. Wordle desenini hesaplar, puanı yazar. Oyuncuya **yalnızca** deseni döner. Odaya da yalnızca deseni yayınlar.
- `get_my_turn_view`: Çizene gizli kelimeyi, tahmin edene kendi tahminlerini ve açılmış ipuçlarını döner.
- `tick`: Aşama geçişlerini yapar (seçim → çizim → gösterim → sonraki tur / raunt sonu) ve ipucu harflerini açar. **İdempotenttir**: Satır kilidi (`FOR UPDATE`) ve `version` kontrolü kullanır, bitiş zamanı gelmeden hiçbir şey yapmaz. Böylece birden çok istemci aynı anda çağırsa bile tek bir geçiş olur.

### 5.4 Eşzamanlılık
- **Kanal:** Her oda için özel (private) bir Realtime kanalı açılır: `room:<room_id>`. `realtime.messages` üzerindeki RLS kuralı, yalnızca o odanın oyuncularının dinlemesine ve yayın yapmasına izin verir.
- **Presence:** Kimin bağlı olduğunu anlık gösterir ve çizen-kopma kuralını besler.
- **Çizim (istemciden istemciye Broadcast, veritabanına yazılmaz):**
  - Noktalar 0..1 arasında normalleştirilmiş koordinatlarla gönderilir. Tuval 4:3 oranındadır.
  - Çizgiler yaklaşık **100 ms'lik paketler** halinde iletilir, yani saniyede en fazla 10 paket. Mesajlar: `stroke`, `undo`, `clear`.
  - **Neden 100 ms:** Ücretsiz planın Realtime sınırı saniyede 100 mesajdır ve teslim edilen her kopya ayrı sayılır. 8 kişilik bir odada 10 paket × 7 alıcı = 70 mesaj/sn eder, sınırın altında kalır. Paket aralığı yapılandırılabilir olmalıdır.
  - Alıcılar, çizgiler arasını yumuşatarak çizer (interpolasyon).
  - **Tam senkron:** Yeni gelen ya da yeniden bağlanan oyuncu `canvas_sync_request` gönderir. Çizenin istemcisi tüm çizgi listesini `canvas_sync` ile yollar. Çizen de kopmuşsa tuval boş başlar, bu kabul edilen bir sınırdır.
  - Alıcılar, o anki çizen dışından gelen çizim mesajlarını yok sayar. Grup güvenilir olduğu için daha sıkı sunucu doğrulaması ilk sürümde yok.
- **Oyun durumu (veritabanından istemciye):** Durum değiştiren her fonksiyon, `realtime.send` ile odaya kısa bir olay yayınlar: `state_changed {version}`, `guess_pattern {player_id, attempt, pattern}`, `player_solved {player_id, points}`. İstemciler `state_changed` olayını bir **uyarı** olarak kabul eder ve `get_room_state` ile güncel durumu çeker. Eski bir `version` gelirse yok sayılır. Kaçırılan bir olay sorun yaratmaz, çünkü bir sonraki çekme her şeyi düzeltir.
- **Süre:**
  - Bütün bitiş zamanları sunucuda `timestamptz` olarak tutulur.
  - İstemci katılırken ve birkaç dakikada bir `server_now` ile saat farkını ölçer, geri sayımı buna göre gösterir. Böylece bütün ekranlar aynı kalan süreyi gösterir.
  - Yerel süre dolduğunda istemciler `tick` çağırır (aynı anda gelmemeleri için 0–300 ms rastgele gecikmeyle).
  - **Güvenlik ağı:** `pg_cron` her 10 saniyede bir, süresi 3 saniyeden fazla geçmiş aktif odalar için `tick` çalıştırır. Ayrıca 60 gün kullanılmayan odaları temizler.

### 5.5 Arayüz
- **Teknoloji: Derleme adımı olmayan statik site.** HTML, CSS ve modern JavaScript (ES modülleri) kullanılır, tipler JSDoc ile belirtilir. `supabase-js` v2, sürümü sabitlenmiş bir ESM CDN adresinden yüklenir.
  - *Neden (kurucunun kararı):* Bu çalışma ortamı npm paketlerini indiremiyor, bu yüzden React ve TypeScript ile derleme yerelde test edilemez. Derlemesiz yapı GitHub Pages'te doğrudan çalışır ve bakımı da daha kolaydır.
- **Ekranlar:** giriş (oda aç / koda katıl), lobi (oyuncular, ayarlar, özel kelimeler), oyun, raunt sonu sıralaması.
- **Oyun ekranı:** Ortada tuval. Altında kelime kutucukları, kalan süre çubuğu, tahmin satırları ve Türkçe klavye. Yanda oyuncu listesi (her oyuncunun renk deseni ve puanı). Telefonda öğeler üst üste dizilir.
- **Çizim araçları:** kalem, silgi, 12 renklik palet, 3 kalınlık, geri al, temizle. Fare ve dokunmatik ekranda çalışır (Pointer Events), `devicePixelRatio` dikkate alınır.
- **Erişilebilirlik ve duyusal rahatlık:**
  - Animasyonlar sakindir ve `prefers-reduced-motion` ayarına uyar. Yanıp sönme olmaz.
  - Sesler yumuşaktır ve tek tuşla kapatılabilir.
  - Turuncu-mavi **yüksek kontrast modu** vardır.
  - Yazılar büyüktür, düzen her turda aynı kalır, yönergeler net ve kısadır.
  - Süre çubuğu yalnızca son 15 saniyede renk değiştirir.
  - Kelimeyi bulamayan oyuncuya kibar bir dille kelime gösterilir ("Kelime: KALEM — çok yaklaştın!").
- **Tepkiler:** Herkes 👏 😂 🤔 🔥 tepki düğmelerini kullanabilir. Tepkiler Broadcast ile iletilir ve kısa süre görünür.

## 6. Kısıtlar ve ortam
- **Supabase (karar):** Oyun için ücretsiz planda **yeni ve ayrı bir proje** açılır, bölgesi **Frankfurt (eu-central-1)** olur. Mevcut Tokyo projesine ve oradaki uygulamalara dokunulmaz.
- **Anonim giriş**, yeni projede Supabase panelinden (Authentication → Sign In / Providers) bir kez açılmalıdır. Oturum açma için hız sınırları varsayılan değerlerinde bırakılır.
- **Uyku modu:** Ücretsiz projeler bir hafta kullanılmazsa duraklatılır. Bunu önlemek için GitHub Actions, 3 günde bir projeye hafif bir sağlık isteği gönderir. Proje yine de duraklarsa, oyun arayüzü "Sunucu uyuyor, yöneticiye haber verin" mesajı gösterir. Yeniden başlatmayı grup üyeleri değil, yönetici yapar. *(Kurucunun kararı.)*
- **GitHub:** Bu çalışma ortamındaki GitHub erişimi şu an geçersiz. Yayınlama adımında depo bağlantısı yeniden kurulacak. Depo herkese açık olacak.
- `config.js` içindeki Supabase adresi ve publishable anahtar herkese açık olabilir. Güvenlik RLS ve fonksiyonlarla sağlanır. Gizli anahtarlar (service role) asla depoya girmez.

## 7. Test
- **Saf mantık:** Wordle deseni (tekrarlanan harfler dahil), Türkçe normalleştirme, puan hesabı ve süre/saat farkı hesabı `node --test` ile, ek paket olmadan test edilir. Normalleştirme ve desen hesabı için SQL tarafında da **aynı vakalar** çalıştırılır.
- **Veritabanı:** Her fonksiyon, işlem içinde çalışıp geri alınan SQL test betikleriyle sınanır. RLS de test edilir: başka odanın verisi okunamamalı, gizli kelime okunamamalı, başkasının tahmin metni görünmemeli.
- **Çok oyunculu uçtan uca test:** Birden çok tarayıcı sekmesiyle bir raunt baştan sona oynanır. Kontrol listesi: kopma ve geri dönme, sonradan katılma, eş zamanlı `tick`, erken bitiş, raunt sonu.

## 8. Yayınlama
- Depo yapısı: `/` statik site, `/supabase/migrations` SQL göçleri, `/data` kelime listeleri ve yükleme betikleri, `/tests`, `/docs`.
- GitHub Pages, GitHub Actions ile her `main` gönderiminde yayınlanır. Testler de Actions'ta çalışır.
- README'de grup için "Nasıl oynanır" bölümü (Türkçe) ve kelime listesi lisansları yer alır.

## 9. Değerlendirilen yaklaşımlar
1. **Oda sahibinin tarayıcısı oyunu yönetir, Supabase yalnızca mesaj taşır.** En hızlı kurulan yol. Reddedildi: Gizli kelime herkesin tarayıcısına gider ve oda sahibi koparsa oyun durur.
2. **Supabase yönetir: kurallar veritabanında, çizim Broadcast'te. ✅ Seçildi.** Hile yapılamaz, tek bir doğruluk kaynağı var, yeniden bağlanma güçlü, ek sunucu gerekmiyor. Bedeli: Tahmin göndermek bir veritabanı gidiş-dönüşü gerektirir (~100–300 ms), ki sıra tabanlı bir oyun için bu yeterince hızlıdır.
3. **Ayrı bir oyun sunucusu, Supabase yalnızca veri.** Zamanlama üzerinde en ince kontrolü verir. Reddedildi: İkinci bir servis demek, oyun "Supabase'de host" olmaktan çıkar ve bu ölçek için gereksiz bakım yükü getirir.

## 10. Grubun verdiği kararlar
- Oyunu yalnızca grup oynar.
- Çizerek anlatma ve Wordle tarzı tahmin birleştirilecek.
- Herkes kendi adına puan toplar. Hedef puan 120, raunt sonunda sıralama tablosu açılır.
- Diğer oyuncuların yalnızca renk desenleri görünür, harfleri gizlidir (karar A).
- Varsayılan Genel mod: çizene 3 kelime sunulur, grup kelime ekleyebilir. Özel ilgi alanı kategorisi yok.
- Süre baskısı olacak ama dengeli tutulacak.
- Mimari: Yol 2.
- Supabase: yeni ve ayrı bir proje, Frankfurt.
- Özel kelimeler: gizli liste + izleyici kuralı.

## 11. Açık sorular (çözüldü)
- **Hangi Supabase projesi?** → Yeni proje, Frankfurt (grubun kararı).
- **Özel kelimelerde adalet?** → Gizli liste + izleyici kuralı (grubun kararı).
- **Çizen koparsa puanlar?** → Kazanılan puanlar korunur (kurucunun kararı, §3.4).
- **Uzun süreli odada oyuncu kimliği?** → Etkin oyuncu sınırı, takma adla devralma, oda sahibinin oyuncu çıkarabilmesi (kurucunun kararı, §3.1).
- **Serbest sohbet?** → İlk sürümde yok, yalnızca emoji tepkileri var. Grup oynarken zaten konuşabiliyor. İstenirse sonra eklenir. *(Kurucunun kararı.)*

## 12. Geliştiriciye bırakılanlar
- Doğrulama sözlüğünün kaynağı (açık lisanslı olmak şartıyla) ve çizim havuzunun hazırlanma yöntemi.
- Görsel stil, renk paleti, yazı tipi (sakin, net, yüksek okunurluk ilkeleri içinde).
- Tablo ve sütun adlarının ayrıntıları, indeksler.
- CDN seçimi (sürümü sabitlenmiş olmak şartıyla).
