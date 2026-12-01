// Kullanım: node scripts/build-dictionary.mjs <zemberek-tr-dizini> data/dictionary.txt
// Kaynak: Zemberek-NLP (Apache-2.0) master-dictionary.dict ve non-tdk.dict.
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { normalizeWord } from '../web/js/lib/turkish.js';

const [srcDir, outFile] = process.argv.slice(2);
if (!srcDir || !outFile) {
  console.error('Kullanım: node scripts/build-dictionary.mjs <zemberek-tr-dizini> <çıktı>');
  process.exit(1);
}
const SKIP = /P:(Punc|Abbrv|Num|Dup)|Prop/;
const NOMINAL = /^\[?\s*(P:(Noun|Adj))?/; // etiketsiz girişler isim sayılır
const words = new Set();
/** @type {{w: string, inverse: boolean}[]} */
const nominalBases = [];
/** @type {string[]} */
const verbStems = [];

// --- Türkçe düzenli türetmeler -------------------------------------------
// Zemberek sözlüğü yalnızca kökleri içerir; -CI, -LIK, -MA, -ICI ile türeyen
// kelimeleri (FIRINCI, TUZLUK, YÜZME, YAZICI) biçimbilim üretir. TDK'de bunlar
// ayrı madde olduğundan, tahmin doğrulaması için burada üretilir.
const VOWELS = 'AEIİOÖUÜ';
const BACK = 'AIOU';
const VOICELESS = 'FSTKÇŞHP';
/** @param {string} w */
const lastVowel = (w) => { const a = [...w]; for (let i = a.length - 1; i >= 0; i--) if (VOWELS.includes(a[i])) return a[i]; return null; };
/** @param {string} v */
const iVowel = (v) => ({ A: 'I', I: 'I', E: 'İ', İ: 'İ', O: 'U', U: 'U', Ö: 'Ü', Ü: 'Ü' })[v];
/** @param {string} v */
const aVowel = (v) => (BACK.includes(v) ? 'A' : 'E');
const FRONT_OF = { A: 'E', I: 'İ', O: 'Ö', U: 'Ü' };
/** @param {string} w @param {boolean} [inverse] saat, hal gibi ters uyumlu kökler */
function derivations(w, inverse = false) {
  let v = lastVowel(w);
  if (v && inverse) v = FRONT_OF[v] ?? v;
  if (!v) return [];
  const last = [...w].at(-1);
  const c = VOICELESS.includes(last) ? 'Ç' : 'C';
  const i = iVowel(v);
  return [w + c + i, w + 'L' + i + 'K'];
}
/** @param {string} stem fiil kökü (MEK/MAK olmadan) */
function verbDerivations(stem) {
  const v = lastVowel(stem);
  if (!v) return [];
  const i = iVowel(v);
  const endsVowel = VOWELS.includes([...stem].at(-1));
  return [stem + 'M' + aVowel(v), stem + (endsVowel ? 'Y' : '') + i + 'C' + i];
}
for (const name of ['master-dictionary.dict', 'non-tdk.dict']) {
  for (const raw of readFileSync(join(srcDir, name), 'utf8').split('\n')) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const bracket = line.indexOf('[');
    const head = (bracket >= 0 ? line.slice(0, bracket) : line).trim();
    const attrs = bracket >= 0 ? line.slice(bracket) : '';
    if (SKIP.test(attrs) || head.includes(' ')) continue;
    const w = normalizeWord(head);
    if (!w) continue;
    const n = [...w].length;
    if (n >= 4 && n <= 7) words.add(w);
    if (/(MEK|MAK)$/.test(w) && !/P:(Noun|Adj)/.test(attrs)) verbStems.push(w.slice(0, -3));
    if (!attrs || NOMINAL.test(attrs) && !/P:(Adv|Conj|Det|Interj|Postp|Pron|Ques|Verb)/.test(attrs)) {
      nominalBases.push({ w, inverse: attrs.includes('InverseHarmony') });
    }
  }
}
for (const d of [...nominalBases.flatMap((b) => derivations(b.w, b.inverse)), ...verbStems.flatMap(verbDerivations)]) {
  const n = [...d].length;
  if (n >= 4 && n <= 7) words.add(d);
}
const sorted = [...words].sort();
writeFileSync(outFile, sorted.join('\n') + '\n');
console.log(`${sorted.length} kelime yazıldı → ${outFile}`);
