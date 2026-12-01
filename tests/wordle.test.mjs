import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { evaluateGuess, mergeKeyStates } from '../web/js/lib/wordle.js';

const vectors = JSON.parse(readFileSync(new URL('./vectors/wordle.json', import.meta.url), 'utf8'));

test('evaluateGuess matches every vector', () => {
  for (const v of vectors) assert.equal(evaluateGuess(v.secret, v.guess), v.pattern, `${v.secret}/${v.guess}`);
});

test('evaluateGuess throws on length mismatch', () => {
  assert.throws(() => evaluateGuess('KALEM', 'KEDİ'));
});

test('mergeKeyStates prefers G over Y over B', () => {
  const s = mergeKeyStates([
    { guess: 'KALEM', pattern: 'BYBBB' },
    { guess: 'MASAL', pattern: 'BGBYB' },
    { guess: 'ELMAS', pattern: 'YBBBB' },
  ]);
  assert.equal(s['A'], 'G');
  assert.equal(s['K'], 'B');
  assert.equal(s['L'], 'B');
  assert.equal(s['E'], 'Y');
  assert.equal(s['M'], 'B');
  assert.equal(s['S'], 'B');
});
