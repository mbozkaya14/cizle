# Çizle

Çiz, harf harf tahmin et. Bir grubun kendi arasında oynaması için yapılmış, çok oyunculu
bir kelime oyunu: Gartic'teki gibi biri çizer, diğerleri tahmin eder; her tahminden sonra
harfler Wordle'daki gibi renklenir.

## Nasıl oynanır

1. Biri **Oda aç**'a basar ve 5 karakterlik oda kodunu diğerlerine söyler.
2. Diğerleri **Odaya katıl**'a basar, kodu ve takma adını yazar. Hesap gerekmez.
3. Oda sahibi ayarları seçer (tur süresi, hedef puan, kategoriler) ve **Oyunu başlat**'a basar.
4. Sırası gelen, üç kelimeden birini seçer (kolay, orta, zor) ve çizer.
5. Diğerleri kelimenin kaç harfli olduğunu görür ve tahmin eder. Her tahminden sonra:
   - **yeşil**: harf doğru yerde,
   - **sarı**: harf kelimede var ama başka yerde,
   - **gri**: harf kelimede yok.
6. Herkesin bir turda 6 hakkı var. Sürenin yarısında bir harf kendiliğinden açılır
   (6–7 harfli kelimelerde dörtte üçünde bir harf daha).
7. Biri hedef puana (varsayılan 120) ulaşınca raunt biter ve sıralama tablosu açılır.

Başkalarının tahmin ettiği harfleri göremezsin, yalnızca renk desenlerini görürsün.

### Puanlar

| Ne oldu | Puan |
|---|---|
| Kelimeyi 1. / 2. / 3. / 4. / 5. / 6. denemede bulmak | 10 / 8 / 6 / 5 / 4 / 3 |
| Sürenin ilk üçte birinde bulmak | +2 |
| Sürenin ikinci üçte birinde bulmak | +1 |
| Çizen: kelimeyi bulan her oyuncu için | +2 (turda en fazla 10) |
| Kendi eklediğin kelime çıktıysa (izlersin): bulan her oyuncu için | +1 |

### Kendi kelimelerimiz

Lobideki **Kelimelerim** bölümünden odaya kelime eklenebilir (4–7 harf). Eklediğin kelimeleri
yalnızca sen görürsün. Senin kelimen çıkarsa o tur tahmin etmez, izlersin.

### Ayarlar

- **Ses**: üst köşedeki düğmeyle kapatılabilir.
- **Yüksek kontrast**: yeşil ve sarı yerine turuncu ve mavi kullanılır.
- Bilgisayarın "hareketi azalt" ayarı açıksa animasyonlar kapanır.

## Yönetici için

### Yapı

- `web/`: derleme gerektirmeyen statik site (HTML, CSS, JavaScript modülleri). GitHub Pages'te yayınlanır.
- `supabase/migrations/`: veritabanı. Oyunun bütün kuralları buradaki fonksiyonlardadır.
- `data/`: kelime sözlüğü ve çizim havuzu; `scripts/`: bunları üreten betikler.
- `tests/`: JavaScript (`npm test`), veritabanı (`bash scripts/run-sql-tests.sh`) ve tarayıcı testleri.
- `docs/`: tasarım belgesi, uygulama planı, güvenlik notları.

### Supabase

- Proje: `cizle` (Frankfurt). Bağlantı bilgisi `web/js/config.js` içinde; bu anahtar herkese açık olabilir.
- **Anonim giriş açık olmalı**: Authentication → Sign In / Providers → "Allow anonymous sign-ins".
- Göçler `supabase/migrations/` sırasıyla uygulanır. Kelimeler `supabase/seed/` içinden yüklenir.
- Ücretsiz projeler bir hafta kullanılmazsa duraklatılır. `keepalive` iş akışı bunu önlemek için
  3 günde bir hafif bir istek gönderir. Proje yine de duraklarsa Supabase panelinden
  **Restore** ile geri açılır; oyuncular o sırada "Sunucu şu an uyuyor" mesajı görür.

### Kelime listesini güncellemek

```bash
# Zemberek sözlüğü (Apache-2.0) ile doğrulama sözlüğünü yeniden üret
git clone --depth 1 --filter=blob:none --sparse https://github.com/ahmetaa/zemberek-nlp /tmp/z
git -C /tmp/z sparse-checkout set morphology/src/main/resources/tr
node scripts/build-dictionary.mjs /tmp/z/morphology/src/main/resources/tr data/dictionary.txt
# Çizim havuzunu scripts/pool-source.txt dosyasından üret ve doğrula
node scripts/validate-pool.mjs build && node scripts/validate-pool.mjs
node scripts/build-seed.mjs
npm test
```

## Lisans

Kod MIT lisanslıdır (bkz. `LICENSE`). Doğrulama sözlüğü Zemberek-NLP'den türetilmiştir
(Apache License 2.0, bkz. `NOTICE` ve `data/NOTICE-zemberek.txt`).
