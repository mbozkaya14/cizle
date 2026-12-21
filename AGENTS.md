# Çizle: yapay zekâ ajanları için çalışma kuralları

Bu dosyayı Claude Code, Codex ve Antigravity (Gemini) okur. Kurallar üçü için de aynıdır.
Proje dili Türkçedir: arayüz metinleri, commit mesajları ve belgeler Türkçe yazılır.

## Proje

Çizle, bir grubun kendi arasında oynadığı çok oyunculu bir çizim ve kelime tahmin oyunudur.
Biri çizer, diğerleri Wordle gibi harf harf tahmin eder. Oyuncuların çoğu 8–17 yaş arası
çocuklardır, aralarında otizm spektrumunda bir çocuk da var. Sakin, öngörülebilir ve güvenli
bir deneyim, yeni özelliklerden daha önemlidir.

- Canlı site: https://mbozkaya14.github.io/cizle/ (GitHub Pages, `main` dalından yayınlanır)
- Sunucu: Supabase projesi `cizle`, kimliği `pcxvgmttlefcozwzixai` (Frankfurt)

## Yapı

- `web/`: derleme adımı yok. Düz HTML, CSS ve ES modülleri; türler JSDoc ile yazılır.
  - `js/lib/`: saf yardımcılar (Türkçe harfler, Wordle, çizgi, saat).
  - `js/net/`: Supabase istemcisi ve RPC sarmalayıcıları.
  - `js/state/`, `js/ui/`: durum ve ekranlar.
  - `preview.html`: sahte durumla ekran önizleme (yalnızca testler için).
- `supabase/migrations/NNNN_ad.sql`: veritabanı göçleri, sırayla uygulanır.
- `tests/`:
  - `*.test.mjs`: Node testleri.
  - `sql/*.test.sql`: veritabanı testleri.
  - `e2e/`: Playwright (Python) testleri.
  - `vectors/`: JS ile SQL'in ortak test verileri.
- `docs/superpowers/specs/`: tasarım belgeleri.
- `docs/superpowers/plans/`: uygulama planları.
- `docs/security-notes.md`: bilinçli güvenlik kararları.

## Komutlar

- `npm test`: Node testleri (Node 22).
- `bash scripts/run-sql-tests.sh [dosya ...]`: Geçici bir Postgres 16 kurar, bütün göçleri
  uygular ve SQL testlerini çalıştırır. Postgres başka bir yerdeyse `PG_BIN` ile yolunu ver
  (macOS Homebrew: `PG_BIN=/opt/homebrew/opt/postgresql@16/bin`). Postgres kurulu değilse
  bu testleri GitHub Actions çalıştırır; bunu açıkça söyle, testler geçti deme.
- Ekran testleri:
  1. `(cd web && python -m http.server 8080)` ile yerel sunucuyu başlat.
  2. `python -m pytest tests/e2e -v` ile testleri çalıştır.
  `CIZLE_LIVE=1` canlı Supabase'e bağlanan testleri de açar; bu testleri yalnızca kullanıcı
  isterse çalıştır.
- Her push'ta `.github/workflows/test.yml` bütün testleri çalıştırır. Kırmızı CI ile iş bitmiş
  sayılmaz.

## Değişmez kurallar

1. **Güvenlik modeli:**
   - İstemci rollerinin (`anon`, `authenticated`) tablolar üzerinde hiçbir yetkisi yoktur.
   - Bütün okuma ve yazma `public` şemasındaki `SECURITY DEFINER` fonksiyonlarla yapılır.
     Bu fonksiyonlar `set search_path = ''` kullanır ve çağıranı `auth.uid()` ile doğrular.
   - Gizli veriler `private` şemasında durur.
   - RLS politikası ekleyerek kısa yol açma.
2. **Gizli bilgiler:**
   - Gizli kelime, tur ya da kart bitmeden çizen dışında kimseye gitmez. Bu, Realtime
     yayınlarında, bildirimlerde ve hata mesajlarında da geçerlidir.
   - Başkalarının tahmin metni hiçbir istemciye gitmez; yalnızca renk desenleri gider.
3. **Anahtarlar:**
   - Depoya yalnızca `web/js/config.js` içindeki *publishable* anahtar girer.
   - Service role anahtarı, VAPID gizli anahtarı, e-posta servisi şifresi ve `.env` dosyaları
     asla commit edilmez.
4. **Türkçe harfler:** Büyük harfe çevirmek için `toUpperCase()` ya da SQL `upper()`
   kullanılmaz. `web/js/lib/turkish.js` ve SQL'deki açık eşleme kullanılır (i→İ, ı→I).
   JS ile SQL aynı sonucu vermeli; `tests/vectors/*.json` bunu doğrular.
5. **Sayılar ve zaman:**
   - Bütün oyun sayıları `private.cfg()` içindedir. Kodun içine sayı gömülmez.
   - Zaman için `private.now()` kullanılır; testler bu sayede zamanı ileri alabilir.
6. **Hatalar ve kilitler:**
   - Hatalar `raise exception '<KOD>' using errcode = 'P0001'` biçimindedir. Yeni bir kod
     eklenince Türkçe metni `web/js/ui/messages.js` içine yazılır.
   - Kilitler her zaman oda → tur sırasıyla alınır.
7. **Göçler:**
   - Yayınlanmış bir göç dosyası değiştirilmez; düzeltme yeni bir göçle yapılır.
   - Göç numarası planda verilen numaradır. Numara verilmemişse kullanılan en büyük
     numaranın bir fazlası alınır.
8. **Canlı veritabanı:**
   - Göçleri canlı Supabase projesine yalnızca kullanıcı açıkça isterse uygula.
   - Canlı veritabanında veri silme ve tablo düşürme yapılmaz.
   - Kullanıcının Tokyo'daki diğer Supabase projesine (`xstmadrbpbomkuiopxmu`) hiçbir
     şekilde dokunulmaz.
9. **Çocuk güvenliği:**
   - Serbest sohbet eklenmez.
   - Çocuktan e-posta, telefon, gerçek ad ya da konum alınmaz.
   - Bildirim izni yalnızca bir düğmeye basılınca istenir.
   - Hareket "hareketi azalt" ayarına uyar. Renkler yüksek kontrast seçeneğiyle çalışır.

## Nasıl çalışılır

- **Önce test:** Önce başarısız olan testi yaz, başarısız olduğunu gör, sonra kodu yaz.
  Hata düzeltmesine de önce hatayı gösteren bir test eklenir.
- **En küçük değişiklik:** İsteneni tam yapan en küçük değişikliği yap. Var olan
  yardımcıları kullan. Yeni bağımlılık ekleme; tarayıcı tarafı yalnızca esm.sh'deki
  `supabase-js@2.49.4` modülünü kullanır.
- **Plan uygulama:** Plan tasarım belgesine dayanır. İkisi çelişirse tasarım belgesi geçerlidir.
  - Planlar `docs/superpowers/plans/` içindedir. Şu anki plan
    `2026-12-10-cember-defteri.md`, dayandığı tasarım belgesi
    `docs/superpowers/specs/2026-12-10-cember-defteri-design.md`.
  - Planın başında `superpowers:` diye başlayan beceriler adı geçer. Bu beceriler sende
    yoksa adımları plandaki sırayla kendin uygula.
  - Planda yazmayan bir karar verdiysen, bunu commit mesajına ve iş birleştirme isteğinin
    (PR) açıklamasına "Karar:" diye yaz.

## Birden çok ajanla çalışma

Bu depoda Claude Code, Codex ve Gemini aynı anda çalışabilir. Birbirinin işini bozmamak için:

- **Dal:** Her görev kendi dalında yapılır, örneğin `gorev-04-kartlar`. `main`'e doğrudan
  push yapılmaz.
- **Kim ne yapıyor:**
  - Açık PR'lar ve uzak dallar, kimin ne üzerinde çalıştığını gösterir. Bir göreve
    başlamadan önce `git fetch` yap ve o görevin dalı ya da PR'ı var mı bak.
  - Varsa o göreve başlama.
  - Bir göreve başlar başlamaz dalı push et ve taslak PR aç; diğer ajanlar böylece görür.
- **Sıra:**
  - Plan görevlerinin "Tüketir" satırları, hangi görevin hangisini beklediğini gösterir.
    Beklediği görev `main`'e girmeden bir göreve başlama.
  - Veritabanı görevleri (göçler) sırayla yapılır, aynı anda yalnızca biri.
- **PR:**
  - PR başlığı `Görev N: <kısa ad>` biçimindedir.
  - Açıklamada şunlar bulunur: hangi testleri çalıştırdığın ve sonuçları, verdiğin kararlar,
    hangi ajanın yazdığı.
- **İnceleme:** PR'ı, onu yazan ajan değil başka bir ajan inceler. İnceleme, tasarım
  belgesiyle karşılaştırarak yapılır.
- **Birleştirme:** PR'ı `main`'e kullanıcı birleştirir.
- **Güncel kalma:** Uzun süren bir dalda çalışırken `main`'i düzenli olarak dalına al.
  Çakışmada başka bir ajanın değişikliğini silme; anlamadığın bir çakışmayı kullanıcıya sor.
