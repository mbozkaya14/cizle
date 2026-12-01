import { test } from 'node:test';
import assert from 'node:assert/strict';
import { errorCode } from '../web/js/net/errors.js';

test('errorCode maps server error codes', () => {
  assert.equal(errorCode({ code: 'P0001', message: 'ROOM_FULL' }, 400), 'ROOM_FULL');
});
test('errorCode maps network and 5xx to SERVER_UNAVAILABLE', () => {
  assert.equal(errorCode({ message: 'TypeError: Failed to fetch' }, 0), 'SERVER_UNAVAILABLE');
  assert.equal(errorCode({ message: 'x' }, 540), 'SERVER_UNAVAILABLE');
  assert.equal(errorCode({ message: 'x' }, 503), 'SERVER_UNAVAILABLE');
});
test('errorCode maps auth errors', () => {
  assert.equal(errorCode({ message: 'JWT expired', code: 'PGRST301' }, 401), 'NOT_AUTHENTICATED');
});
test('errorCode falls back to UNKNOWN', () => {
  assert.equal(errorCode({ code: 'P0001', message: 'some text' }, 400), 'UNKNOWN');
});
