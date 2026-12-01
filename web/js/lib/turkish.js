// Türkçe harf işleme. Aynı kural supabase/migrations/0001_schema.sql içindeki
// private.normalize_word fonksiyonunda da uygulanır; ikisi tests/vectors/turkish.json
// ile birlikte test edilir.

/** Türk alfabesinin 29 büyük harfi, alfabe sırasıyla. */
export const TR_LETTERS = 'ABCÇDEFGĞHIİJKLMNOÖPRSŞTUÜVYZ';

const LOWER = 'abcçdefgğhıijklmnoöprsştuüvyz';
const CIRCUMFLEX_FROM = 'âÂîÎûÛ';
const CIRCUMFLEX_TO = 'aAiİuU';

/** @type {Map<string, string>} */
const UPPER_MAP = new Map([...LOWER].map((ch, i) => [ch, TR_LETTERS[i]]));
const LETTER_SET = new Set(TR_LETTERS);

/** Ekran klavyesi: Türkçe Q düzeni, Q W X olmadan. */
export const KEYBOARD_ROWS = [
  ['E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', 'Ğ', 'Ü'],
  ['A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', 'Ş', 'İ'],
  ['Z', 'C', 'V', 'B', 'N', 'M', 'Ö', 'Ç'],
];

/** @param {string} ch */
function upperOne(ch) {
  const idx = CIRCUMFLEX_FROM.indexOf(ch);
  if (idx >= 0) ch = CIRCUMFLEX_TO[idx];
  return UPPER_MAP.get(ch) ?? ch;
}

/**
 * Bir kelimeyi Türkçe büyük harfe çevirir. Alfabe dışı bir karakter
 * (boşluk, rakam, Q/W/X, noktalama) varsa ya da metin boşsa null döner.
 * @param {string} input
 * @returns {string | null}
 */
export function normalizeWord(input) {
  if (typeof input !== 'string') return null;
  const s = input.trim().normalize('NFC');
  if (!s) return null;
  let out = '';
  for (const ch of s) {
    const up = upperOne(ch);
    if (!LETTER_SET.has(up)) return null;
    out += up;
  }
  return out;
}

/**
 * Tek bir klavye tuşunu Türkçe büyük harfe çevirir; harf değilse null.
 * @param {string} key KeyboardEvent.key
 * @returns {string | null}
 */
export function keyToLetter(key) {
  if (typeof key !== 'string' || [...key].length !== 1) return null;
  const up = upperOne(key);
  return LETTER_SET.has(up) ? up : null;
}
