import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createTickScheduler } from '../web/js/lib/tick-scheduler.js';

function timers() {
  let now = 0;
  const list = [];
  return {
    setTimer: (fn, ms) => list.push({ at: now + ms, fn }),
    advance: async (ms) => {
      now += ms;
      for (;;) {
        const due = list.filter((t) => t.at <= now).sort((a, b) => a.at - b.at)[0];
        if (!due) break;
        list.splice(list.indexOf(due), 1);
        await due.fn();
        await Promise.resolve();
      }
    },
  };
}

test('same key runs once while it is in flight or cooling down', async () => {
  const t = timers();
  let runs = 0;
  const s = createTickScheduler({ run: async () => { runs++; }, jitterMs: 0, retryMs: 3000, setTimer: t.setTimer, random: () => 0 });
  s.schedule('k'); s.schedule('k'); s.schedule('k');
  await t.advance(0);
  assert.equal(runs, 1);
  s.schedule('k');
  await t.advance(1000);
  assert.equal(runs, 1, 'still cooling down');
});

test('a failed tick is retried after the cooldown', async () => {
  const t = timers();
  let runs = 0;
  const s = createTickScheduler({ run: async () => { runs++; throw new Error('ağ'); }, jitterMs: 0, retryMs: 3000, setTimer: t.setTimer, random: () => 0 });
  s.schedule('k');
  await t.advance(0);
  await t.advance(3000);
  s.schedule('k');
  await t.advance(0);
  assert.equal(runs, 2);
});

test('a tick that landed early can run again after the cooldown', async () => {
  const t = timers();
  let runs = 0;
  const s = createTickScheduler({ run: async () => { runs++; }, jitterMs: 0, retryMs: 3000, setTimer: t.setTimer, random: () => 0 });
  s.schedule('end');
  await t.advance(0);
  await t.advance(3000);
  s.schedule('end');
  await t.advance(0);
  assert.equal(runs, 2);
});
