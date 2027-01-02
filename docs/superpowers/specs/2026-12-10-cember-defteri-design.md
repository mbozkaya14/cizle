# Çember Defteri — Tasarım Belgesi

*Tarih: 2026-12-10 · Durum: Onay bekliyor · Önceki belge: `2026-12-01-cizle-design.md`*

## 1. Amaç ve neden

Çizle şu an yalnızca **aynı anda** oynanan bir oyun: bir oda kodu, birlikte çevrimiçi olan oyuncular, tur bitince kaybolan çizimler. Hedef kitle genişliyor:

- **Ana kitle 8–17 yaş.** Çocuklar evden, **arkadaşları ve aileleriyle** çevrimiçi oynuyor.
- **Büyükler** istediklerinde seve seve katılabilmeli.

Gartic.io Türkiye'de yerleşik bir oyun. Çizle onunla aynı yerde yarışmayacak, şu üç farkla ayrışacak:

1. **Yabancı yok.** Herkese açık oda, eşleştirme ve sohbet olmayacak. Çocuklar yalnızca tanıdıklarıyla oynar. Gartic.io App Store'da 12+ olarak listeleniyor, Çizle'nin kitlesinin yarısı bu sınırın altında.
2. **Zaman içinde süren oyun.** Oyunu açtığında kimse çevrimiçi değilse de bir şeyler yapılabilir: biri öğlen çizer, diğerleri akşam ya da ertesi sabah çözer.
3. **Çember Defteri.** Çizimler kaybolmaz. Nasıl çizildikleri baştan oynatılabilir şekilde, çembere ait ortak bir deftere kaydedilir. Her ay bir albüm sayfası çıkar. Büyüklerin "ben de katılayım" demesinin en güçlü sebebi bu olacak.

Sonraki aşamalar (bu belgenin kapsamı dışında): **Kelime Kartı** (her tur bir kelime öğretir) ve **Birlikte Mod** (aile tek takım).

**Başarı ölçütü:** Bir çocuk bir akşam çember kurar, arkadaşlarını ve annesini davet eder. Ertesi gün okuldan dönünce bildirimle gelen çizimleri çözer, kendisi de bir çizim gönderir. Ay sonunda albümü ailesiyle birlikte açıp güler.

## 2. Hedefler, kapsam dışı olanlar, istenmeyenler

**Hedefler**
- Kalıcı **çemberler** (arkadaş ya da aile grupları, 2–12 kişi).
- **Zaman içinde süren turlar:** kaydedilen bir çizim, baştan oynatma, Wordle tarzı tahmin.
- Çembere özel **defter** ve aylık **albüm**.
- Hesapsız çocuk kimliği ve **cihaz bağlama kodu**.
- **Ebeveyn gözü:** isteğe bağlı, e-postayla giriş yapan bir yetişkin üyeleri ve defteri görür, gerekeni siler.
- **Bildirimler** ve telefona eklenebilir web uygulaması (PWA).
- Mevcut canlı oyunun çemberden başlatılabilmesi ve canlı turların da deftere girmesi.

**Kapsam dışı (bu aşama)**
- Kelime Kartı ve Birlikte Mod.
- Mağaza uygulaması (Yöntem 2). İleride Capacitor gibi bir araçla mümkün olacak şekilde bırakılır.
- Okul ya da sınıf modu.
- Ödeme ya da reklam.

**İstenmeyenler (çalışsa bile başarısızlık sayılır)**
- Çocuktan e-posta, telefon, gerçek ad, konum ya da fotoğraf gibi kişisel bir veri istenmesi.
- Onay olmadan birinin çembere girebilmesi.
- Herhangi bir yerde serbest sohbet.
- Bildirimde ya da önizlemede gizli kelimenin görünmesi.
- Suçluluk duygusu üreten ya da baskı kuran mekanikler: "seriyi kaybettin!", sonuncuyu gösteren sıralamalar, gece bildirimleri.
- Yetişkinlerin çocuk çemberlerinde "denetleyici" gibi hissettirmesi. Ebeveyn gözü görünürdür ama oyuna karışmaz.

## 3. Grubun verdiği kararlar

- Hedef kitle 8–17 yaş. Büyükler de katılabilir. Oyun evden, arkadaşlarla ve aileyle çevrimiçi oynanır.
- Oyun zaman içinde de sürmeli. Gartic'ten ayıran ilk özellik **Çember Defteri**. Kelime Kartı ve Birlikte Mod sonra eklenecek.
- **Çemberi çocuk kurar.** Davet bağlantısıyla gelen her yeni üyeyi çemberi kuran kişi onaylar.
- Her çemberin isteğe bağlı bir **ebeveyn gözü** vardır: bir yetişkin üyeleri ve defteri görür, silebilir, ama oyuna karışmaz.
- **Kimlik:** çocuklar hesapsız olur ve cihaz bağlama koduyla cihaz değiştirir. Ebeveyn gözü e-postayla giriş yapar.
- **Yöntem 1:** mevcut Supabase ve GitHub Pages yapısı genişletilir, uygulama telefona eklenebilir hale getirilir (PWA).

- Aynı cihazı birden fazla kişi kullanabilir: "Kim oynuyor?" ekranı.

## 4. Değerlendirilen yaklaşımlar

1. **Mevcut yapıyı genişletmek + PWA. ✅ Seçildi.** Supabase'de yeni tablolar ve fonksiyonlar, bildirim için tek bir Edge Function, ön yüzde bir service worker ve uygulama bildirimi (manifest). Mevcut testleri, güvenlik modelini ve canlı oyunu korur. Bedeli: iPhone'da bildirimler yalnızca uygulama ana ekrana eklendiğinde çalışır.
2. **Mağaza uygulaması (React Native / Expo).** Bildirimler her yerde sorunsuz çalışır. Reddedildi: ön yüzün tamamen yeniden yazılması gerekir, mağazaların çocuk uygulaması incelemeleri sıkıdır, geliştirici hesabı ücretlidir ve bu çalışma ortamında inşa edilip test edilemez.
3. **İkinci bir altyapı (ör. bildirim ve depolama için Firebase).** Reddedildi: aynı işi iki sistemde yapmak demek, bir getirisi yok.

## 5. Kimlik

### 5.1 Profil ve cihazlar (çocuklar)
- Bugün bir oyuncu, tarayıcıdaki anonim oturuma (`auth.uid()`) bağlı. Bunun yerine bir **profil** kavramı gelir. Bir profil = bir kişi. Bir profilin birden çok **cihazı** olabilir, her cihaz kendi anonim oturumuna sahiptir.
- Profil, çocuk bir çembere ilk kez katılırken ya da çember kurarken kendiliğinden oluşur. Profilde yalnızca **takma ad** ve **renk** bulunur.
- **Ortak cihaz, "Kim oynuyor?" ekranı (grubun kararı):** Bir cihazda birden çok profil bulunabilir; aile tableti ya da kardeşler için. Uygulama açılınca cihazdaki profiller listelenir ve kişi kendini seçer. Şifre yok.
  - Bu, kasıtlı olarak kabul edilen bir risk: o cihazı kullanan biri kardeşinin yerine de oynayabilir.
  - **Teknik sonuç:** "Kim işlem yapıyor?" sorusu artık yalnızca `auth.uid()` ile cevaplanmaz. Her fonksiyon bir `p_profile_id` alır, sunucu da bu profilin çağıran cihaza (anonim oturuma) bağlı olduğunu kontrol eder.
  - Cihaza yeni profil eklemenin iki yolu var: yeni bir kişi olarak bir çembere katılmak, ya da cihaz bağlama koduyla başka cihazdaki bir profili bu cihaza da bağlamak.
  - Bir cihazda en fazla 6 profil olabilir. Bir profil cihazdan kaldırılabilir; bu, profili silmez, yalnızca o cihazla bağını koparır.
- **Cihaz bağlama kodu:**
  1. Eski cihazda "Yeni cihaz ekle"ye basılır.
  2. 6 haneli bir kod çıkar. Kod 10 dakika geçerlidir ve tek kullanımlıktır.
  3. Kod yeni cihaza girilir ve yeni cihaz aynı profile bağlanır.
  - Kaba kuvvete karşı: bir cihaz 10 dakikada en fazla 5 yanlış kod deneyebilir.
- **Kurtarma (eski cihaz yoksa):**
  1. Yeni cihaz çemberin davet bağlantısını açar.
  2. "Ben zaten bu çemberdeyim" seçeneğini seçer ve kendi takma adını **yazar**. Üye listesi gösterilmez, çünkü davet bağlantısı onaysız kişilere hiçbir şey göstermemeli. Yazılan ad bir üyeyle eşleşmezse istek yine oluşur ama kurucuya "eşleşen üye yok" uyarısıyla gider.
  3. Çemberi kuran kişi **ya da** ebeveyn gözü isteği onaylar, cihaz o profile bağlanır.
- **Kurucu da ulaşılamazsa:** Kurucu 7 gün hiç görünmezse, onay yetkileri (katılma ve kurtarma istekleri) geçici olarak çemberin en eski etkin üyesine geçer. Kurucu dönünce yetkiler kendisine geri gelir. *(Kurucunun kararı.)*
- Oda kodlu **misafir oyun** bugünkü gibi profilsiz devam eder.

### 5.2 Ebeveyn gözü (yetişkinler)
- Yetişkin, e-postasına gelen **6 haneli tek kullanımlık kodla** giriş yapar (Supabase e-posta OTP).
  - *Neden kod, bağlantı değil:* telefona eklenmiş web uygulamasında e-postadaki bağlantı ayrı bir tarayıcıda açılır, kod girmek daha sorunsuzdur.
- Çemberi kuran kişi "Ebeveyn davet et" ile ayrı bir davet bağlantısı üretir. Bu bağlantı **tek kullanımlıktır ve 24 saat geçerlidir.** Yetişkin bağlantıyı açıp e-postayla giriş yaptıktan sonra, kurucu onu **ayrıca onaylar**. Onay ekranında e-posta adresi kısmen gizli gösterilir (`a***@gmail.com`). Bağlantı yanlış birinin eline geçerse bu onay adımı korur. Bir çemberde en fazla 2 ebeveyn gözü olabilir. *(Kurucunun kararı.)*
- **Yetki sırası:** Kurucu bir ebeveyn gözünü çıkarabilir. Ebeveyn gözü kurucu dahil her üyeyi çembere çıkarabilir ve çemberi silebilir, ama sahipliği devralamaz ya da devredemez. *(Kurucunun kararı.)*
- **Aynı cihazda yetişkin ve çocuk:** Ebeveyn gözü ayrı bir "Ebeveyn" bölümünde, çocuğun oturumundan **bağımsız ikinci bir oturumla** çalışır (ayrı depolama anahtarı). Yetişkin girişi çocuğun oturumunu kapatmaz.
- Ebeveyn gözü şunları yapabilir:
  - üyeleri görmek ve çıkarmak;
  - defteri görmek ve kart silmek;
  - kaldırılan kartları geri açmak ya da silmek;
  - kurtarma isteklerini onaylamak;
  - çemberi silmek.
- Ebeveyn gözü oyunda puan almaz. Yetişkin oynamak da isterse, kendi cihazında ayrıca bir çocuk profili gibi katılır.
- **E-posta servisi:** Supabase'in varsayılan e-posta servisi gerçek kullanıcılara gönderim yapmıyor. Kullanıcının kendi ücretsiz SMTP hesabıyla (Brevo, Resend vb.) özel SMTP ayarlanmalı. Bu, kullanıcının yapacağı bir kurulum adımı.

## 6. Çember

- **Ad:** en fazla 24 karakter, isteğe bağlı bir emoji ile. **Üye sayısı:** en fazla 12. Bir profil en fazla 10 çembere üye olabilir.
- **Davet bağlantısı:** `…/#/katil/<jeton>`. 24 saat geçerlidir, süre içinde birden çok kişi kullanabilir, çemberi kuran kişi bağlantıyı iptal edebilir.
- Bağlantıyı açan kişi takma adını yazar ve bir **katılma isteği** gönderir. Çemberi kuran kişi onaylayana kadar hiçbir şey göremez.
- Sahiplik devredilebilir. Kurucu ayrılırsa, en eski üye sahip olur.
- Üyeler kendileri ayrılabilir. Ayrılan üyenin defterdeki eski çizimleri kalır, adı "eski üye" olarak görünür. Silinmesini isterse kendi kartlarını silebilir.

## 7. Zaman içinde süren tur ("çizim kartı")

1. Çizen, "Çiz"e basar ve 3 seçenek görür (kolay, orta, zor). Seçenekler mevcut kelime havuzundan ve çemberin özel kelimelerinden gelir. Odalardaki özel kelime kuralları çembere taşınır: liste gizlidir, kelimeyi ekleyen o tur izleyici olur.
2. **Çizim süresi en fazla 90 saniye.** Bu hem oyunun ruhunu korur hem de kaydedilen verinin boyutunu sınırlar. Çizen erken bitirip "Gönder" diyebilir.
3. Çizgiler zaman bilgisiyle kaydedilir ve sunucuya tek parça olarak gönderilir. Kart **açık** duruma geçer ve üyelere bildirim gider.
4. **Tahmin eden:**
   - Kartı açınca çizim baştan oynatılır. Hızlandırma ve atlama düğmeleri vardır.
   - 6 tahmin hakkı vardır, Wordle renkleri aynen geçerlidir.
   - **Hız bonusu yoktur**, çünkü oyuncular farklı saatlerde oynuyor.
   - **İpucu:** 3. yanlış tahminden sonra bir harf açılır. 6–7 harfli kelimelerde 5. yanlış tahminden sonra ikinci bir harf açılır. Odalardaki gibi süreye bağlı değil, deneme sayısına bağlıdır.
   - Diğer oyuncuların yalnızca renk desenlerini görür (karar A korunur).
5. **Puan:**
   - Tahmin eden: denemeye göre `[10, 8, 6, 5, 4, 3]`.
   - Çizen: kelimeyi bulan her kişi için +2, kart başına en fazla 10.
   - İzleyici: bulan kişi başına +1.
6. Kart, **kart açıldığı andaki üyelerin hepsi** oynayınca ya da **48 saat** dolunca kapanır. Kelime herkese açılır ve kart deftere girer.
7. Bir profilin katıldığı her çemberde aynı anda en fazla **1 açık kartı** olabilir. Farklı çemberlerde ayrı açık kartlar oluşturabilir. (Kurucunun kararı.)
8. Kart açıkken çembere sonradan katılan biri kartı oynayabilir, ama kapanma koşulunu bekletmez.

## 8. Defter ve albüm

- Defterde ay ay gruplanmış kartlar bulunur. Her kart küçük bir önizleme olarak görünür; önizleme çizgilerden istemcide çizilir, ayrı bir görüntü saklanmaz. Kart açılınca şunlar görünür: baştan oynatma, kelime, kim kaçıncı denemede buldu, kazanılan puanlar.
- **Canlı turlar da deftere girer.** Canlı oyunda çizenin cihazı, tur bitince çizgi kaydını sunucuya gönderir. Gönderemezse, örneğin bağlantı koptuysa, o tur deftere girmez. Bu kabul edilen bir sınır.
- **Albüm:** Her ayın sayfası o ay biter bitmez görünür olur ve defter verisinden istek anında hesaplanır, ayrıca saklanmaz. Başlıklar:
  - "Ayın çizeri" (en çok çizim gönderen),
  - "Göz açıp kapayıncaya kadar" (en az denemede bulunan çizim),
  - "Bilmece ustası" (bulunması en çok deneme gerektiren ama yine de bulunan çizim),
  - "Çemberin kelimesi" (ayın ilk çizimi ya da rastgele bir çizim),
  - "Puan şampiyonu" (ayın toplam puanı en yüksek olan).
  - **Kural:** Başlıklar mümkünse farklı kişilere gider. Kimse sonuncu olarak gösterilmez. Puan şampiyonu dışında sıralama tablosu yoktur.
- Albüm sayfası paylaşılabilir bir görüntü olarak **indirilebilir**. Görüntü istemcide oluşturulur ve yalnızca indiren kişinin cihazına iner, sunucuya bir şey yüklenmez.

## 9. Bildirimler

- Bildirim türleri: yeni kart, kartın kapanması ("Kelime: KAPLAN, 3 kişi buldu"), katılma isteği (kurucuya), kurtarma isteği (kurucuya ve ebeveyn gözüne), kaldırılan kart (kurucuya ve ebeveyn gözüne).
- **Bildirimlerin içinde gizli kelime asla yer almaz.** Kart açıkken bildirimde yalnızca "Deniz yeni bir çizim gönderdi (5 harf)" yazar.
- **Sessiz saatler:** 21:30–08:00 arası, Türkiye saatiyle. Bu saatlerde oluşan bildirimler sabah 08:00'de tek bir özet olarak gönderilir.
- Bildirim izni bir düğmeyle istenir, kendiliğinden sorulmaz. Her cihaz izni kendi ayarlarından kapatabilir.
- iPhone'da, uygulama ana ekrana eklenmemişse bir ekleme rehberi gösterilir.
- **Teknik:** Web Push (VAPID). Abonelikler cihaz başına saklanır. Veritabanı, bildirim gerektiren olayları bir kuyruğa yazar. Bir Supabase Edge Function bu kuyruğu işler; cron ile her dakika çalışır ya da `pg_net` ile tetiklenir. Uygulama telefona eklenebilir olmalıdır: uygulama bildirimi (manifest), simgeler, service worker.

## 10. Güvenlik, gizlilik, KVKK

- **Mevcut model korunur:** bütün okuma ve yazma işlemleri `SECURITY DEFINER` fonksiyonlarla yapılır, istemcinin tablolara doğrudan hiçbir erişimi yoktur. Çember yetkisi, profil üyeliğiyle kontrol edilir.
- Her çember için özel bir Realtime kanalı (`circle:<id>`) açılır ve yalnızca üyeler dinleyebilir. Bu kanal canlı güncellemeler (yeni kart, tahmin desenleri) içindir.
- **Toplanan veri:**
  - Çocuktan: takma ad, renk, çizimler (çizgi kayıtları), tahminler, cihazın anonim kimliği, bildirim aboneliği.
  - Yetişkinden: e-posta adresi.
- **Silme:**
  - Herkes kendi kartını silebilir. Kurucu ve ebeveyn gözü her kartı silebilir.
  - Bir profil silinince onun kartları ve tahminleri de silinir.
  - 12 ay kullanılmayan çember silinir. "Kullanılmayan": 12 ay boyunca hiçbir üyenin çembere girmediği, kart ya da canlı tur oynanmadığı çember. Üyelere ve ebeveyn gözüne 30 gün önce **uygulama içinde ve bildirimle** haber verilir. E-posta gönderilmez, böylece ikinci bir e-posta servisi gerekmez. *(Kurucunun kararı.)*
- **"Bunu kaldır":** Kart, çember için hemen gizlenir. Kurucuya ve ebeveyn gözüne bildirim gider, onlar kartı geri açar ya da siler.
- **Aydınlatma metni:** Türkçe, çocukların da anlayabileceği bir dille, uygulamanın içinde. *Not: Metnin bir hukukçu tarafından gözden geçirilmesi önerilir. Bu belge hukuki görüş değildir.*
- **Boyut sınırları:** Bir çizim kaydı en fazla 200 KB olabilir; sunucu bunu kontrol eder. Ücretsiz planın 500 MB'lık veritabanı yaklaşık 20.000 kart taşır. Gerektiğinde eski kartlar Storage'a taşınabilir, bu ilk sürümde yok.

## 11. Mevcut oyunla ilişki

- Oda kodlu misafir oyun bugünkü gibi kalır. Deftere bir şey kaydetmez.
- Çemberden "Canlı oyun başlat" denince çembere bağlı bir oda açılır. Çember üyelerine "Canlı oyun başladı" bildirimi gider. Katılım kod yazmadan olur.
- Canlı odadaki oyuncu kimliği, çemberdeki profille eşleşir.
- **Canlı oyunda en fazla 8 kişi:** Çember 12 kişiye kadar çıkabilir, ama canlı odada en fazla 8 kişi bulunabilir. Bu sınır, ücretsiz planın Realtime sınırından geliyor (saniyede 100 mesaj). Dokuzuncu kişi "Canlı oda dolu, sıradaki çizimi defterden çözebilirsin" mesajını görür. İzleyici modu yok, çünkü izleyiciler de mesaj sayısını artırır. *(Kurucunun kararı.)*
- **Canlı tur puanları ayrı tutulur:** Canlı turlar deftere sonuçlarıyla birlikte girer, ama albümdeki "Puan şampiyonu" yalnızca zaman içinde süren kartların puanlarıyla hesaplanır. Canlı puanlarda hız bonusu var ve raunt 120 puanda bitiyor, yani iki sistem farklı ölçüyor ve karıştırılmamalı. *(Kurucunun kararı.)*
- Mevcut kurallar, puanlama, ipuçları ve tick mekanizması canlı oyunda aynen geçerlidir.

## 12. Arayüz (kaba taslak)

```
Ana sayfa (giriş yapılmışsa)
┌ Çemberlerim ─────────────────────────────┐
│ 🐯 Ailem        2 yeni çizim · 1 bekliyor │
│ ⚽ Sınıf 6B     Ayşe çiziyor…              │
│ [+ Çember kur]   [Oda koduyla katıl]      │
└──────────────────────────────────────────┘
Çember sayfası
┌ 🐯 Ailem ───────────────── 5 üye · ⚙ ──┐
│ Bekleyen: [Deniz'in çizimi · 5 harf ▶] │
│ [ Çiz ]  [ Canlı oyun başlat ]          │
│ Defter ▸ Aralık  ▦▦▦▦▦▦▦  · Albüm ▸     │
└────────────────────────────────────────┘
```

- Görsel dil mevcut tasarım sistemiyle aynı kalır: kareli defter zemini, Atkinson Hyperlegible yazı tipi, sakin renkler, yüksek kontrast ve azaltılmış hareket desteği.
- "Defter" metaforu görsel olarak da işlenir: kartlar defter sayfasına yapıştırılmış kâğıtlar gibi görünür.

## 13. Test

- **SQL:**
  - Çember, üyelik, onay, davet süresi, cihaz bağlama (süre, tek kullanım, deneme sınırı), kurtarma onayı.
  - Kart yaşam döngüsü (açılma, tahmin, ipucu, kapanma, 48 saat), puanlama, gizlilik (kelime ve başkasının tahmin metni sızmıyor).
  - Ebeveyn gözü yetkileri, silme zincirleri, "Bunu kaldır", albüm hesaplama, sessiz saat kuyruğu.
  - Bütün yetki kontrolleri, ebeveyn gözü olmayan bir yetişkini ve çember dışından bir kullanıcıyı da kapsar.
- **JS:** Çizgi kaydı ve oynatma (zaman damgaları, hızlandırma, atlama), çizim boyutu sınırı, albüm başlığı dağıtımı. Albüm hesabı istemcide yapılırsa o da test edilir.
- **Tarayıcı:** Kart çizme, gönderme, oynatma ve tahmin akışı; cihaz bağlama akışı; önizleme sayfasıyla ekran görüntüleri.
- **Canlı:** Bildirimler (Android Chrome + masaüstü) ve iPhone'da ana ekrana ekleme akışı. Bu adım kullanıcının cihazlarıyla elle yapılır.

## 14. Geliştiriciye bırakılanlar

- Tablo ve fonksiyon adları, çizgi kaydının sıkıştırma biçimi (koordinat ve zaman farkı kodlaması gibi).
- Oynatma hızları ve atlama davranışının ayrıntısı.
- Defter ve albüm sayfalarının görsel ayrıntıları (mevcut tasarım ilkeleri içinde).
- Bildirim kuyruğunun tetikleme yöntemi: cron ya da `pg_net`.
- Albüm görüntüsünün oluşturulma tekniği.
