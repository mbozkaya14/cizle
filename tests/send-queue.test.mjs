import { test } from 'node:test';
import assert from 'node:assert/strict';
import { createSendQueue } from '../web/js/lib/send-queue.js';

test('messages sent before the channel exists are delivered once it is ready', () => {
  const q = createSendQueue();
  q.send('canvas_sync_request', { a: 1 });
  q.send('reaction', { emoji: '👏' });
  const got = [];
  q.ready({ send: (ev, p) => got.push([ev, p]) });
  assert.deepEqual(got, [['canvas_sync_request', { a: 1 }], ['reaction', { emoji: '👏' }]]);
  q.send('stroke', { sid: 'x' });
  assert.equal(got.length, 3);
});

test('queue keeps only the newest messages when it overflows', () => {
  const q = createSendQueue(3);
  for (let i = 0; i < 5; i++) q.send('stroke', { i });
  const got = [];
  q.ready({ send: (ev, p) => got.push(p.i) });
  assert.deepEqual(got, [2, 3, 4]);
});
