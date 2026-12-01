import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { normalizeWord, TR_LETTERS, keyToLetter, KEYBOARD_ROWS } from '../web/js/lib/turkish.js';

const vectors = JSON.parse(readFileSync(new URL('./vectors/turkish.json', import.meta.url), 'utf8'));

test('normalizeWord matches every vector', () => {
  for (const v of vectors) assert.equal(normalizeWord(v.in), v.out, JSON.stringify(v.in));
});

test('TR_LETTERS has 29 unique letters without Q W X', () => {
  const letters = [...TR_LETTERS];
  assert.equal(letters.length, 29);
  assert.equal(new Set(letters).size, 29);
  for (const bad of ['Q', 'W', 'X']) assert.ok(!letters.includes(bad));
});

test('keyToLetter maps Turkish keys', () => {
  const cases = { i: 'İ', 'ı': 'I', I: 'I', 'İ': 'İ', 'ş': 'Ş', q: null, w: null, x: null, '1': null, Enter: null, ' ': null };
  for (const [k, v] of Object.entries(cases)) assert.equal(keyToLetter(k), v, k);
});

test('keyToLetter handles circumflex keys', () => {
  assert.equal(keyToLetter('â'), 'A');
  assert.equal(keyToLetter('î'), 'İ');
});

test('KEYBOARD_ROWS covers exactly TR_LETTERS', () => {
  const flat = KEYBOARD_ROWS.flat().sort();
  assert.deepEqual(flat, [...TR_LETTERS].sort());
});

test('pasted text is normalized for guesses', () => {
  assert.equal(normalizeWord('kâğıt'), 'KAĞIT');
  assert.equal(normalizeWord('  istanbul  '), 'İSTANBUL');
});
