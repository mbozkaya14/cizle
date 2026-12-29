# Güvenlik notları

## Supabase güvenlik denetçisi: bilinçli olarak kabul edilen uyarılar

- **RLS açık, politika yok** (`rls_enabled_no_policy`, 16 tablo): Bilinçli bir tercih.
  İstemci rollerinin (`anon`, `authenticated`) tablolar üzerinde hiçbir yetkisi yok.
  Bütün okuma ve yazma `public` şemadaki `SECURITY DEFINER` fonksiyonlarla yapılıyor
  ve bu fonksiyonlar oyuncunun hangi odada olduğunu kendileri kontrol ediyor.
- **Giriş yapmış kullanıcılar SECURITY DEFINER fonksiyon çalıştırabiliyor**
  (`authenticated_security_definer_function_executable`): Bu fonksiyonlar oyunun
  API'sidir (`create_room`, `submit_guess`, `tick` …). Her biri çağıranı `auth.uid()`
  ile doğrular.
- `private` şemasında `authenticated` rolünün yalnızca `USAGE` yetkisi ve tek bir
  fonksiyonu (`private.can_use_topic`) çalıştırma yetkisi var. Bu, `realtime.messages`
  üzerindeki kanal kuralının çalışması için gerekli.

- `get_circle_preview` giriş yapmadan da çağrılabilir. Yalnızca geçerli bir davet jetonuyla
  çalışır ve yalnızca çemberin adını ve emojisini döner.
- Çember kanalında (`circle:<id>`) üyeler yalnızca dinler. İstemciden yayın kapalı, çünkü
  serbest mesajlaşmanın yolunu açardı.

## Gizli bilgiler

- Gizli kelime yalnızca `private.turn_secrets` tablosunda durur. İstemciye yalnızca
  çizene (çizim ve gösterim aşamasında) ya da tur bittikten sonra herkese gönderilir.
- Başkalarının tahmin metni hiçbir istemciye gönderilmez, yalnızca renk desenleri gider.
- `web/js/config.js` içindeki anahtar *publishable* anahtardır ve herkese açık olabilir.

## Cihaz bağlama kodu

- Kod 6 haneli, 10 dakika geçerli ve tek kullanımlık. Yanlış deneme sınırı (10 dakikada 5)
  cihaz başına, yani anonim oturum başına sayılır. Yeni anonim oturum açarak sınırı sıfırlamayı
  Supabase'in IP başına anonim giriş sınırı yavaşlatır; bu ayar yükseltilmemeli.

## Sözlüğün yüklenmesi

Doğrulama sözlüğü (`data/dictionary.txt`) Supabase'e, sunucunun `http` uzantısıyla bu depodan
çekilerek yüklenir: `supabase/seed/load_dictionary_from_github.sql`. Bu uzantı `extensions`
şemasındadır ve istemci rolleri çağıramaz.
