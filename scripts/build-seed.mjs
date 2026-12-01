// data/dictionary.txt ve data/word_pool.csv → supabase/seed/*.sql
// Her dosya en fazla 2000 satır ekler; Supabase'e parça parça yüklenir.
import { readFileSync, writeFileSync, readdirSync, unlinkSync, mkdirSync } from 'node:fs';

const root = new URL('../', import.meta.url);
const seedDir = new URL('supabase/seed/', root);
mkdirSync(seedDir, { recursive: true });
for (const f of readdirSync(seedDir)) if (/^(dictionary_\d+|word_pool)\.sql$/.test(f)) unlinkSync(new URL(f, seedDir));

const esc = (s) => s.replaceAll("'", "''");
const CHUNK = 2000;

const dict = readFileSync(new URL('data/dictionary.txt', root), 'utf8').split('\n').filter(Boolean);
for (let i = 0; i * CHUNK < dict.length; i++) {
  const part = dict.slice(i * CHUNK, (i + 1) * CHUNK);
  const sql = `insert into private.dictionary(word) values\n${part.map((w) => `('${esc(w)}')`).join(',\n')}\non conflict do nothing;\n`;
  writeFileSync(new URL(`dictionary_${String(i + 1).padStart(2, '0')}.sql`, seedDir), sql);
}

const pool = readFileSync(new URL('data/word_pool.csv', root), 'utf8').trim().split('\n').slice(1).map((l) => l.split(','));
const poolSql = `insert into private.word_pool(word, category, difficulty) values\n${pool
  .map(([w, c, d]) => `('${esc(w)}','${esc(c)}',${Number(d)})`)
  .join(',\n')}\non conflict (word) do update set category = excluded.category, difficulty = excluded.difficulty;\n`;
writeFileSync(new URL('word_pool.sql', seedDir), poolSql);
console.log(`sözlük: ${dict.length} kelime, ${Math.ceil(dict.length / CHUNK)} dosya; havuz: ${pool.length} kelime`);
