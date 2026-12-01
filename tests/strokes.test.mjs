import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createStrokeBatcher, applyStrokeMessage } from '../web/js/lib/strokes.js';

function fakeTimers() {
  /** @type {Array<() => void>} */
  let pending = [];
  return {
    setTimer: (fn) => { pending.push(fn); return pending.length; },
    clearTimer: () => { pending = []; },
    fire: () => { const p = pending; pending = []; p.forEach((f) => f()); },
  };
}

test('batcher sends at most one message per interval', () => {
  const t = fakeTimers();
  const sent = [];
  const b = createStrokeBatcher({ intervalMs: 100, send: (m) => sent.push(m), setTimer: t.setTimer, clearTimer: t.clearTimer });
  b.begin({ c: '#000000', w: 1, t: 'pen' });
  for (let i = 0; i < 10; i++) b.addPoint(i / 20, i / 20);
  assert.equal(sent.length, 0);
  t.fire();
  assert.equal(sent.length, 1);
  assert.equal(sent[0].p.length, 10);
  assert.equal(sent[0].end, false);
});

test('end flushes immediately with end:true', () => {
  const t = fakeTimers();
  const sent = [];
  const b = createStrokeBatcher({ intervalMs: 100, send: (m) => sent.push(m), setTimer: t.setTimer, clearTimer: t.clearTimer });
  const sid = b.begin({ c: '#ff0000', w: 2, t: 'pen' });
  b.addPoint(0.1, 0.2);
  b.end();
  assert.equal(sent.length, 1);
  assert.deepEqual(sent[0], { sid, c: '#ff0000', w: 2, t: 'pen', p: [[0.1, 0.2]], end: true });
  assert.equal(b.strokes().length, 1);
});

test('points are clamped to 0..1 and rounded to 4 decimals', () => {
  const t = fakeTimers();
  const sent = [];
  const b = createStrokeBatcher({ intervalMs: 100, send: (m) => sent.push(m), setTimer: t.setTimer, clearTimer: t.clearTimer });
  b.begin({ c: '#000000', w: 0, t: 'pen' });
  b.addPoint(1.23456, -0.2);
  b.addPoint(0.123456, 0.987654);
  b.end();
  assert.deepEqual(sent[0].p, [[1, 0], [0.1235, 0.9877]]);
});

test('applyStrokeMessage appends points to existing sid', () => {
  let list = applyStrokeMessage([], 'stroke', { sid: 'a', c: '#000', w: 0, t: 'pen', p: [[0, 0]], end: false });
  list = applyStrokeMessage(list, 'stroke', { sid: 'a', c: '#000', w: 0, t: 'pen', p: [[1, 1]], end: true });
  assert.equal(list.length, 1);
  assert.deepEqual(list[0].p, [[0, 0], [1, 1]]);
});

test('applyStrokeMessage undo removes only that sid', () => {
  let list = applyStrokeMessage([], 'stroke', { sid: 'a', c: '#000', w: 0, t: 'pen', p: [[0, 0]], end: true });
  list = applyStrokeMessage(list, 'stroke', { sid: 'b', c: '#000', w: 0, t: 'pen', p: [[0, 0]], end: true });
  const before = list;
  list = applyStrokeMessage(list, 'undo', { sid: 'a' });
  assert.deepEqual(list.map((s) => s.sid), ['b']);
  assert.equal(before.length, 2, 'input list must not be mutated');
});

test('applyStrokeMessage clear empties', () => {
  const list = applyStrokeMessage([{ sid: 'a', c: '#000', w: 0, t: 'pen', p: [] }], 'clear', {});
  assert.deepEqual(list, []);
});

test('applyStrokeMessage canvas_sync replaces list', () => {
  const incoming = [{ sid: 'z', c: '#111', w: 1, t: 'eraser', p: [[0.5, 0.5]] }];
  const list = applyStrokeMessage([{ sid: 'a', c: '#000', w: 0, t: 'pen', p: [] }], 'canvas_sync', { strokes: incoming });
  assert.deepEqual(list, incoming);
});
