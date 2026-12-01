// tests/vectors/*.json → tests/sql/vectors.test.sql (JS ve SQL aynı vakalarla test edilir)
import { readFileSync, writeFileSync } from 'node:fs';
const root = new URL('../', import.meta.url);
const tr = JSON.parse(readFileSync(new URL('tests/vectors/turkish.json', root), 'utf8'));
const wd = JSON.parse(readFileSync(new URL('tests/vectors/wordle.json', root), 'utf8'));
const lit = (v) => (v === null ? 'null::text' : `'${v.replaceAll("'", "''")}'`);
const lines = ['-- ÜRETİLMİŞ DOSYA: node scripts/build-sql-vectors.mjs', 'begin;'];
tr.forEach((v, i) => lines.push(`select test.eq(private.normalize_word(${lit(v.in)}), ${lit(v.out)}, 'normalize #${i} ${JSON.stringify(v.in).replaceAll("'", "''")}');`));
wd.forEach((v) => lines.push(`select test.eq(private.evaluate_guess(${lit(v.secret)}, ${lit(v.guess)}), ${lit(v.pattern)}, 'evaluate ${v.secret}/${v.guess}');`));
lines.push('rollback;', '');
writeFileSync(new URL('tests/sql/vectors.test.sql', root), lines.join('\n'));
console.log(`${tr.length + wd.length} vaka yazıldı`);
