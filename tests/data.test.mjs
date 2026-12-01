import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { normalizeWord } from '../web/js/lib/turkish.js';

const root = new URL('../', import.meta.url);
const read = (p) => readFileSync(new URL(p, root), 'utf8');
const dict = read('data/dictionary.txt').split('\n').filter(Boolean);
const dictSet = new Set(dict);
const poolRows = read('data/word_pool.csv').trim().split('\n');
const CATEGORIES = ['hayvan', 'yiyecek', 'esya', 'meslek', 'doga', 'ulasim', 'spor', 'mekan', 'giyim', 'vucut', 'muzik', 'teknoloji'];
const pool = poolRows.slice(1).map((line) => {
  const [word, category, difficulty] = line.split(',');
  return { word, category, difficulty: Number(difficulty) };
});

test('dictionary is normalized, sorted, unique, length 4..7, size >= 12000', () => {
  assert.ok(dict.length >= 12000, `size ${dict.length}`);
  assert.equal(new Set(dict).size, dict.length);
  const sorted = dict.slice().sort();
  assert.deepEqual(dict, sorted);
  for (const w of dict) {
    assert.equal(normalizeWord(w), w, w);
    const n = [...w].length;
    assert.ok(n >= 4 && n <= 7, w);
  }
});

test('dictionary contains common words', () => {
  for (const w of ['KALEM', 'KEDİ', 'ELMA', 'KİTAP', 'MASA', 'ARABA', 'OKUL']) assert.ok(dictSet.has(w), w);
});

test('dictionary contains productive derivations', () => {
  for (const w of ['BALIKÇI', 'FIRINCI', 'SAATÇİ', 'TUZLUK', 'GÖZLÜK', 'YÜZME', 'YAZICI', 'SÜRÜCÜ', 'OKUYUCU']) assert.ok(dictSet.has(w), w);
});

test('pool rows are valid', () => {
  assert.equal(poolRows[0], 'word,category,difficulty');
  for (const r of pool) {
    assert.equal(normalizeWord(r.word), r.word, r.word);
    const n = [...r.word].length;
    assert.ok(n >= 4 && n <= 7, r.word);
    assert.ok(dictSet.has(r.word), `not in dictionary: ${r.word}`);
    assert.ok(CATEGORIES.includes(r.category), `${r.word}: ${r.category}`);
    assert.ok([1, 2, 3].includes(r.difficulty), `${r.word}: ${r.difficulty}`);
  }
});

test('pool has >= 1500 unique words and >= 300 per difficulty', () => {
  const words = pool.map((r) => r.word);
  assert.equal(new Set(words).size, words.length, 'duplicate words');
  assert.ok(words.length >= 1500, `pool size ${words.length}`);
  for (const d of [1, 2, 3]) {
    const n = pool.filter((r) => r.difficulty === d).length;
    assert.ok(n >= 300, `difficulty ${d}: ${n}`);
  }
});

test('seed files contain every dictionary and pool word', () => {
  const dir = new URL('supabase/seed/', root);
  const files = readdirSync(dir);
  const dictSql = files.filter((f) => f.startsWith('dictionary_')).map((f) => readFileSync(new URL(f, dir), 'utf8')).join('\n');
  const poolSql = readFileSync(new URL('word_pool.sql', dir), 'utf8');
  for (const w of dict) assert.ok(dictSql.includes(`('${w}')`), w);
  for (const r of pool) assert.ok(poolSql.includes(`('${r.word}','${r.category}',${r.difficulty})`), r.word);
});
