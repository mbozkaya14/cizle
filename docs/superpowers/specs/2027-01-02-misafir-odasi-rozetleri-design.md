# Misafir Odası — Tur Rozetleri (tasarım taslağı)

*Tarih: 2027-01-02 · Durum: Kuralların incelemesi · İlgili tasarım: `2026-12-01-cizle-design.md` ve `2026-12-10-cember-defteri-design.md`.*

## 1. Amaç ve kapsam

Çember Defteri olmadan, oda koduyla arkadaşlarıyla veya ailesiyle oynayan çocukların her turda farklı becerileri takdir edilsin. Kelimeyi en hızlı bulan tek başarı örneği olmasın; çizmek, bir ipucuyla çözmek, yeniden denemek ve oyuna katkıda bulunmak da değerli olsun.

- İlk sürüm yalnızca **bağımsız misafir odaları**. Çember Defteri kartları, çembere bağlı canlı odalar, albüm ve mevcut puan kuralları etkilenmez.
- Rozetler dijital, parasal değeri olmayan küçük sembollerdir. Ekstra puan, ayrı sıralama, rozet yarışı, günlük seri, süreli koleksiyon, mağaza veya hesap yok.
- Rozet almak zorunlu değildir; kazanamayan oyuncu hakkında olumsuz mesaj, eksik hedef veya kayıp uyarısı gösterilmez.

## 2. Önerilen başlangıç rozetleri

| Rozet | Nesnel kazanma koşulu | Kime? |
|---|---|---|
| 🎨 Anlatan Çizgi | Turun kelimesini en az bir tahminci buldu. | Çizen |
| 🔎 Keskin Göz | Kelimeyi 1. veya 2. geçerli denemesinde buldu. | Tahminci |
| 🧩 İpucu Ustası | Sunucu en az bir ipucu harfini açtıktan sonra doğru tahmini gönderdi. | Tahminci |
| 🌟 Pes Etmedim | Geçerli bir yanlış denemenin ardından yeni bir geçerli tahmin yaptı; bulmuş olması şart değil. | Tahminci |
| 🔑 Kelime Kâşifi | Kendi eklediği özel kelimede en az bir oyuncu kelimeyi buldu. | İzleyici |

Bir oyuncu aynı turda birden fazla farklı rozet kazanabilir; herkes aynı rozeti kazanabilir. Bir rozet kişi başına turda en fazla bir kez sayılır. Sonuç ekranında sadece kazanılmış rozetler yer alır.

**Neden tüm altı hakkı bitirme şartı değil?** Çocuk sırf rozet kazanmak için bilerek yanlış tahmin yapmaya teşvik edilmemeli. Yanlış sonrasında yeniden düşünmek yeterlidir; erken çözmek de azim rozetine engel değildir. Geçersiz, tekrar veya sözlükte bulunmayan denemeler sayılmaz.

## 3. Gösterim

- Mevcut 6 saniyelik kelime gösterimi (`reveal`) ekranına kısa, kişisel bir rozet satırı eklenir. Örnek: “Bu tur: 🌟 Pes Etmedim · 🧩 İpucu Ustası”. Ek bir duraklatma, zorunlu animasyon veya açılır pencere yok.
- Aynı cihaz/oyuncu oturumu odaya yeniden bağlanınca o turdaki rozetleri aynı şekilde görür; yeniden yükleme ikinci bir kazanım oluşturmaz.
- Raunt sonu ekranında kişinin oda içinde kazandığı rozetlerin küçük bir özeti görülebilir. `play_again` puanları sıfırlasa da aynı oda devam ettiği için rozet özeti oda içinde kalır. Başka odaya taşınmaz, yeni hesap veya kalıcı çocuk profiline kaydedilmez. Odanın mevcut saklama/silme kuralları geçerlidir.
- Telefon ve tablet ekranlarında taşmayan, metin+simge içeren erişilebilir gösterim; azaltılmış hareket tercihi korunur.
- Mevcut puan tablosu, süre, altı tahmin hakkı, izleyici kuralı ve kelime gizliliği değişmez.

## 4. Uygulama yaklaşımı

Mevcut canlı oyun veritabanı tur ve tahmin kayıtlarını tutuyor; `private.state_turn` sonuçları tur sonu `reveal/done` aşamalarında döndürüyor. `web/js/ui/game.js` bu sonuçları 6 saniyelik gösterimde işliyor; `web/js/ui/results.js` raunt sonunu gösteriyor.

- Rozetleri istemci hesaplamaz. Sunucu kapanmış turdaki `turns` ve `guesses` verilerinden hesaplar. Tahmin gönderildiği anda açık ipucu olup olmadığı, mevcut kilit altında kayıt edilir (örn. `guesses.after_hint boolean`); nominal zaman yerine gerçekten açılmış ipucu dikkate alınır. Eski turlarda bilinmeyen ipucu durumu için geriye dönük rozet uydurulmaz.
- Önerilen yanıt: mevcut tur görünümünde yalnızca çağıran oyuncunun `my_badges: [key]` alanı; oda özeti için `my_badge_summary: [{key,count}]`. Rozetler `choosing/drawing` aşamasında açılmaz. Başka bir oyuncunun tahmin metni, gizli kelime ve çember verisi açılmaz.
- Oda içinde kişi/tur/rozet anahtarı tekildir. Verilerden hesaplanan dönüş, yenileme ve paralel `tick` çağrılarında aynı olur; puanlar veya mevcut Realtime olayları değişmez. Çizen kopunca tur erken biterse o ana dek gerçekten kazanılmış rozetler korunur.
- Uygulama aşaması: Çember bağını ayıran Görev 9 (`0014_live_link.sql`, `rooms.circle_id`) sonrasında bağımsız oda filtresi (`circle_id IS NULL`) güvenli biçimde uygulanabilir. Mevcut `0012–0016` göç sırası bozulmaz; ayrı rozet göçü `0017_guest_badges.sql` olarak, ilgili göçler tamamlandıktan sonra ve canlı yayından önce eklenir. Ayrı PR hazırlanır; Çember Defteri PR'larına karıştırılmaz.

## 5. Kabul testleri

- Çizen için en az bir bulma, izleyici için kendi kelimesinde bir bulma; çizen/izleyici tahminci rozeti almaz.
- İlk iki hak, sonrakiler ve yanlış sonrası yeniden deneme: geçersiz veya tekrar tahminler sayılmaz; tüm hakları bitirmek zorunlu değil.
- İpucu gerçekten açılmadan önce ve sonra doğru tahmin; zaman eşiği geçti fakat ipucu henüz açılmadıysa ipucu rozeti yok.
- Bir turda birden fazla farklı rozet; aynı rozetin bir kez sayılması; iki oyuncu aynı rozeti alabilir.
- Gizli bilgi veya rozet tur sürerken açılmaz. Yetkisiz/diğer oda profili, çembere bağlı oda ve async karta misafir rozeti dönmez.
- İstek/yenileme/yeniden bağlanma ve paralel tick tekrarında aynı sonuç; `play_again` sonrası oda özeti korunur.
- Erken biten tur, puan hesabı, mevcut tur süresi ve tüm önceki oyun testleri değişmeden geçer.
- Tarayıcıda telefon görünümü, klavye/ekran okuyucu ve azaltılmış hareket; rozet ekranı turu durdurmaz. Raunt sonu kendi rozetlerini görebilme, başka oyuncuların rozet sıralaması olmaması.
