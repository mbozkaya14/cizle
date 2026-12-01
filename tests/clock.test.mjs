import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createClock } from '../web/js/lib/clock.js';

test('sync picks offset from lowest-RTT sample', async () => {
  // Sunucu saati yerelden 5000 ms ileride. Her örnek farklı RTT'ye sahip,
  // RTT'si yüksek örnekler asimetrik gecikmeyle yanlış offset üretir.
  let local = 1000;
  const rtts = [400, 40, 200];
  const asym = [300, 20, 150]; // isteğin sunucuya varış süresi
  let i = 0;
  const clock = createClock(async () => {
    const k = i++;
    const serverAt = local + asym[k] + 5000;
    local += rtts[k];
    return serverAt;
  }, () => local);
  await clock.sync(3);
  // 40 ms'lik örnek: gidiş 20, dönüş 20 → gerçek offset 5000.
  assert.ok(Math.abs(clock.offsetMs - 5000) <= 1, `offset ${clock.offsetMs}`);
});

test('remainingMs clamps at zero and uses offset', async () => {
  let local = 1000;
  const clock = createClock(async () => local + 5000, () => local);
  await clock.sync(1);
  assert.equal(clock.offsetMs, 5000);
  assert.equal(clock.remainingMs(new Date(10000).toISOString()), 4000);
  assert.equal(clock.remainingMs(new Date(2000).toISOString()), 0);
  assert.equal(clock.serverNow(), 6000);
});
