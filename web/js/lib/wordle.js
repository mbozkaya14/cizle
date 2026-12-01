// Wordle geri bildirimi. Aynı algoritma private.evaluate_guess (SQL) içinde de var;
// ikisi tests/vectors/wordle.json ile test edilir.

/**
 * Tahmini gizli kelimeye göre değerlendirir.
 * G = doğru yer, Y = kelimede var ama yeri yanlış, B = yok.
 * Girdiler normalleştirilmiş (Türkçe büyük harf) olmalıdır.
 * @param {string} secret
 * @param {string} guess
 * @returns {string}
 */
export function evaluateGuess(secret, guess) {
  const s = [...secret];
  const g = [...guess];
  if (s.length !== g.length) throw new Error('length mismatch');
  const result = new Array(g.length).fill('B');
  /** @type {Map<string, number>} */
  const remaining = new Map();
  for (let i = 0; i < s.length; i++) {
    if (g[i] === s[i]) result[i] = 'G';
    else remaining.set(s[i], (remaining.get(s[i]) ?? 0) + 1);
  }
  for (let i = 0; i < g.length; i++) {
    if (result[i] === 'G') continue;
    const n = remaining.get(g[i]) ?? 0;
    if (n > 0) {
      result[i] = 'Y';
      remaining.set(g[i], n - 1);
    }
  }
  return result.join('');
}

const RANK = { B: 0, Y: 1, G: 2 };

/**
 * Klavye tuşlarının rengini, oyuncunun tahminlerinden çıkarır.
 * @param {{guess: string, pattern: string}[]} guesses
 * @returns {Record<string, 'G'|'Y'|'B'>}
 */
export function mergeKeyStates(guesses) {
  /** @type {Record<string, 'G'|'Y'|'B'>} */
  const out = {};
  for (const { guess, pattern } of guesses) {
    const letters = [...guess];
    const marks = [...pattern];
    letters.forEach((ch, i) => {
      const m = /** @type {'G'|'Y'|'B'} */ (marks[i]);
      if (!(ch in out) || RANK[m] > RANK[out[ch]]) out[ch] = m;
    });
  }
  return out;
}
