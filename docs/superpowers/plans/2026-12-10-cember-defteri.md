# Çember Defteri Uygulama Planı

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Hedef:** Çizle'ye kalıcı çemberleri, zaman içinde süren çizim kartlarını, çembere özel defteri ve aylık albümü, hesapsız çocuk kimliğini (cihaz bağlama kodu ve "Kim oynuyor?" ekranı), e-postayla giriş yapan ebeveyn gözünü, bildirimleri ve telefona eklenebilir web uygulamasını (PWA) eklemek.

**Mimari:** Mevcut model korunuyor. Bütün kurallar Postgres'teki `SECURITY DEFINER` fonksiyonlarda, istemci tablolara hiç dokunmuyor. Çocuk işlemlerinde, işlemi yapan kişi `p_profile_id` parametresiyle belirtiliyor ve sunucu bu profilin çağıran cihaza (`auth.uid()`) bağlı olduğunu doğruluyor. Ebeveyn işlemleri e-postayla giriş yapmış (anonim olmayan) oturumla yapılıyor. Bildirimler veritabanındaki bir kuyruğa yazılıyor; bu kuyruğu bir Supabase Edge Function işliyor ve Web Push ile gönderiyor.

**Teknoloji:** Mevcut yapı: derleme adımı yok, ES modülleri, `supabase-js@2.49.4` (esm.sh), Postgres, `node --test`, yerel Postgres 16 ile SQL testleri, Playwright. Yeni eklenenler: Supabase Auth e-posta OTP, Supabase Edge Function (Deno, `npm:web-push`), service worker, `pg_net`.

**Tasarım belgesi:** `docs/superpowers/specs/2026-12-10-cember-defteri-design.md`. Bu plan o belgeye dayanıyor; uygulayan önce belgeyi okur. Mevcut oyunun tasarımı: `docs/superpowers/specs/2026-12-01-cizle-design.md`.

## Genel Kısıtlar

- Önceki planın bütün genel kısıtları geçerli: Türkçe arayüz, açık `tr-TR` harf eşlemesi, sayılar yalnızca `private.cfg()` içinde, `set search_path = ''`, `private.now()`, hata kodları `raise exception '<KOD>'`, istemcinin tablolara hiçbir yetkisi yok.
- **Yeni `cfg` anahtarları** (değerler aynen kullanılmalı):
  - `circle_max_members: 12`, `profile_max_circles: 10`, `device_max_profiles: 6`, `circle_name_max: 24`
  - `invite_hours: 24`, `guardian_invite_hours: 24`, `circle_max_guardians: 2`
  - `link_code_minutes: 10`, `link_code_max_failures: 5`, `link_code_failure_window_minutes: 10`
  - `owner_fallback_days: 7`
  - `card_draw_seconds: 90`, `card_upload_grace_seconds: 15`, `card_open_hours: 48`, `card_max_bytes: 204800`
  - `card_hint_after_wrong: [3, 5]` (ikinci ipucu yalnızca 6–7 harfli kelimelerde)
  - `circle_expiry_months: 12`, `circle_expiry_warning_days: 30`
  - `quiet_start: '21:30'`, `quiet_end: '08:00'`, `quiet_tz: 'Europe/Istanbul'`
- **Kartlarda hız bonusu yok.** Puanlar: tahmin eden `attempt_points`, çizen `drawer_per_solver` (en fazla `drawer_cap`), izleyici `watcher_per_solver`. Bunlar mevcut değerler.
- **Bir profilin bir çemberde aynı anda en fazla 1 açık kartı olabilir.** Açık sayılan durumlar: `choosing`, `drawing`, `open`.
- **Gizli kelime hiçbir yerde sızmaz:** kart `closed` olmadan çizen dışında kimseye gitmez. Bildirim metinlerine, Realtime yayınlarına ve önizlemelere de girmez.
- Çocuktan e-posta, telefon, gerçek ad ya da konum alınmaz. Profilde yalnızca takma ad ve renk var.
- Hiçbir yerde serbest sohbet yok. Kullanıcının yazabildiği metinler: takma ad, çember adı, özel kelime.
- Davet bağlantısı onaysız kişiye üye listesini göstermez. Çember önizlemesinde yalnızca çemberin adı ve emojisi görünür.
- **Albüm kuralı:** Başlıklar mümkünse farklı kişilere gider. Kimse "sonuncu" olarak gösterilmez. "Puan şampiyonu" yalnızca `source = 'async'` kartların puanlarıyla hesaplanır.
- **Canlı çember odası en fazla 8 kişi** (`max_players`). İzleyici modu yok.
- URL'deki `?profil=` parametresi bir *cihaz oturumu ad alanı* olarak kalır (testler kullanıyor). Bu, yeni "profil" kavramından ayrı bir şey.
- Ebeveyn istemcisi ayrı bir depolama anahtarı kullanır: `cizle-ebeveyn`. Çocuğun oturumunu kapatmaz.

## İnceleme Odağı

1. **Çizim yüklenirken bağlantı kopması:** Çocuk 90 saniye çizdi, "Gönder"e bastı, internet gitti. Çizim kaybolmamalı. Taslak cihazda saklanmalı, süre payı içinde tekrar denenebilmeli. Test: Görev 10'da `draft store survives reload and is cleared after upload`.
2. **Sessiz saat sınırları ve saat dilimi:** Bildirim sınırlarda doğru saatte gitmeli: 21:29 hemen, 21:30 sabaha, 07:59 sabaha, 08:00 hemen. Cihazın saat dilimi değil, `Europe/Istanbul` esas alınmalı. Test: Görev 8'de `quiet_hours_boundaries`.
3. **Ortak cihazda başka bir profil adına işlem:** Bir istemci, kendi cihazına bağlı olmayan bir `p_profile_id` gönderirse `NOT_YOUR_PROFILE` hatası almalı. Bu, her çocuk fonksiyonu için geçerli. Test: Görev 1'de `acting_profile_rejects_foreign_profile`, Görev 3'te `every_child_rpc_checks_profile`.
4. **Açık kart varken üye ayrılırsa ya da çıkarılırsa:** Kart beklemede kalmamalı; ayrılan kişi kapanma koşulundan düşmeli. Test: Görev 4'te `card_closes_when_remaining_eligible_done_after_member_leaves`.
5. **Süresi dolmuş ya da kullanılmış davet:** Süresi dolmuş, iptal edilmiş ya da bir kez kullanılmış ebeveyn daveti `INVITE_INVALID` hatası vermeli. Test: Görev 2'de `expired_or_revoked_invite_invalid`, Görev 7'de `guardian_invite_single_use`.

---

## Dosya Yapısı (yeni ve değişen)

```
supabase/migrations/
  0009_profiles.sql        profiller, cihaz bağları, bağlama kodları, acting_profile
  0010_circles.sql         çemberler, üyelik, davet, istekler (katılma/kurtarma), onay yetkisi
  0011_cards.sql           kartlar, çizgi kaydı, tahmin, ipucu, kapanma, gizleme/silme, çember kelimeleri
  0012_defter.sql          defter listesi, toplu çizgi okuma, albüm
  0013_guardians.sql       ebeveyn daveti, onay, ebeveyn fonksiyonları
  0014_live_link.sql       çemberden canlı oda, canlı turun deftere kaydı
  0015_notifications.sql   push abonelikleri, bildirim kuyruğu, sessiz saatler, kuyruk talebi
  0016_cron_cards.sql      süresi dolan kartlar, terk edilen çizimler, çember silme uyarısı/silme, push tetikleme
supabase/functions/push-dispatch/
  index.ts                 Edge Function: kuyruğu al, Web Push gönder
  format.js                saf fonksiyon: bildirim metinleri ve özet (node ile test edilir)
web/
  manifest.webmanifest, sw.js, icons/ (192, 512, maskable-512, apple-touch-180)
  js/lib/recording.js      zaman damgalı çizgi kaydı: encode/decode/boyut
  js/lib/replay.js         oynatma: süre, belli bir andaki çizgiler
  js/lib/draft-store.js    yüklenmemiş çizim taslağı (localStorage)
  js/lib/month.js          'YYYY-MM' yardımcıları (Türkçe ay adları)
  js/net/api.js            (değişir) rpc() dışa aktarılır
  js/net/api-circle.js     çember/kart/defter/profil RPC sarmalayıcıları
  js/net/guardian-client.js ayrı oturumlu ikinci Supabase istemcisi + ebeveyn RPC'leri
  js/net/push.js           izin isteme, abone olma, aboneliği sunucuya kaydetme
  js/state/session.js      cihazdaki profiller ve seçili profil
  js/ui/router.js          (değişir) yeni rotalar
  js/ui/profiles.js        "Kim oynuyor?"
  js/ui/circles.js         Çemberlerim
  js/ui/circle.js          Çember sayfası (bekleyen kartlar, Çiz, Canlı oyun, üyeler, istekler, ayarlar)
  js/ui/join.js            #/katil/<jeton>: önizleme, katıl, kurtarma
  js/ui/link-device.js     #/cihaz: kod göster / kod gir
  js/ui/card-draw.js       kart çizme (90 sn)
  js/ui/card-play.js       oynatma + tahmin
  js/ui/defter.js          ay ızgarası + kart ayrıntısı
  js/ui/album.js           albüm sayfası + görüntü indirme
  js/ui/guardian.js        #/ebeveyn: OTP girişi, çemberler, işlemler
  js/ui/install.js         ana ekrana ekleme rehberi + bildirim izni düğmesi
  js/ui/privacy.js         #/gizlilik: aydınlatma metni
tests/
  recording.test.mjs replay.test.mjs draft-store.test.mjs month.test.mjs push-format.test.mjs
  sql/profiles.test.sql circles.test.sql cards.test.sql defter.test.sql guardians.test.sql
  sql/live-link.test.sql notifications.test.sql cron-cards.test.sql
  e2e/test_cember_views.py  (önizleme sayfasıyla)
  e2e/test_cember_live.py   (canlı, CIZLE_LIVE=1)
```

---

### Task 1: Profiller, cihaz bağları ve cihaz bağlama kodu

**Dosyalar:**
- Oluştur: `supabase/migrations/0009_profiles.sql`, `tests/sql/profiles.test.sql`
- Değiştir: `tests/sql/stubs.sql` (`auth.jwt()` eklenir), `tests/sql/helpers.sql` (`test.as_adult` eklenir), `supabase/migrations/0001_schema.sql`'e dokunmadan, yeni anahtarlar `0009` içinde `private.cfg()` yeniden tanımlanarak eklenir (eski anahtarların hepsi korunur).

**Arayüzler:**
- **Taklitler ve yardımcılar:**
  - `auth.jwt() returns jsonb`: `request.jwt.claims` ayarını döner.
  - `test.as_user(uuid)` artık `is_anonymous: true` de koyar.
  - `test.as_adult(uuid, email text)`: `is_anonymous: false` ve `email` koyar.
- **Tablolar:**
  - `public.profiles(id, nickname, color, created_at, last_seen_at)`
  - `public.profile_devices(profile_id, user_id, created_at, pk(profile_id, user_id))`
  - `private.link_codes(code text pk, profile_id, created_by uuid, expires_at, used_at)`
  - `private.link_failures(user_id, at)`
- **İç yardımcı:** `private.child_uid() returns uuid`: Oturum anonim değilse (ebeveyn girişi) `CHILD_SESSION_REQUIRED` hatası verir. Bütün çocuk işlemleri `private.uid()` yerine bunu kullanır.
- **İç yardımcı:** `private.acting_profile(p_profile_id uuid) returns public.profiles`. Profil çağıranın cihazına bağlı değilse `NOT_YOUR_PROFILE` hatası verir. Ayrıca `last_seen_at` alanını günceller.
- **RPC'ler** (`authenticated`):
  - `create_profile(p_nickname text, p_color text) returns jsonb {profile_id}`: profili oluşturup bu cihaza bağlar. Cihazda zaten 6 profil varsa `DEVICE_PROFILE_LIMIT`.
  - `list_my_profiles() returns jsonb [{id, nickname, color}]`
  - `forget_profile_on_device(p_profile_id) returns void`: yalnızca bu cihazla bağı siler, profili silmez. Bu cihazın o profil için ürettiği bekleyen kodlar da iptal olur.
  - `create_link_code(p_profile_id) returns jsonb {code, expires_at}`: 6 haneli rakam dizisi, 10 dakika geçerli. Yeni kod üretilince o profilin önceki kodları geçersiz olur.
  - `redeem_link_code(p_code text) returns jsonb {status: 'ok', profile_id}`: Yanlış kod hata fırlatmaz, `{status: 'invalid', reason: 'LINK_CODE_INVALID'}` döner (hata fırlatmak `link_failures` kaydını da geri alırdı). Hatalar `TOO_MANY_ATTEMPTS`, `DEVICE_PROFILE_LIMIT`. Her başarısız deneme `link_failures` tablosuna yazılır. Kod zaten bu cihazdaki bir profile aitse hata vermez, profil kimliğini döner.

- [x] **Adım 1: Testleri yaz** (`profiles.test.sql`):
  - `create_profile_links_device`
  - `list_my_profiles_only_this_device`
  - `acting_profile_rejects_foreign_profile`: B cihazından A'nın profil kimliğiyle çağrı → `NOT_YOUR_PROFILE`
  - `device_profile_limit_6`
  - `link_code_six_digits_and_10_minutes`
  - `redeem_links_second_device_to_same_profile`
  - `link_code_single_use`
  - `link_code_expires`: 10 dk + 1 sn sonra `LINK_CODE_INVALID`
  - `new_code_invalidates_previous`
  - `five_failures_then_too_many_attempts`: 6. deneme doğru kodla bile `TOO_MANY_ATTEMPTS` verir; 10 dk sonra yeniden çalışır.
  - `forget_profile_keeps_profile_for_other_devices`
- [x] **Adım 2: Çalıştır, başarısız olduğunu gör:** `bash scripts/run-sql-tests.sh tests/sql/profiles.test.sql` → FAIL
- [x] **Adım 3: `0009_profiles.sql`'i yaz.** Kod, kriptografik olarak güvenli bir rastgelelikle üretilir: `gen_random_bytes(4)` ile mod 1.000.000, başına sıfır eklenerek 6 haneye tamamlanır. Kod çakışırsa yeniden üretilir.
- [x] **Adım 4: Bütün SQL testlerini çalıştır** → `ALL SQL TESTS PASSED`. Eski testlerin de geçtiğini gör: `cfg` yeniden tanımlandı.
- [x] **Adım 5: Commit** `feat: profiller ve cihaz bağlama kodu`

---

### Task 2: Çemberler, davet, katılma ve kurtarma istekleri

**Dosyalar:**
- Oluştur: `supabase/migrations/0010_circles.sql`, `tests/sql/circles.test.sql`

**Arayüzler:**
- Tüketir: `private.acting_profile`, `private.err`, `private.now`, `private.cfg`, `private.nick_key`, `private.check_color`, `private.clean_nickname`.
- **Tablolar:**
  - `public.circles(id, name, emoji, owner_profile_id, invite_token text unique null, invite_expires_at, created_at, last_activity_at, version bigint)`
  - `public.circle_members(circle_id, profile_id, joined_at, left_at, pk(circle_id, profile_id))`
  - `public.circle_requests(id, circle_id, kind text check (kind in ('join','recovery')), profile_id null, nickname text null, requester_user_id uuid, matched_profile_id null, status text check (status in ('pending','approved','rejected')), created_at, decided_at)`
- **İç yardımcılar:**
  - `private.is_member(p_circle_id, p_profile_id) returns boolean`: `left_at` boş olan üyelik.
  - `private.approver_ids(p_circle_id) returns setof uuid` (profil kimlikleri): Kurucu `owner_fallback_days` (7 gün) içinde görülmüşse yalnızca kurucu. Görülmemişse kurucu **ve** bu süre içinde görülmüş üyeler arasında `joined_at` en eski olan.
  - `private.end_membership(p_circle_id, p_profile_id)`: Üyeliği bitirir, gerekirse sahipliği devreder. Çağıran çemberi kilitlemiş olmalı. Görev 4 ve 7 de bunu kullanır.
  - `private.circle_bump(p_circle_id)`: `version` artırılır, `realtime.send` ile `circle:<id>` kanalına `state_changed` gönderilir.
- **RPC'ler:**
  - `create_circle(p_profile_id, p_name, p_emoji) returns jsonb {circle_id, invite_token, invite_expires_at}`. Hatalar `INVALID_NAME` (1–24 karakter, kırpılarak), `INVALID_EMOJI`, `PROFILE_CIRCLE_LIMIT`.
  - `get_circle_preview(p_token) returns jsonb {name, emoji}`: `anon` rolüne de açık. Geçersizse `INVITE_INVALID`. Üye bilgisi **içermez**.
  - `request_join(p_token, p_profile_id) returns jsonb {request_id, status, circle_id}`: Zaten üyeyse `{status: 'member', circle_id}` döner. `circle_id`, Görev 10'daki onay beklemesi için gerekli. Hatalar `CIRCLE_FULL`, `PROFILE_CIRCLE_LIMIT`.
  - `request_recovery(p_token, p_nickname) returns jsonb {request_id, circle_id}`: profilsiz cihaz çağırabilir. `matched_profile_id`, takma adın `nick_key` ile üyeler arasında eşleştirilmesiyle doldurulur; eşleşmezse ya da aynı adda birden çok üye varsa boş kalır.
  - `list_requests(p_profile_id, p_circle_id) returns jsonb [{id, kind, nickname, matched: boolean, created_at}]`: Yalnızca onay yetkisi olanlar çağırabilir, değilse `NOT_APPROVER`.
  - `decide_request(p_profile_id, p_request_id, p_approve boolean) returns void`:
    - Onaylanan katılma: üyelik oluşur.
    - Onaylanan kurtarma: `requester_user_id` cihazı `matched_profile_id` profiline bağlanır. Eşleşme yoksa `NO_MATCH`. Cihaz profil sınırı da kontrol edilir.
  - `renew_invite(p_profile_id, p_circle_id) returns jsonb {invite_token, invite_expires_at}` ve `revoke_invite(p_profile_id, p_circle_id) returns void`: yalnızca kurucu.
  - `transfer_circle_owner(p_profile_id, p_circle_id, p_new_owner_profile_id) returns void`
  - `remove_member(p_profile_id, p_circle_id, p_member_profile_id) returns void`: yalnızca kurucu çağırabilir, kendini çıkaramaz.
  - `leave_circle(p_profile_id, p_circle_id) returns void`: Ayrılan kurucuysa sahiplik en eski etkin üyeye geçer. Kimse kalmamışsa çember silinmez, sahipsiz kalır ve daveti kapanır.
  - `list_my_circles(p_profile_id) returns jsonb [{id, name, emoji, is_owner, member_count, pending_requests, open_cards_to_play}]`. `open_cards_to_play` değeri Görev 4'te doldurulur; bu görevde 0 döner.
  - `get_circle_state(p_profile_id, p_circle_id) returns jsonb {version, circle: {id, name, emoji, owner_profile_id, invite_token: <yalnızca kurucuya>, invite_expires_at}, members: [{profile_id, nickname, color, is_me, is_owner}], can_approve: boolean, pending_request_count}`. Görev 4 bunu `cards`, Görev 7 de `guardians` alanıyla genişletir.
  - Realtime: `private.can_use_topic` genişletilir ve `circle:<uuid>` konularını da kabul eder. Koşul: çağıranın cihazındaki profillerden biri o çembere üye olmalı. Üyeler çember kanalını yalnızca dinler, yayın yapamaz.

- [x] **Adım 1: Testleri yaz:**
  - `create_circle_owner_is_member`
  - `preview_shows_only_name_and_emoji`: Dönen JSON'un anahtarları tam olarak `name` ve `emoji`.
  - `expired_or_revoked_invite_invalid`: 24 saat + 1 sn sonra ve iptal edildikten sonra `INVITE_INVALID`.
  - `join_request_pending_until_approved`: Onay öncesinde `get_circle_state` → `NOT_IN_CIRCLE`.
  - `owner_approves_join`
  - `non_approver_cannot_list_requests`
  - `circle_full_at_12`
  - `profile_circle_limit_10`
  - `recovery_typed_nickname_matches_case_insensitive`: "deniz" ile "Deniz" eşleşir.
  - `recovery_without_match_flags_no_match`
  - `approved_recovery_links_new_device`
  - `owner_fallback_after_7_days`: Kurucu 7 gün + 1 dk görülmezse en eski üye onaylayabilir; kurucu dönünce yetki ondan düşer.
  - `leave_by_owner_transfers_ownership`
  - `remove_member_by_owner_only`
  - `circle_topic_member_only`
- [x] **Adım 2–4:** Başarısız olduğunu gör, yaz, bütün SQL testlerinin geçtiğini gör.
- [x] **Adım 5: Commit** `feat: çemberler, davet ve istekler`

---

### Task 3: Profil denetiminin her yerde zorunlu olması

**Dosyalar:**
- Oluştur: `tests/sql/profile-guard.test.sql`

**Arayüzler:**
- Üretir: Bir kural testi. `pg_proc` taranır: `public` şemasındaki ve `p_profile_id` parametresi alan **her** fonksiyonun kaynağında `private.acting_profile(p_profile_id)` çağrısı bulunmalı. Bu, sonraki görevlerde eklenen fonksiyonları da kapsar.

- [x] **Adım 1: Testi yaz:** `every_child_rpc_checks_profile`. `p_profile_id` alıp gövdesinde `acting_profile(p_profile_id)` geçmeyen fonksiyonların adları listelenir; liste boş olmalı.
- [x] **Adım 2: Çalıştır.** Görev 1 ve 2'nin fonksiyonları doğruysa test geçer. Bilerek kontrolü olmayan geçici bir fonksiyon eklenerek testin **başarısız olduğu bir kez görülür**, sonra o fonksiyon silinir.
- [x] **Adım 3: Commit** `test: profil denetimi kuralı`

---

### Task 4: Kartlar: çizim, tahmin, ipucu, kapanma

**Dosyalar:**
- Oluştur: `supabase/migrations/0011_cards.sql`, `tests/sql/cards.test.sql`

**Arayüzler:**
- Tüketir: Görev 2'nin üyelik ve bump fonksiyonları; mevcut `private.evaluate_guess`, `private.normalize_word`, `private.pick_options` mantığı (aşağıda).
- **Tablolar:**
  - `public.cards(id, circle_id, drawer_profile_id, watcher_profile_id, source text check (source in ('async','live')), status text check (status in ('choosing','drawing','open','closed','hidden')), word_length, created_at, draw_deadline, opened_at, closes_at, closed_at, solved_count, drawer_points, hidden_by uuid null)`
  - `private.card_secrets(card_id pk, word, options jsonb, hint_positions int[])`
  - `private.card_strokes(card_id pk, data jsonb, bytes int)`
  - `public.card_guesses(card_id, profile_id, attempt, guess, pattern, solved, points, created_at, unique(card_id, profile_id, attempt), unique(card_id, profile_id, guess))`
  - `public.card_eligible(card_id, profile_id, withdrawn_at, pk)`
  - `private.circle_words(circle_id, word, added_by, pk(circle_id, word))`
- **Kelime seçenekleri:** `private.pick_options_for(p_circle_id uuid, p_drawer_profile uuid) returns jsonb`. Mevcut `pick_options` kurallarının aynısı: kolay/orta/zor, son 500 kullanım hariç, en fazla 1 özel kelime, özel kelime kolay seçeneğin yerine geçmez, sahibi tek tahmin eden olacaksa sunulmaz. Farklar: kaynak `circle_words`, kullanılmışlık `cards` + `card_secrets`. Çemberin kategori ayarı yok, bütün kategoriler kullanılır.
- **RPC'ler:**
  - `start_card(p_profile_id, p_circle_id) returns jsonb {card_id, options: [{word, difficulty}]}`. Hata: `OPEN_CARD_EXISTS`.
  - `choose_card_word(p_profile_id, p_card_id, p_index) returns jsonb {word, draw_deadline}`. `draw_deadline = now + card_draw_seconds`. Kelime özel kelimeyse ve sahibi çizen değilse, hâlâ var olan profil `watcher_profile_id` olur. Üyeliği bitmiş olsa da bu rol korunur; yeniden katılırsa kendi kelimesini tahmin edemez. Silinmiş profil izleyici olarak bağlanmaz.
  - `submit_card_drawing(p_profile_id, p_card_id, p_recording jsonb) returns jsonb {status, closes_at}`:
    - İlk gönderim `open` (uygun tahminci yoksa `closed`) döner. Yanıt kaybolduysa aynı çizen aynı kaydı tekrar gönderdiğinde, yükleme payı geçmiş olsa bile mevcut durum (`open`, `closed` veya `hidden`) ve kapanış tarihi döner. Kayıt, uygunluk listesi ve çember sürümü değişmez. Farklı kayıtla üzerine yazma reddedilir.
    - Hatalar: `DRAWING_TOO_LARGE` (doğrulanmış v1 kaydın boşluksuz UTF-8 JSON boyutu `card_max_bytes` değerini aşıyorsa; Görev 6'nın `JSON.stringify` hesabıyla aynı), `DRAW_TIME_OVER` (`now > draw_deadline + card_upload_grace_seconds`), `WRONG_STATUS`, `INVALID_RECORDING` (Görev 6'daki v1 biçimi dışındaki alanlar, geçersiz renk/araç/kalınlık, tam sayı olmayan süre veya koordinatlar, eksik üçlüler, sınır dışı koordinat ve zamanlar reddedilir; süre en fazla 90.000 ms).
    - `card_eligible`, o anda etkin olan üyelerden oluşur; çizen ve izleyici hariç.
  - `add_circle_word(p_profile_id, p_circle_id, p_word) returns jsonb {word}` ve `remove_circle_word(p_profile_id, p_circle_id, p_word) returns void`. Kurallar odalardakiyle aynı.
  - `get_card(p_profile_id, p_card_id) returns jsonb`:
    ```
    { id, circle_id, status, source, drawer_profile_id, watcher_profile_id, word_length, opened_at, closes_at,
      word: <yalnızca closed ya da çizen>, recording: <open/closed/hidden(yalnızca kurucu ve çizen)>,
      options: <yalnızca choosing ve çizen: [{word, difficulty}]>,
      draw_deadline, upload_deadline: <yalnızca drawing ve çizen>,
      me: { guesses: [{guess, pattern}], attempts_left, solved, hints: [{i, ch}], is_eligible },
      patterns: { "<profile_id>": ["GYB..", ...] },
      results: <yalnızca closed: [{profile_id, solved, attempts, points}]> }
    ```
    `me.is_eligible` oynama izni değil, yalnızca kapanma koşuluna dahil olmayı belirtir. Sonradan gelen etkin üyeler de oynayabilir. `solved_count`, `drawer_points` ve `watcher_points` kart puanlarını taşır.
    **İpuçları kişiye özeldir:** tahmin edenin yanlış deneme sayısı 3 olduysa `hint_positions[1]` açılır; 5 olduysa ve kelime 6 harf ya da daha uzunsa `hint_positions[2]` de açılır.
  - `submit_card_guess(p_profile_id, p_card_id, p_guess) returns jsonb`. Dönüş biçimi odadaki `submit_guess` ile aynı, ek olarak `hints` alanı var. Hız bonusu yok. `private.acting_profile(p_profile_id)` denetiminden sonra kartın çemberinde `private.is_member(circle_id, p_profile_id)` ile etkin üyelik doğrulanır; üye olmayan, onay bekleyen veya ayrılmış profil `NOT_IN_CIRCLE` alır (tahmin, puan, kart durumu ve çember sürümü değişmez). Kart açıldıktan sonra onaylanıp etkin üye olan profil, kart açıkken normal tahmin kurallarıyla oynayabilir; ancak `card_eligible` listesine eklenmez. Yalnızca kart açıldığındaki `card_eligible` üyelerinden üyeliği kesintisiz sürenler kapanma koşuluna sayılır.
  - `private.close_card(p_card_id)`: `status = 'closed'`, `closed_at` erken bitişte gerçek tamamlanma anı, süre dolduysa `closes_at` olur; bump yapılır. Görev 5 bu mantıksal kapanış zamanını defter ayı için korur. Süresi dolan kartlar çember/kart/defter/albüm okunurken de kapanır; zamanlanmış kapanış Görev 15'te, bildirimler Görev 8'de uygulanır.
  - **Kapanma koşulu** (her tahminden sonra ve üye ayrılınca kontrol edilir): `card_eligible` listesinde olup üyeliği kesintisiz süren herkes kelimeyi bulmuşsa ya da 6 hakkını bitirmişse kart kapanır. Ayrılanın kaydına `withdrawn_at` yazılır; tekrar onaylansa da kartı bekletmez, ancak açıkken oynayabilir.
  - `hide_card(p_profile_id, p_card_id) returns void`: herhangi bir üye çağırabilir. Kart `hidden` olur.
  - `restore_card(p_profile_id, p_card_id) returns void`: yalnızca kurucu. Kart kapanmışsa, süresi dolmuşsa veya beklenen tahmincilerin tümü bitirmişse `closed`, aksi halde `open` olur. Önceden kapanmış kartın tarihi korunur; gizliyken süresi dolmuş kart geri getirilirse kapanış tarihi `closes_at` olur. Gizli kart açık kart sınırına dahil değildir; aynı çemberde başka bir açık kart varsa açık duruma geri getirme `OPEN_CARD_EXISTS` verir.
  - `delete_card(p_profile_id, p_card_id) returns void`: çizen ya da kurucu silebilir. Çizen çemberden ayrılmış olsa bile kendi kartını silebilir.
  - `delete_my_profile(p_profile_id) returns void`: Profil, bütün cihaz bağları, kartları (çizgi kayıtlarıyla) ve tahminleri silinir. Kurucuysa, sahiplik önce en eski etkin üyeye geçer.
  - Ayrılmış üyeler `get_card` ve defterde `nickname: null, former: true` olarak döner; arayüz bunu "eski üye" olarak gösterir.
  - `get_circle_state` genişletilir: `cards: [{id, status, drawer_profile_id, word_length, opened_at, closes_at, played_by_me: boolean, my_solved, is_mine}]`. Yalnızca açık kartlarla `choosing`/`drawing` durumundaki kendi kartlarını içerir. `list_my_circles.open_cards_to_play` da doldurulur.

- [x] **Adım 1: Testleri yaz:**
  - `start_card_gives_three_options`
  - `one_open_card_per_profile`, `same_profile_can_open_card_in_another_circle`: Aynı çemberde ikinci açık kart reddedilir; başka çemberde açık kart oluşturulabilir.
  - `draw_deadline_90s`
  - `submit_drawing_after_grace_rejected`: 90 + 15 sn sonra `DRAW_TIME_OVER`.
  - `drawing_too_large_rejected`: 204.801 baytlık bir kayıt.
  - `eligible_excludes_drawer_and_watcher`
  - `word_hidden_until_closed`: `get_card` ve `get_circle_state` metinlerinde kelime geçmemeli.
  - `others_see_patterns_not_text`
  - `no_speed_bonus`: 1. denemede bulan 10 puan alır.
  - `hint_after_third_wrong`, `second_hint_after_fifth_wrong_only_long_words`, `hints_are_per_viewer`
  - `card_closes_when_all_eligible_done`
  - `card_closes_when_remaining_eligible_done_after_member_leaves` (İnceleme Odağı 4), `rejoining_member_does_not_block_close`
  - `nonmember_cannot_submit_card_guess`: Çağıran cihazına bağlı geçerli bir profil, çember dışındayken, katılma isteği onay beklerken ve üyeliği bittikten sonra açık karta tahmin gönderemez (`NOT_IN_CIRCLE`); tahmin, puan, kart durumu ve çember sürümü değişmez.
  - `late_joiner_can_play_but_does_not_block_close`: Kart açıldıktan sonra katılma isteği onaylanan profil açık karta geçerli bir tahmin gönderebilir; `card_eligible` listesine eklenmez. Kartı bitirmemiş olsa da kalan başlangıç üyeleri bitirince kart kapanır.
  - `hide_card_hides_for_members`, `restore_by_owner_only`, `delete_by_drawer_or_owner`, `departed_drawer_can_delete_own_card`
  - `delete_profile_cascades_cards_and_guesses`, `delete_profile_of_owner_moves_ownership`, `departed_member_shown_as_former`
  - `custom_word_owner_becomes_watcher`
  - İnceleme regresyonları (`cards-recording-review.test.sql`, `cards-watcher-review.test.sql`, `cards-recovery-review.test.sql`): geçersiz v1 alanları ve sınırlar reddedilir; istemciyle aynı sıkıştırılmış boyut hesaplanır; ayrılıp yeniden katılan özel kelime sahibi izleyici kalır; seçenekler ve yükleme süresi yeniden okunur; aynı çizim tekrarı yanıt kaybı sonrası ikinci yazma yapmaz.
- [x] **Adım 2–4:** Başarısız olduğunu gör, yaz, bütün SQL testleri ve `profile-guard` geçsin.
- [x] **Adım 5: Commit** `feat: zaman içinde süren kartlar`

---

### Task 5: Defter ve albüm

**Dosyalar:**
- Oluştur: `supabase/migrations/0012_defter.sql`, `tests/sql/defter.test.sql`

**Arayüzler:**
- **RPC'ler:**
  - `get_defter(p_profile_id, p_circle_id, p_month text /* 'YYYY-MM' */) returns jsonb [{id, source, drawer_profile_id, word, closed_at, solved_count, eligible_count, nickname, color, former}]`. Yalnızca o ayın `closed` kartlarını içerir; ay `Europe/Istanbul` saatine göre `closed_at` ile belirlenir (ay başı dahil, sonraki ay başı hariç). Yeniden eskiye sıralanır. `eligible_count` açılıştaki uygunluk kayıtlarını sayar; ayrılanlar geçmiş kayıtta kalır. Ayrılmış çizerin adı ve rengi `null`, `former: true` olur. Geçersiz ay `INVALID_MONTH`.
  - `get_card_recordings(p_profile_id, p_card_ids uuid[]) returns jsonb { "<card_id>": <recording> }`. En fazla 12 giriş (tekrarlar dahil); fazlası istenirse `TOO_MANY`. Yalnızca çağıranın etkin üye olduğu çemberlerin kapanmış kartları döner. Bilinmeyen, yetkisiz, gizli ve kapanmamış kimlikler yanıta eklenmez.
  - `list_defter_months(p_profile_id, p_circle_id) returns jsonb ['2026-12', ...]` (yeniden eskiye).
  - Defter, ay listesi ve albümün geçerli üye okumalarında çember kilidi altında süresi dolmuş açık kartlar kapatılır; çemberin `last_activity_at` alanı güncellenir (tek başına okuma sürümü artırmaz). Toplu kayıt okuma da ilgili etkin üye çemberindeki süresi dolan kartları kapatır; yalnızca gerçekten kayıt dönen çemberler ziyaret sayılır. Gizli/yetkisiz/bilinmeyen kimlikler etkinlik güncellemez.
  - `get_album(p_profile_id, p_circle_id, p_month) returns jsonb { month, ready: boolean, titles: [{key, profile_id, card_id null, value, nickname, color, former}] }`. Türkiye saatinde ay bitmeden `ready: false` döner ve başlık yoktur. Ayrılmış başlık sahibinin adı ve rengi `null` olur. Geçersiz ay `INVALID_MONTH`.
- **Albüm algoritması** (başlıklar bu öncelik sırasıyla atanır):
  1. `puan_sampiyonu`: Ayın async kart puanlarının toplamı en yüksek olan profil (tahminci + çizen + izleyici puanları, yalnızca pozitif toplamlar). Eşitlikte ilk puanı en erken alan.
  2. `ayin_cizeri`: En çok kart çizen (async + canlı).
  3. `goz_acip_kapayinca`: Ortalama başarılı deneme numarası en düşük olan kart. En az bir kişinin bulduğu kartlar arasından seçilir; bulamayanların denemeleri ortalamaya girmez. Başlık o kartın çizenine verilir.
  4. `bilmece_ustasi`: Bulunan kartlar arasında ortalama denemesi en yüksek olan kart; başlık çizenine verilir.
  5. `cemberin_kelimesi`: Ayın ilk kartı; başlık çizenine verilir.
  - **Dağıtım kuralı:** Her başlık için adaylar sıralanır. Henüz başlık almamış bir aday varsa o seçilir, yoksa ilk aday seçilir. Adayı olmayan başlık atlanır.
  - Eşitliklerde ilk kapanan kart/ilk puan zamanı, son eşitlikte kimlik kullanılarak deterministik sıralanır. Ayın kelimesi için ilk karttan itibaren sıralanır; farklı bir başlık sahibi mümkünse sonraki kart seçilir. Sıralama listeleri istemciye verilmez.
  - Kart yoksa `titles` boş bir dizi olur.

- [x] **Adım 1: Testleri yaz:**
  - `defter_lists_only_closed_cards_of_month`
  - `month_boundary_uses_istanbul_time`: UTC 2026-11-30 21:30 = İstanbul'da 1 Aralık 00:30, kart Aralık'a girer.
  - `recordings_max_12`
  - `recordings_only_member_circles`
  - `album_not_ready_before_month_end`
  - `album_titles_go_to_distinct_people_when_possible`
  - `album_points_exclude_live_cards`
  - `album_empty_month_returns_empty_titles`
  - `album_single_member_gets_all_titles`: Tek aday olan başlıklar aynı kişiye gider; aday yoksa başlık atlanır.
  - Ek doğrulamalar: ayın son saniyesi, gizli kartlı/boş ay, farklı çemberlerden toplu kayıt, geçerli olmayan ay, profil/üyelik/anonim erişim, ayrılmış üye gizliliği, puan eşitliği, çizen ve izleyici puanı, canlı kart ayrımı ve başarılı deneme ortalaması.
  - İnceleme regresyonları (`defter-expiry-review.test.sql`, `defter-activity-review.test.sql`): gerçek 48 saat sınırı ay değişince yanlış albüme kaymaz; doğrudan defter, albüm, ay listesi ve toplu kayıt okuması kapanışı tamamlar. Erken kapanış/gizli geri getirme korunur; yalnızca geçerli üye ziyaretleri çember etkinliğini günceller.
- [x] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör.
- [x] **Adım 5: Commit** `feat: defter ve albüm`

---

### Task 6: Kayıt ve oynatma kütüphaneleri (istemci)

**Dosyalar:**
- Oluştur: `web/js/lib/recording.js`, `web/js/lib/replay.js`, `web/js/lib/draft-store.js`, `web/js/lib/month.js` ve dördünün testleri.

**Arayüzler:**
- **Kayıt biçimi** (sunucuya giden, `v: 1`):
  ```
  { v: 1, d: <toplam ms>, s: [ { c: '#RRGGBB', w: 0|1|2, t: 'pen'|'eraser', p: [x0, y0, t0, dx, dy, dt, ...] } ] }
  ```
  - `x` ve `y`, 0..10000 aralığında tamsayıdır (koordinat × 10000). `t`, çizim başlangıcından bu yana geçen milisaniyedir.
  - İlk nokta mutlak değer, sonrakiler bir öncekine göre farktır (delta). Her üçlü tamsayıdır; mutlak koordinatlar 0..10000, zamanlar azalmadan 0..d aralığında, `d` 0..90000 ms olmalıdır. Ek alan gönderilmez.
- `recording.js`:
  - `createRecorder(now?: () => number)` şunları içeren bir nesne döner:
    - `start()`
    - `begin({c, w, t})`
    - `point(x, y)` (0..1 aralığında)
    - `end()`
    - `undo()`
    - `clear()`
    - `toJSON(): Recording`
  - `encode(strokes: Array<{c,w,t,p:[x,y,ms][]}>, durationMs): Recording`
  - `decode(rec: Recording): Array<{c,w,t,p:[x,y,ms][]}>`
  - `byteSize(rec): number`: `JSON.stringify` sonucunun UTF-8 bayt uzunluğu.
- `replay.js`:
  - `duration(decoded): number`
  - `strokesAt(decoded, ms): Array<{c,w,t,p:[x,y][]}>`: o ana kadar çizilmiş çizgiler.
  - `createPlayer({decoded, onFrame, speed?: 1|2|4, raf?})` şunları içeren bir nesne döner: `play()`, `pause()`, `skipToEnd()`, `setSpeed(n)`, `destroy()`.
- `draft-store.js`:
  - `saveDraft(cardId, rec)`, `loadDraft(cardId): Recording|null`, `clearDraft(cardId)`, `pendingDrafts(): string[]`
  - Anahtar: `cizle.draft.<cardId>`. `localStorage` erişimi `try/catch` içinde yapılır.
- `month.js`:
  - `currentMonth(nowMs?, tz='Europe/Istanbul'): 'YYYY-MM'`
  - `monthLabel('2026-12'): 'Aralık 2026'`
  - `prevMonth`, `nextMonth`

- [ ] **Adım 1: Testleri yaz:**
  - `encode_decode_roundtrip`: koordinatlar 1/10000 hassasiyetinde eşit.
  - `encode_is_compact`: 900 noktalı bir çizim 25 KB'ın altında.
  - `undo_and_clear_reflected_in_recording`
  - `strokesAt_respects_time`: 0 ms'de boş, ortada yarım, sonda tam.
  - `player_skipToEnd_draws_full`
  - `speed_4x_reaches_end_in_quarter_time`: sahte `raf` ve saatle.
  - `draft store survives reload and is cleared after upload`: sahte `localStorage` ile (İnceleme Odağı 1).
  - `month_label_turkish`: `'2026-12'` → `'Aralık 2026'`.
  - `currentMonth_istanbul_boundary`
- [ ] **Adım 2–4:** `npm test` ile başarısız olduğunu gör, yaz, geçtiğini gör.
- [ ] **Adım 5: Commit** `feat: çizim kaydı ve oynatma`

---

### Task 7: Ebeveyn gözü

**Dosyalar:**
- Oluştur: `supabase/migrations/0013_guardians.sql`, `tests/sql/guardians.test.sql`

**Arayüzler:**
- **Tablolar:**
  - `public.circle_guardians(id, circle_id, user_id, email, status text check (status in ('pending','active')), created_at, approved_at, unique(circle_id, user_id))`
  - `private.guardian_invites(token pk, circle_id, created_by_profile, expires_at, used_at)`
- **İç yardımcılar:**
  - `private.adult_uid() returns uuid`: `auth.jwt()->>'is_anonymous'` true ise ya da `email` yoksa `ADULT_LOGIN_REQUIRED` hatası verir.
  - `private.require_guardian(p_circle_id) returns public.circle_guardians`: Çağıran o çemberin `active` ebeveyn gözü değilse `NOT_GUARDIAN`.
  - `private.mask_email(text) returns text`: `ayse@gmail.com` → `a***@gmail.com`.
- **Kurucu tarafı:**
  - `create_guardian_invite(p_profile_id, p_circle_id) returns jsonb {token, expires_at}`: Tek kullanımlık, 24 saat. Çemberde zaten 2 ebeveyn gözü varsa `GUARDIAN_LIMIT`.
  - `list_guardians(p_profile_id, p_circle_id) returns jsonb [{id, email_masked, status}]`
  - `approve_guardian(p_profile_id, p_circle_id, p_guardian_id, p_approve boolean) returns void`
  - `remove_guardian(p_profile_id, p_circle_id, p_guardian_id) returns void`
- **Yetişkin tarafı** (`private.adult_uid()` zorunlu):
  - `accept_guardian_invite(p_token) returns jsonb {circle_id, status:'pending'}`: Davet geçersizse ya da kullanılmışsa `INVITE_INVALID`.
  - `guardian_list_circles() returns jsonb [{circle_id, name, emoji, status}]`
  - `guardian_get_circle(p_circle_id) returns jsonb {circle, members, guardians, pending_recovery: [...], hidden_cards: [...], months: [...]}`
  - `guardian_remove_member(p_circle_id, p_member_profile_id)`, `guardian_delete_card(p_card_id)`, `guardian_restore_card(p_card_id)`, `guardian_decide_recovery(p_request_id, p_approve)`, `guardian_delete_circle(p_circle_id)`
  - `guardian_get_defter(p_circle_id, p_month)` ve `guardian_get_card_recordings(p_card_ids)`: Görev 5'teki fonksiyonların ebeveyn karşılıkları.
- **Yetki sırası:**
  - Ebeveyn gözü sahipliği devralamaz ya da devredemez.
  - Kurucu çıkarılırsa sahiplik en eski etkin üyeye geçer.
  - Ebeveyn gözü oyun puanı almaz; kart ya da tahmin fonksiyonlarını çağıramaz, çünkü bir profili yoktur.
- `get_circle_state` genişletilir: kurucuya `guardians: [{id, email_masked, status}]`, diğer üyelere `guardian_count`.

- [ ] **Adım 1: Testleri yaz:**
  - `anonymous_cannot_accept_invite`: `ADULT_LOGIN_REQUIRED`
  - `guardian_invite_single_use` (İnceleme Odağı 5)
  - `guardian_invite_expires_24h`
  - `guardian_pending_until_owner_approves`: Onay öncesinde `guardian_get_circle` → `NOT_GUARDIAN`.
  - `email_masked_in_owner_view`
  - `guardian_limit_2`
  - `guardian_can_remove_owner_and_ownership_moves`
  - `guardian_cannot_transfer_ownership`: böyle bir fonksiyon yok, ayrıca kart ya da kurtarma fonksiyonlarını kullanarak sahiplik değiştirilemiyor.
  - `owner_can_remove_guardian`
  - `guardian_approves_recovery_only`: katılma isteğini onaylayamaz.
  - `guardian_delete_circle_cascades`: kartlar, çizgi kayıtları ve tahminler de silinir.
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör.
- [ ] **Adım 5: Commit** `feat: ebeveyn gözü`

---

### Task 8: Bildirim kuyruğu ve sessiz saatler

**Dosyalar:**
- Oluştur: `supabase/migrations/0015_notifications.sql`, `tests/sql/notifications.test.sql`, `supabase/functions/push-dispatch/format.js`, `tests/push-format.test.mjs`

**Arayüzler:**
- **Tablolar:**
  - `public.push_subscriptions(id, user_id, endpoint text unique, p256dh, auth_key, created_at, last_ok_at, failures int)`
  - `private.notifications(id, user_id, kind, payload jsonb, created_at, deliver_after, sent_at)`
  - Alıcılar **cihaz** düzeyindedir: bir profilin bağlı olduğu her cihaz ayrı bir satır alır. Ebeveynler kendi `user_id` değerleriyle alır.
- **Sessiz saat:** `private.deliver_after(p_at timestamptz) returns timestamptz`. Zaman, `Europe/Istanbul` saatinde [21:30, 08:00) aralığındaysa bir sonraki 08:00'i (İstanbul) döner, değilse `p_at` değerini aynen döner.
- **Kuyruğa yazma:** `private.notify_users(p_user_ids uuid[], p_kind text, p_payload jsonb)`. Şu yerlerden çağrılır:
  - `submit_card_drawing` → `card_open`, çizen dışındaki üyelerin cihazlarına. Payload: `{circle_name, drawer_nickname, word_length, card_id}`. **Kelime yok.**
  - `close_card` → `card_closed`, çizene ve oynayanlara. Payload: `{circle_name, word, solved_count, card_id}`.
  - `request_join` ve `request_recovery` → `request`, onay yetkisi olanlara (`approver_ids`) ve kurtarma için ebeveyn gözlerine.
  - `hide_card` → `card_hidden`, kurucuya ve ebeveyn gözlerine.
  - `start_circle_live` (Görev 9) → `live_started`.
  - Bu görev, Görev 2, 4 ve 7'deki fonksiyonlara bu çağrıları ekler: `0015`, o fonksiyonları `create or replace` ile yeniden tanımlar.
- **RPC'ler:**
  - `save_push_subscription(p_endpoint, p_p256dh, p_auth) returns void` (`authenticated`, anonim ya da yetişkin)
  - `delete_push_subscription(p_endpoint) returns void`
  - `private.claim_notifications(p_limit int) returns jsonb [{user_id, endpoints: [{endpoint, p256dh, auth}], items: [{kind, payload}]}]`: Yalnızca `service_role`. `deliver_after <= now` ve `sent_at` boş olan satırlar alınır, `sent_at` doldurulur (`for update skip locked`), kullanıcıya göre gruplanır.
  - `private.report_push_result(p_endpoint, p_ok boolean, p_gone boolean) returns void`: 404 ya da 410 dönen aboneliği siler, diğer hataları sayar.
- **Metin biçimi:** `format.js` → `formatNotification(items): {title, body, url}`.
  - Tek bir öğe:
    - `card_open` → başlık "🐯 Ailem", metin "Deniz yeni bir çizim gönderdi (5 harf)", url `#/kart/<id>`
    - `card_closed` → "Kelime: KAPLAN · 3 kişi buldu"
    - `request` → "Çemberine katılmak isteyen biri var"
    - `card_hidden` → "Bir çizim kaldırıldı, bakman gerekiyor"
    - `live_started` → "Canlı oyun başladı!"
  - Birden çok öğe (sabah özeti): başlık "Çizle", metin "3 yeni çizim, 1 istek seni bekliyor", url `#/`.

- [ ] **Adım 1: Testleri yaz:**
  - **SQL:**
    - `quiet_hours_boundaries` (İnceleme Odağı 2): İstanbul saatiyle 21:29 → aynı an; 21:30 → ertesi gün 08:00; 07:59 → aynı gün 08:00; 08:00 → aynı an.
    - `card_open_notifies_other_members_devices_without_word`
    - `card_closed_notification_includes_word`
    - `requests_notify_approvers`
    - `claim_groups_by_user_and_marks_sent`
    - `claim_skips_quiet_rows`
    - `gone_subscription_deleted`
    - `claim_not_callable_by_authenticated`
  - **JS:**
    - `single card_open text has no word`
    - `summary counts kinds`
    - `card_closed shows word`
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör.
- [ ] **Adım 5: Commit** `feat: bildirim kuyruğu ve sessiz saatler`

---

### Task 9: Çemberden canlı oyun ve canlı turların deftere girmesi

**Dosyalar:**
- Oluştur: `supabase/migrations/0014_live_link.sql`, `tests/sql/live-link.test.sql`

**Arayüzler:**
- **Değişen tablolar:**
  - `public.rooms` tablosuna `circle_id uuid null` eklenir.
  - `public.players` tablosuna `profile_id uuid null` eklenir.
- **RPC'ler:**
  - `start_circle_live(p_profile_id, p_circle_id) returns jsonb {room_id, room_code}`: Çemberin zaten `lobby` ya da `playing` durumunda bir odası varsa o oda döner. Yoksa yeni bir oda açılır: sahibi bu profil, takma adı ve rengi profilden. Diğer üyelere `live_started` bildirimi gider.
  - `join_circle_live(p_profile_id, p_circle_id) returns jsonb {room_id, room_code, player_id}`: Mevcut `join_room` kurallarıyla çalışır (8 etkin oyuncu sınırı → `ROOM_FULL`). Oyuncu kaydında `profile_id` doldurulur.
  - `save_live_turn(p_room_id, p_turn_id, p_recording jsonb) returns jsonb {card_id}`:
    - Yalnızca o turun çizeni çağırabilir. Tur `reveal` ya da `done` aşamasında olmalı ve oda bir çembere bağlı olmalı.
    - Kart `source = 'live'`, `status = 'closed'` olarak oluşturulur. `card_guesses`, odanın `guesses` kayıtlarından profil eşleşmesiyle kopyalanır; profili olmayan oyuncular atlanır.
    - Aynı tur ikinci kez kaydedilemez: `ALREADY_SAVED`.
- [ ] **Adım 1: Testleri yaz:**
  - `start_circle_live_reuses_open_room`
  - `join_circle_live_without_code`
  - `ninth_live_player_room_full`
  - `save_live_turn_by_drawer_only`
  - `save_live_turn_after_reveal_only`
  - `live_card_copies_results`
  - `live_card_saved_once`
  - `live_cards_excluded_from_album_points` (Görev 5'in albüm fonksiyonuyla)
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör.
- [ ] **Adım 5: Commit** `feat: çemberden canlı oyun`

---

### Task 10: İstemci: profiller, çemberler, katılma, cihaz bağlama

**Dosyalar:**
- Oluştur: `web/js/net/api-circle.js`, `web/js/state/session.js`, `web/js/ui/profiles.js`, `web/js/ui/circles.js`, `web/js/ui/circle.js`, `web/js/ui/join.js`, `web/js/ui/link-device.js`, `tests/e2e/test_cember_views.py`
- Değiştir: `web/js/net/api.js` (`export async function rpc(name, args)`), `web/js/ui/router.js`, `web/js/ui/messages.js` (yeni hata kodları), `web/preview.html` (yeni `ekran` değerleri), `web/css/styles.css`

**Arayüzler:**
- `api-circle.js`: Görev 1, 2, 4, 5 ve 9'daki her RPC için aynı adla camelCase bir fonksiyon. Örnek: `createProfile`, `listMyProfiles`, `createLinkCode`, `redeemLinkCode`, `createCircle`, `getCirclePreview`, `requestJoin`, `requestRecovery`, `listRequests`, `decideRequest`, `getCircleState`, `listMyCircles`, `startCard`, `chooseCardWord`, `submitCardDrawing`, `getCard`, `submitCardGuess`, `hideCard`, `restoreCard`, `deleteCard`, `addCircleWord`, `removeCircleWord`, `getDefter`, `getCardRecordings`, `listDefterMonths`, `getAlbum`, `startCircleLive`, `joinCircleLive`, `saveLiveTurn`, `createGuardianInvite`, `listGuardians`, `approveGuardian`, `removeGuardian`.
- `session.js`:
  - `loadSession(): Promise<{profiles, current}>`
  - `setCurrentProfile(id)`
  - `currentProfile(): {id, nickname, color} | null`
  - Seçili profil `localStorage` anahtarı `cizle.currentProfile` içinde tutulur.
- **Rotalar:**
  - `#/` → cihazda profil yoksa "Başla" ekranı (ad + renk → `createProfile`). Birden çok profil varsa ve hiçbiri seçili değilse "Kim oynuyor?". Seçiliyse "Çemberlerim".
  - `#/cember/<id>`, `#/katil/<token>`, `#/cihaz`
  - `#/oda/<KOD>` aynen kalır.
- **Çember sayfası:**
  - Bekleyen kartlar ("Deniz'in çizimi · 5 harf ▶")
  - "Çiz" ve "Canlı oyun başlat" düğmeleri
  - "Defter ▸"
  - Kurucuya: istekler (kurtarma isteklerinde "eşleşen üye yok" uyarısıyla), davet bağlantısı (Kopyala, Paylaş — `navigator.share` varsa), "Ebeveyn davet et", üye çıkarma.
  - Özel kelimeler (odalardaki "Kelimelerim" bileşeni)
  - Çemberden ayrılma
- **Canlı güncelleme:** `circle:<id>` kanalı dinlenir, `state_changed` gelince `getCircleState` yeniden çağrılır. Bunun için mevcut `createRoomStore` yeniden kullanılır; tasarımı genel, adı değişmez.
- **Katılma sayfası:** önizleme (ad + emoji), ardından "Katıl" ya da "Ben zaten bu çemberdeyim" (takma ad yazılır). İstekten sonra "Onay bekleniyor" ekranı gelir; `getCircleState` 10 sn aralıkla yoklanır ve onay gelince çember sayfasına geçilir.
- **Cihaz bağlama:** Eski cihazda büyük, okunaklı bir kod ve geri sayım gösterilir. Yeni cihazda 6 kutulu bir kod girişi olur (`inputmode="numeric"`).

- [ ] **Adım 1: Testleri yaz** (`test_cember_views.py`, önizleme sayfasıyla, sahte durumla):
  - `test_who_is_playing_lists_profiles_and_selects`
  - `test_join_preview_shows_no_member_names`
  - `test_recovery_requires_typed_nickname`
  - `test_owner_sees_requests_with_no_match_warning`
  - `test_link_code_input_accepts_paste_of_six_digits`
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör. Ekran görüntüsüyle kontrol et: masaüstü 1200 px ve telefon 390 px.
- [ ] **Adım 5: Commit** `feat: çember ekranları`

---

### Task 11: İstemci: kart çizme ve kart oynama

**Dosyalar:**
- Oluştur: `web/js/ui/card-draw.js`, `web/js/ui/card-play.js`
- Değiştir: `web/js/ui/canvas.js` (dışarıdan bir `recorder` alabilir, çizim çizgileri ona da yazılır), `tests/e2e/test_cember_views.py`

**Arayüzler:**
- Tüketir: Görev 6'nın `createRecorder`, `createPlayer`, `saveDraft`, `loadDraft`, `clearDraft`, `pendingDrafts`, `byteSize` fonksiyonları; Görev 4'ün RPC'leri.
- **`DrawingCanvas` değişikliği:** yapıcıya isteğe bağlı bir `recorder` parametresi eklenir. Verilirse `pointerDown/Move/Up`, `undo` ve `clear` aynı zamanda recorder'a da yazar. Mevcut canlı oyun davranışı değişmez.
- **Kart çizme** (`#/cember/<id>/ciz`):
  - Önce seçenekler gelir, sonra 90 saniyelik çizim. Sayaç sakin bir çubuk olarak gösterilir.
  - "Gönder" düğmesi ya da süre dolunca kendiliğinden gönderim.
  - Her 5 saniyede ve gönderme anında `saveDraft` çağrılır.
  - Gönderim başarısız olursa "İnternet yok gibi. Çizimin cihazında saklandı, tekrar dene." mesajı ve tekrar deneme düğmesi gösterilir.
  - Uygulama açıldığında `pendingDrafts()` kontrol edilir, mevcut kart `get_card` ile okunur. `choosing` durumunda seçenekler, `drawing` durumunda kelime, `draw_deadline` ve `upload_deadline` geri yüklenir. Süre payı içindeki taslaklar için "Gönderilmemiş bir çizimin var" uyarısı gösterilir. Yanıt kaybolmuşsa aynı kaydın yeniden gönderilmesi güvenlidir; kaydın sunucuda olduğu doğrulanınca yerel taslak temizlenir.
  - `byteSize` 200 KB'ı geçerse çizim durdurulur ve "Çizim çok uzun oldu, şimdi gönderelim" denir.
- **Kart oynama** (`#/kart/<id>`):
  - Oynatıcı: oynat, duraklat, ×2 ve ×4 hız, sona atla. Varsayılan hız ×2.
  - Altında mevcut tahmin bileşenleri yeniden kullanılır: kelime kutucukları, 6 satır, klavye. Kartta süre yok.
  - İpucu harfler `me.hints` alanından gelir.
  - Kapanmış kartta sonuç ekranı gösterilir: kelime ve kimin kaçıncı denemede bulduğu.
  - "Bunu kaldır" düğmesi ve onay penceresi.

- [ ] **Adım 1: Testleri yaz:**
  - `test_card_draw_saves_draft_and_shows_retry_on_failure`: Sahte API ilk gönderimde hata verir; taslak kaydedilir ve tekrar deneme düğmesi görünür.
  - `test_card_play_replay_controls`: Sona atlayınca tuvaldeki çizgi sayısı kayıttakiyle eşit olur.
  - `test_card_play_hints_from_state`
  - `test_hide_card_asks_confirmation`
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör. Mevcut `test_canvas.py` ve `test_views.py` de geçmeli.
- [ ] **Adım 5: Commit** `feat: kart çizme ve oynama`

---

### Task 12: İstemci: defter ve albüm

**Dosyalar:**
- Oluştur: `web/js/ui/defter.js`, `web/js/ui/album.js`
- Değiştir: `tests/e2e/test_cember_views.py`

**Arayüzler:**
- **Defter** (`#/cember/<id>/defter/<YYYY-MM>`):
  - Ay seçici (`listDefterMonths`) ve küçük önizleme ızgarası.
  - Önizlemeler `getCardRecordings` ile 12'şerli gruplar halinde yüklenir ve `replay.strokesAt(decoded, duration)` ile küçük tuvallere çizilir.
  - Karta tıklanınca `#/kart/<id>` açılır.
  - Görsel: kartlar defter sayfasına yapıştırılmış kâğıtlar gibi durur. Hafif bir eğiklik verilir, reduced-motion açıksa animasyon olmaz.
- **Albüm** (`#/cember/<id>/album/<YYYY-MM>`):
  - Başlık kartları: Türkçe adlar `messages.js` içinde (`ALBUM_TITLES`). Her başlıkta ilgili kartın önizlemesi ve kişinin adı ve rengi gösterilir.
  - `ready: false` ise "Bu ayın albümü ay bitince açılacak" mesajı gösterilir.
  - "Görüntü olarak indir": albüm sayfası 1080×1350 bir tuvale çizilir ve PNG olarak indirilir (`a[download]`). Sunucuya hiçbir şey yüklenmez.
- [ ] **Adım 1: Testleri yaz:**
  - `test_defter_loads_thumbnails_in_batches_of_12`: Sahte API'ye giden çağrıların her biri en fazla 12 kimlik içerir.
  - `test_album_not_ready_message`
  - `test_album_download_produces_png_1080x1350`
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör. Ekran görüntüsüyle kontrol et.
- [ ] **Adım 5: Commit** `feat: defter ve albüm ekranları`

---

### Task 13: İstemci: ebeveyn bölümü

**Dosyalar:**
- Oluştur: `web/js/net/guardian-client.js`, `web/js/ui/guardian.js`
- Değiştir: `tests/e2e/test_cember_views.py`

**Arayüzler:**
- `guardian-client.js`:
  - `getGuardianClient()`: Supabase istemcisi, `storageKey: 'cizle-ebeveyn'`.
  - `sendCode(email)`: `signInWithOtp({ email, options: { shouldCreateUser: true } })`.
  - `verifyCode(email, token)`: `verifyOtp({ email, token, type: 'email' })`.
  - `signOut()`
  - Görev 7'deki yetişkin RPC'lerinin camelCase sarmalayıcıları.
- **Rotalar:**
  - `#/ebeveyn` → oturum yoksa e-posta ve 6 haneli kod girişi; varsa çember listesi ve çember ayrıntısı.
  - `#/ebeveyn/davet/<token>` → giriş yapılır, `acceptGuardianInvite` çağrılır, ardından "Çocuğunuzun onayı bekleniyor" ekranı gelir.
- **Çember ayrıntısı:** üyeler (çıkar), gizlenen kartlar (geri aç / sil), kurtarma istekleri (onayla / reddet), defter (yalnızca görme), "Çemberi sil" (iki adımlı onayla).
- **Sakin dil:** Hiçbir metin "izleme" ya da "denetim" kelimesi kullanmaz. Örnek: "Çocuğunuzun çemberinde neler olduğunu görebilir, gerekirse bir çizimi kaldırabilirsiniz."

- [ ] **Adım 1: Testleri yaz:**
  - `test_guardian_login_two_steps`: e-posta adımından sonra kod adımı gelir.
  - `test_guardian_uses_separate_storage_key`: Ebeveyn istemcisinin depolama anahtarı `cizle-ebeveyn`, çocuğun anahtarı değişmez.
  - `test_delete_circle_requires_double_confirm`
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör.
- [ ] **Adım 5: Commit** `feat: ebeveyn bölümü`

---

### Task 14: PWA, bildirim izni ve ana ekrana ekleme rehberi

**Dosyalar:**
- Oluştur: `web/manifest.webmanifest`, `web/sw.js`, `web/icons/*.png`, `scripts/make-icons.py`, `web/js/net/push.js`, `web/js/ui/install.js`, `web/js/ui/privacy.js`, `tests/e2e/test_pwa.py`
- Değiştir: `web/index.html` (manifest bağlantısı, `apple-touch-icon`, `theme-color`), `web/js/main.js` (service worker kaydı), `web/js/config.js` (`VAPID_PUBLIC_KEY`)

**Arayüzler:**
- **manifest:** `name: "Çizle"`, `short_name: "Çizle"`, `start_url: "./"`, `scope: "./"`, `display: "standalone"`, `background_color: "#f3f6fa"`, `theme_color: "#2f6fdb"`, `lang: "tr"`, simgeler 192, 512 ve maskable 512.
- **sw.js:**
  - Uygulama kabuğu önbelleklenir (`index.html`, css, js, simgeler) ve önbellek sürüm adı ile güncellenir.
  - Supabase ve esm.sh istekleri **önbelleklenmez**.
  - `push` olayı: `showNotification(title, {body, icon, data: {url}})`.
  - `notificationclick` olayı: açık bir sekme varsa ona odaklanıp `url`'ye gider, yoksa yeni pencere açar.
- `push.js`:
  - `pushSupported(): boolean`
  - `isIosNotInstalled(): boolean`: iPhone ya da iPad'de ve `display-mode: standalone` değilse true.
  - `enablePush(): Promise<'granted'|'denied'|'unsupported'>`: İzin istenir, `pushManager.subscribe({userVisibleOnly: true, applicationServerKey})` çağrılır, ardından `save_push_subscription`.
  - `disablePush()`
- `install.js`: Çemberlerim ekranında bir kez gösterilen ve kapatılabilen bir kart. iPhone'da adım adım "Paylaş → Ana Ekrana Ekle", diğer cihazlarda "Bildirimleri aç" düğmesi. İzin, **yalnızca düğmeye basılınca** istenir.
- `privacy.js` (`#/gizlilik`): Aydınlatma metni. İki bölüm: "Çocuklar için kısaca" (5 madde, sade dil) ve "Ebeveynler için" (toplanan veri, saklama süresi, silme yolları, iletişim). Metnin sonunda "Bu metin bir hukukçu tarafından gözden geçirilmelidir" notu **yalnızca depodaki README'de** yer alır, uygulamada görünmez.
- **VAPID anahtarı:** `scripts/make-vapid.mjs`, Node `crypto.generateKeyPairSync('ec', {namedCurve: 'prime256v1'})` ile anahtar üretir. Açık anahtar base64url biçiminde `config.js`'e yazılır. Gizli anahtar **depoya girmez**; Görev 16'da Edge Function gizli değişkenine konur.
- [ ] **Adım 1: Testleri yaz** (`test_pwa.py`, yerel sunucu):
  - `test_manifest_valid_and_icons_exist`
  - `test_service_worker_registers_and_caches_shell`
  - `test_permission_not_requested_on_load`: `Notification.requestPermission` sahte bir fonksiyonla izlenir; çağrı sayısı 0 olmalı.
  - `test_ios_guide_shown_when_not_standalone`: User-agent iPhone olarak ayarlanır.
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör.
- [ ] **Adım 5: Commit** `feat: yüklenebilir uygulama ve bildirim izni`

---

### Task 15: Zamanlanmış işler (kart kapanışı, terk edilen çizimler, çember silme)

**Dosyalar:**
- Oluştur: `supabase/migrations/0016_cron_cards.sql`, `tests/sql/cron-cards.test.sql`

**Arayüzler:**
- `private.close_due_cards() returns int`: `closes_at <= now` olan `open` kartları kapatır.
- `private.drop_abandoned_cards() returns int`: `draw_deadline + upload_grace` süresini 10 dakikadan fazla geçmiş `choosing` ve `drawing` kartlarını siler. `choosing` durumundaki kartlar için ölçü `created_at + 10 dk`.
- `private.expire_circles() returns jsonb {warned, deleted}`:
  - **Kullanılmayan çember:** `last_activity_at` 12 aydan eski olan çember. `last_activity_at`; kart açma, tahmin, canlı oyun, çember sayfasını açma (`get_circle_state`) ve Görev 5'teki geçerli defter/ay listesi/albüm/başarılı toplu kayıt okumalarıyla güncellenir.
  - 12 ay − 30 gün geçmişse üyelere ve ebeveyn gözlerine bir kez `circle_expiring` bildirimi gönderilir.
  - 12 ay geçmişse çember silinir.
- **Cron:**
  - `cizle-cards` her dakika: `close_due_cards` ve `drop_abandoned_cards`.
  - `cizle-circles` günde bir: `expire_circles`.
  - `cizle-push` her dakika: `net.http_post` ile Edge Function çağrılır. Adres ve anahtar `vault.decrypted_secrets` içinden okunur, `pg_net` yoksa iş atlanır.
- [ ] **Adım 1: Testleri yaz:**
  - `due_card_closes_at_48h`
  - `abandoned_drawing_dropped_after_grace_plus_10min`
  - `circle_warned_once_at_11_months`
  - `circle_deleted_at_12_months`
  - `activity_resets_expiry`
- [ ] **Adım 2–4:** Başarısız olduğunu gör, yaz, geçtiğini gör. Yerelde `pg_net` ve `pg_cron` olmadığı için cron kısmı atlanır; göç yine de hatasız uygulanmalı.
- [ ] **Adım 5: Commit** `feat: kart ve çember zamanlanmış işleri`

---

### Task 16: Yayına alma: göçler, Edge Function, e-posta, canlı kontrol

**Dosyalar:**
- Oluştur: `supabase/functions/push-dispatch/index.ts`, `tests/e2e/test_cember_live.py`
- Değiştir: `README.md` (Çember Defteri, ebeveyn kurulumu, SMTP, aydınlatma metni notu), `docs/security-notes.md`

**Arayüzler:**
- `index.ts` (Deno):
  - `Authorization: Bearer <service role>` başlığını doğrular.
  - `private.claim_notifications(100)` çağrısını, yalnızca bu iş için açılan `public.push_claim()` sarmalayıcısıyla yapar. Bu sarmalayıcı yalnızca `service_role` rolüne açıktır.
  - Her kullanıcı için `formatNotification(items)` metnini oluşturur ve her uç noktaya `npm:web-push@3.6.7` ile gönderir.
  - Sonuç `report_push_result` ile bildirilir.
  - VAPID değerleri gizli değişkenlerden okunur: `VAPID_PUBLIC`, `VAPID_PRIVATE`, `VAPID_SUBJECT=mailto:...`.

- [ ] **Adım 1:** `0009`–`0016` göçlerini sırasıyla `apply_migration` ile uygula. Ardından güvenlik denetçisini çalıştır (`get_advisors security`) ve yeni uyarıları `security-notes.md`'deki kabul listesiyle karşılaştır. Kabul listesinde olmayan her uyarı giderilir.
- [ ] **Adım 2:** `scripts/make-vapid.mjs` ile anahtar üret. Açık anahtarı `config.js`'e yaz. Gizli anahtarı `create_edge_function_secret` ile ekle. `deploy_edge_function` ile `push-dispatch` fonksiyonunu yayınla. Service role anahtarını ve fonksiyon adresini Vault'a koyması için kullanıcıya yol göster; bu değerler bu oturumda görünmez.
- [ ] **Adım 3: Kullanıcı adımı: e-posta servisi.**
  - Kullanıcı ücretsiz bir Brevo ya da Resend hesabı açar ve Supabase → Authentication → SMTP ayarlarını girer.
  - E-posta şablonu (Magic Link / OTP) Türkçe olur ve `{{ .Token }}` alanını içerir.
  - Kullanıcı kendi e-postasıyla `#/ebeveyn` girişini dener.
- [ ] **Adım 4: Canlı test** (kullanıcının bilgisayarındaki tarayıcı ya da GitHub Actions'ta `CIZLE_LIVE=1`):
  - `test_circle_create_invite_join_approve`
  - `test_async_card_draw_replay_guess_close`
  - `test_link_device_code`
  - `test_live_from_circle_saves_to_defter`
- [ ] **Adım 5: Kullanıcıyla elle kontrol:**
  - Android Chrome'da bildirim gelmesi.
  - iPhone'da ana ekrana ekleme ve bildirim.
  - Sessiz saatte bekletilip sabah özet olarak gelmesi (zaman testte ileri alınarak).
- [ ] **Adım 6: Commit ve gönderim** `feat: Çember Defteri yayında`. Pages iş akışının yeşil olduğunu doğrula.
