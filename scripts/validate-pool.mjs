// Kullanım:
//   node scripts/validate-pool.mjs build   → scripts/pool-source.txt'ten data/word_pool.csv üretir
//   node scripts/validate-pool.mjs         → data/word_pool.csv dosyasını doğrular
// Sözlükte olmayan, 4–7 harf dışındaki ya da tekrar eden kelimeler elenir (build) veya
// hata olarak raporlanır (doğrulama; çıkış kodu 1).
import { readFileSync, writeFileSync } from 'node:fs';
import { normalizeWord } from '../web/js/lib/turkish.js';

const CATEGORIES = ['hayvan', 'yiyecek', 'esya', 'meslek', 'doga', 'ulasim', 'spor', 'mekan', 'giyim', 'vucut', 'muzik', 'teknoloji'];
const root = new URL('../', import.meta.url);
const dict = new Set(readFileSync(new URL('data/dictionary.txt', root), 'utf8').split('\n').filter(Boolean));
const okLen = (w) => { const n = [...w].length; return n >= 4 && n <= 7; };

if (process.argv[2] === 'build') {
  const seen = new Set();
  const rows = [];
  const dropped = [];
  for (const raw of readFileSync(new URL('scripts/pool-source.txt', root), 'utf8').split('\n')) {
    const m = raw.match(/^(\w+) ([123]):(.*)$/);
    if (!m) continue;
    const [, category, difficulty, rest] = m;
    if (!CATEGORIES.includes(category)) throw new Error(`bilinmeyen kategori: ${category}`);
    for (const token of rest.trim().split(/\s+/)) {
      const w = normalizeWord(token);
      if (!w || !okLen(w) || !dict.has(w)) { dropped.push(token); continue; }
      if (seen.has(w)) continue;
      seen.add(w);
      rows.push(`${w},${category},${difficulty}`);
    }
  }
  writeFileSync(new URL('data/word_pool.csv', root), ['word,category,difficulty', ...rows].join('\n') + '\n');
  const per = [1, 2, 3].map((d) => rows.filter((r) => r.endsWith(`,${d}`)).length);
  console.log(`${rows.length} kelime yazıldı (zorluk 1/2/3: ${per.join('/')}); elenen ${dropped.length}`);
  if (process.env.SHOW_DROPPED) console.log(dropped.join(' '));
} else {
  const lines = readFileSync(new URL('data/word_pool.csv', root), 'utf8').trim().split('\n');
  let errors = 0;
  const seen = new Set();
  lines.slice(1).forEach((line, i) => {
    const [w, c, d] = line.split(',');
    const problems = [];
    if (normalizeWord(w) !== w) problems.push('normalleştirilmemiş');
    if (!okLen(w)) problems.push('uzunluk');
    if (!dict.has(w)) problems.push('sözlükte yok');
    if (!CATEGORIES.includes(c)) problems.push('kategori');
    if (!['1', '2', '3'].includes(d)) problems.push('zorluk');
    if (seen.has(w)) problems.push('tekrar');
    seen.add(w);
    if (problems.length) { errors++; console.error(`satır ${i + 2}: ${line} → ${problems.join(', ')}`); }
  });
  if (errors) process.exit(1);
  console.log(`${lines.length - 1} satır geçerli`);
}
