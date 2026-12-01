// Çizim tuvali. Koordinatlar 0..1 aralığında tutulur; tuval her boyutta aynı çizimi gösterir.
// Çizen tarafta çizgiler paketlenip onStrokeMsg ile yayınlanır; izleyenler applyRemote ile uygular.
import { createStrokeBatcher, applyStrokeMessage, quantizePoint } from '../lib/strokes.js';

export const LOGICAL_WIDTH = 800;
export const SIZES = [3, 8, 16];
export const PALETTE = ['#1e2a3a', '#ffffff', '#8c96a3', '#e4572e', '#f3a712', '#f7d046', '#3e9c6b', '#9bd36a', '#2f6fdb', '#7fc8f8', '#7b4fd1', '#8a5a3b'];

export class DrawingCanvas {
  /**
   * @param {HTMLCanvasElement} el
   * @param {{ editable: boolean, batchMs?: number, onStrokeMsg?: (event: 'stroke'|'undo'|'clear', payload: any) => void }} opts
   */
  constructor(el, { editable, batchMs = 100, onStrokeMsg }) {
    this.el = el;
    this.ctx = el.getContext('2d');
    this.onStrokeMsg = onStrokeMsg;
    /** @type {import('../lib/strokes.js').Stroke[]} */
    this.list = [];
    this.tool = 'pen';
    this.color = PALETTE[0];
    this.size = 1;
    this.drawing = null;
    this.batcher = createStrokeBatcher({ intervalMs: batchMs, send: (m) => this.onStrokeMsg?.('stroke', m) });
    this.setEditable(editable);

    this.onDown = (e) => this.pointerDown(e);
    this.onMove = (e) => this.pointerMove(e);
    this.onUp = (e) => this.pointerUp(e);
    el.addEventListener('pointerdown', this.onDown);
    el.addEventListener('pointermove', this.onMove);
    el.addEventListener('pointerup', this.onUp);
    el.addEventListener('pointercancel', this.onUp);
    this.observer = new ResizeObserver(() => this.resize());
    this.observer.observe(el);
    this.resize();
  }

  setEditable(b) {
    this.editable = !!b;
    this.el.classList.toggle('editable', this.editable);
    if (!this.editable) this.finishStroke();
  }
  /** @param {'pen'|'eraser'} t */
  setTool(t) { this.tool = t; }
  setColor(c) { this.color = c; this.tool = 'pen'; }
  /** @param {0|1|2} s */
  setSize(s) { this.size = s; }

  /** Çizenin son çizgisini siler ve yayınlar. */
  undo() {
    this.finishStroke();
    const sid = this.batcher.undo();
    if (!sid) return null;
    this.list = this.list.filter((s) => s.sid !== sid);
    this.onStrokeMsg?.('undo', { sid });
    this.redraw();
    return sid;
  }

  /** Tuvali temizler ve yayınlar. */
  clear() {
    this.finishStroke();
    this.batcher.clear();
    this.list = [];
    this.onStrokeMsg?.('clear', {});
    this.redraw();
  }

  /** Yeni tur: yayın yapmadan temizler. */
  reset() {
    this.finishStroke();
    this.batcher.clear();
    this.list = [];
    this.redraw();
  }

  /** @param {'stroke'|'undo'|'clear'|'canvas_sync'} event @param {any} payload */
  applyRemote(event, payload) {
    this.list = applyStrokeMessage(this.list, event, payload);
    this.scheduleRedraw();
  }

  strokes() {
    return this.list.map((s) => ({ ...s, p: s.p.map((pt) => [pt[0], pt[1]]) }));
  }

  destroy() {
    this.finishStroke();
    this.observer.disconnect();
    this.el.removeEventListener('pointerdown', this.onDown);
    this.el.removeEventListener('pointermove', this.onMove);
    this.el.removeEventListener('pointerup', this.onUp);
    this.el.removeEventListener('pointercancel', this.onUp);
  }

  // --- iç işler ---

  point(e) {
    const r = this.el.getBoundingClientRect();
    return quantizePoint((e.clientX - r.left) / r.width, (e.clientY - r.top) / r.height);
  }

  pointerDown(e) {
    if (!this.editable || (e.pointerType === 'mouse' && e.button !== 0)) return;
    if (this.drawing) return; // ikinci parmak / avuç yok sayılır
    e.preventDefault();
    this.pointerId = e.pointerId;
    try { this.el.setPointerCapture(e.pointerId); } catch { /* sentetik olaylarda olmayabilir */ }
    const meta = { c: this.tool === 'eraser' ? '#ffffff' : this.color, w: /** @type {0|1|2} */ (this.size), t: /** @type {'pen'|'eraser'} */ (this.tool) };
    const sid = this.batcher.begin(meta);
    this.drawing = { sid, ...meta, p: [] };
    this.list.push(this.drawing);
    this.addPoint(this.point(e));
  }

  pointerMove(e) {
    if (!this.drawing || e.pointerId !== this.pointerId) return;
    e.preventDefault();
    this.addPoint(this.point(e));
  }

  pointerUp(e) {
    if (!this.drawing || e.pointerId !== this.pointerId) return;
    e.preventDefault();
    this.finishStroke();
  }

  addPoint([x, y]) {
    this.drawing.p.push([x, y]);
    this.batcher.addPoint(x, y);
    this.scheduleRedraw();
  }

  finishStroke() {
    if (!this.drawing) return;
    this.batcher.end();
    this.drawing = null;
  }

  resize() {
    const dpr = window.devicePixelRatio || 1;
    const w = this.el.clientWidth || 800;
    this.el.width = Math.round(w * dpr);
    this.el.height = Math.round(w * 0.75 * dpr);
    this.redraw();
  }

  scheduleRedraw() {
    if (this.raf) return;
    this.raf = requestAnimationFrame(() => { this.raf = 0; this.redraw(); });
  }

  redraw() {
    const { ctx, el } = this;
    const W = el.width;
    const H = el.height;
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, W, H);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    const scale = W / LOGICAL_WIDTH;
    for (const s of this.list) {
      const pts = s.p;
      if (!pts.length) continue;
      ctx.strokeStyle = s.c;
      ctx.fillStyle = s.c;
      ctx.lineWidth = SIZES[s.w] * scale;
      if (pts.length === 1) {
        ctx.beginPath();
        ctx.arc(pts[0][0] * W, pts[0][1] * H, ctx.lineWidth / 2, 0, Math.PI * 2);
        ctx.fill();
        continue;
      }
      ctx.beginPath();
      ctx.moveTo(pts[0][0] * W, pts[0][1] * H);
      for (let i = 1; i < pts.length - 1; i++) {
        const mx = ((pts[i][0] + pts[i + 1][0]) / 2) * W;
        const my = ((pts[i][1] + pts[i + 1][1]) / 2) * H;
        ctx.quadraticCurveTo(pts[i][0] * W, pts[i][1] * H, mx, my);
      }
      const last = pts[pts.length - 1];
      ctx.lineTo(last[0] * W, last[1] * H);
      ctx.stroke();
    }
  }
}
