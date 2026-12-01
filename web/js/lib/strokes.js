// Çizgi paketleme (çizen tarafı) ve çizgi listesini güncelleyen saf fonksiyon
// (izleyen tarafı). Koordinatlar tuvalden bağımsızdır: 0..1 aralığında.

/**
 * @typedef {{ sid: string, c: string, w: 0|1|2, t: 'pen'|'eraser', p: [number, number][] }} Stroke
 * @typedef {Stroke & { end: boolean }} StrokeMsg
 */

/** @param {number} v */
const q = (v) => Math.round(Math.min(1, Math.max(0, v)) * 10000) / 10000;

/** Bir noktayı 0..1 aralığına sıkıştırıp 4 ondalığa yuvarlar (gönderilen değerle aynı). */
export const quantizePoint = (/** @type {number} */ x, /** @type {number} */ y) => /** @type {[number, number]} */ ([q(x), q(y)]);

let sidCounter = 0;
function newSid() {
  sidCounter = (sidCounter + 1) % 1e6;
  return `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}${sidCounter.toString(36)}`;
}

/**
 * @param {{
 *   intervalMs: number,
 *   send: (msg: StrokeMsg) => void,
 *   setTimer?: (fn: () => void, ms: number) => any,
 *   clearTimer?: (h: any) => void,
 * }} opts
 */
export function createStrokeBatcher({ intervalMs, send, setTimer = setTimeout, clearTimer = clearTimeout }) {
  /** @type {Stroke[]} */
  const all = [];
  /** @type {Stroke | null} */
  let current = null;
  /** @type {[number, number][]} */
  let pending = [];
  let timer = null;

  function flush(end) {
    if (timer !== null) {
      clearTimer(timer);
      timer = null;
    }
    if (!current) return;
    if (pending.length === 0 && !end) return;
    const { sid, c, w, t } = current;
    send({ sid, c, w, t, p: pending, end });
    pending = [];
  }

  return {
    /** @param {{c: string, w: 0|1|2, t: 'pen'|'eraser'}} meta */
    begin(meta) {
      if (current) this.end();
      current = { sid: newSid(), c: meta.c, w: meta.w, t: meta.t, p: [] };
      all.push(current);
      return current.sid;
    },
    /** @param {number} x @param {number} y */
    addPoint(x, y) {
      if (!current) return;
      /** @type {[number, number]} */
      const pt = [q(x), q(y)];
      current.p.push(pt);
      pending.push(pt);
      if (timer === null) timer = setTimer(() => { timer = null; flush(false); }, intervalMs);
    },
    end() {
      if (!current) return;
      flush(true);
      current = null;
    },
    /** Silinen çizginin sid değerini döner. */
    undo() {
      if (current) this.end();
      const s = all.pop();
      return s ? s.sid : null;
    },
    clear() {
      if (current) this.end();
      all.length = 0;
    },
    /** @returns {Stroke[]} */
    strokes() {
      return all.map((s) => ({ ...s, p: s.p.slice() }));
    },
  };
}

/**
 * @param {Stroke[]} list
 * @param {'stroke'|'undo'|'clear'|'canvas_sync'} event
 * @param {any} payload
 * @returns {Stroke[]}
 */
export function applyStrokeMessage(list, event, payload) {
  switch (event) {
    case 'stroke': {
      const idx = list.findIndex((s) => s.sid === payload.sid);
      if (idx === -1) {
        return [...list, { sid: payload.sid, c: payload.c, w: payload.w, t: payload.t, p: payload.p.slice() }];
      }
      const next = list.slice();
      next[idx] = { ...next[idx], p: [...next[idx].p, ...payload.p] };
      return next;
    }
    case 'undo':
      return list.filter((s) => s.sid !== payload.sid);
    case 'clear':
      return [];
    case 'canvas_sync':
      return Array.isArray(payload?.strokes) ? payload.strokes.map((s) => ({ ...s, p: s.p.slice() })) : list;
    default:
      return list;
  }
}
