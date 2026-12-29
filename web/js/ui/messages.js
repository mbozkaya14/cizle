// Kullanıcıya görünen metinler. Hata kodları nazik, ne yapılacağını söyleyen cümlelere çevrilir.

export const ERRORS = {
  ROOM_NOT_FOUND: 'Bu kodla bir oda bulamadık. Kodu bir daha kontrol eder misin?',
  ROOM_FULL: 'Oda şu an dolu (en fazla 8 kişi). Biri ayrılınca tekrar dene.',
  NICKNAME_TAKEN: 'Bu ad şu an odada kullanılıyor, başka bir ad seçer misin?',
  INVALID_NICKNAME: 'Ad 1 ile 16 karakter arasında olmalı.',
  INVALID_COLOR: 'Bir renk seç.',
  NOT_OWNER: 'Bunu yalnızca oda sahibi ya da çemberi kuran kişi yapabilir.',
  NOT_IN_ROOM: 'Bu odada değilsin. Kodla yeniden katılabilirsin.',
  NOT_ENOUGH_PLAYERS: 'Başlamak için en az 2 kişi gerekiyor.',
  WRONG_STATUS: 'Oyun şu an bu adımda değil.',
  WRONG_PHASE: 'Bu turun süresi doldu.',
  INVALID_SETTINGS: 'Ayarlar geçerli değil. En az bir kategori seçili olmalı.',
  INVALID_WORD: 'Kelime 4 ile 7 harf arasında olmalı ve yalnızca Türkçe harf içermeli.',
  DUPLICATE_WORD: 'Bu kelime odada zaten var.',
  PLAYER_ACTIVE: 'Bu oyuncu şu an bağlı, çıkarılamaz.',
  PLAYER_NOT_FOUND: 'Bu oyuncu artık odada değil.',
  NO_ATTEMPTS: 'Bu tur için tahmin hakkın bitti.',
  ALREADY_SOLVED: 'Bu kelimeyi zaten buldun!',
  NOT_GUESSER: 'Bu tur tahmin yapmıyorsun.',
  NOT_DRAWER: 'Kelimeyi yalnızca çizen seçebilir.',
  ANON_DISABLED: 'Sunucuda misafir girişi kapalı. Yöneticiye haber verir misin?',
  SERVER_UNAVAILABLE: 'Sunucuya ulaşılamıyor.',
  NOT_AUTHENTICATED: 'Oturumun yenilenmesi gerekiyor. Sayfayı yenileyip tekrar dene.',
  CHILD_SESSION_REQUIRED: 'Bu işlem ebeveyn girişiyle yapılamaz. Oyun ekranından devam et.',
  NOT_YOUR_PROFILE: 'Bu profil bu cihaza bağlı değil. "Kim oynuyor?" ekranından kendini seç.',
  DEVICE_PROFILE_LIMIT: 'Bu cihazda en fazla 6 profil olabilir. Önce birini cihazdan kaldır.',
  LINK_CODE_INVALID: 'Bu kod geçerli değil. Diğer cihazda yeni bir kod alıp tekrar dene.',
  TOO_MANY_ATTEMPTS: 'Çok fazla yanlış kod denendi. 10 dakika bekleyip tekrar dene.',
  INVALID_NAME: 'Çember adı 1 ile 24 karakter arasında olmalı.',
  INVALID_EMOJI: 'Çember için tek bir emoji seç ya da boş bırak.',
  INVITE_INVALID: 'Bu davet bağlantısı artık geçerli değil. Çemberi kuran kişiden yenisini iste.',
  CIRCLE_FULL: 'Bu çember dolu (en fazla 12 kişi).',
  PROFILE_CIRCLE_LIMIT: 'Bir kişi en fazla 10 çemberde olabilir. Önce birinden ayrılmak gerekiyor.',
  NOT_IN_CIRCLE: 'Bu çemberin üyesi değilsin.',
  NOT_APPROVER: 'İstekleri çemberi kuran kişi onaylar.',
  REQUEST_NOT_FOUND: 'Bu istek artık beklemiyor. Belki başka biri karar verdi.',
  NO_MATCH: 'Bu adla eşleşen tek bir üye bulamadık, bu yüzden istek onaylanamaz.',
  MEMBER_NOT_FOUND: 'Bu kişi artık çemberde değil.',
};

export const GUESS_REASONS = {
  LENGTH: (n) => `${n} harf olmalı`,
  NOT_A_WORD: () => 'Bu kelimeyi sözlükte bulamadık',
  REPEAT: () => 'Bunu zaten denedin',
  BAD_CHARS: () => 'Yalnızca Türkçe harfler',
};

export const CATEGORIES = [
  ['hayvan', 'Hayvanlar'], ['yiyecek', 'Yiyecekler'], ['esya', 'Eşyalar'], ['meslek', 'İnsanlar ve meslekler'],
  ['doga', 'Doğa'], ['ulasim', 'Ulaşım'], ['spor', 'Spor ve oyun'], ['mekan', 'Yerler'],
  ['giyim', 'Giyim'], ['vucut', 'Vücut'], ['muzik', 'Müzik'], ['teknoloji', 'Teknoloji'],
];

export const DIFFICULTY = { 1: 'kolay', 2: 'orta', 3: 'zor' };

export const PLAYER_COLORS = ['#e4572e', '#f3a712', '#3e9c6b', '#2f6fdb', '#7b4fd1', '#d64f9a', '#1f9aa5', '#6b4f3a'];

/** @param {unknown} err */
export function errorText(err) {
  // @ts-ignore
  const code = err?.code;
  return ERRORS[code] ?? 'Bir şeyler ters gitti, tekrar dener misin?';
}
