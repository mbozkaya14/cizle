import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createRoomStore } from '../web/js/state/room-store.js';

function deferred() {
  let resolve;
  const promise = new Promise((r) => { resolve = r; });
  return { promise, resolve };
}

function fakeFetcher() {
  const calls = [];
  return {
    calls,
    fetchState: () => { const d = deferred(); calls.push(d); return d.promise; },
  };
}

const fakeClock = () => ({ syncs: 0, async sync() { this.syncs++; } });

test('concurrent refresh calls coalesce into one fetch plus one trailing', async () => {
  const f = fakeFetcher();
  const store = createRoomStore({ fetchState: f.fetchState, clock: fakeClock(), onChange() {} });
  const p1 = store.refresh();
  store.refresh();
  store.refresh();
  assert.equal(f.calls.length, 1);
  f.calls[0].resolve({ version: 1 });
  await new Promise((r) => setImmediate(r));
  assert.equal(f.calls.length, 2, 'one trailing fetch');
  f.calls[1].resolve({ version: 2 });
  await p1;
  assert.equal(f.calls.length, 2);
  assert.equal(store.state.version, 2);
});

test('older version is ignored', async () => {
  const f = fakeFetcher();
  const seen = [];
  const store = createRoomStore({ fetchState: f.fetchState, clock: fakeClock(), onChange: (s) => seen.push(s.version) });
  const a = store.refresh();
  f.calls[0].resolve({ version: 5 });
  await a;
  const b = store.refresh();
  f.calls[1].resolve({ version: 3 });
  await b;
  assert.equal(store.state.version, 5);
  assert.deepEqual(seen, [5]);
});

test('handleStateChanged skips when version not newer', async () => {
  const f = fakeFetcher();
  const store = createRoomStore({ fetchState: f.fetchState, clock: fakeClock(), onChange() {} });
  const a = store.refresh();
  f.calls[0].resolve({ version: 7 });
  await a;
  store.handleStateChanged(7);
  store.handleStateChanged(6);
  assert.equal(f.calls.length, 1);
  store.handleStateChanged(8);
  assert.equal(f.calls.length, 2);
});

test('resume triggers clock sync and refresh', async () => {
  const f = fakeFetcher();
  const clock = fakeClock();
  const store = createRoomStore({ fetchState: f.fetchState, clock, onChange() {} });
  const p = store.resume();
  assert.equal(f.calls.length, 1);
  f.calls[0].resolve({ version: 1 });
  await p;
  assert.equal(clock.syncs, 1);
});

test('fetch error does not wedge the store', async () => {
  let n = 0;
  const store = createRoomStore({
    fetchState: async () => { n++; if (n === 1) throw new Error('ağ'); return { version: 1 }; },
    clock: fakeClock(), onChange() {},
  });
  await assert.rejects(store.refresh());
  await store.refresh();
  assert.equal(store.state.version, 1);
});
