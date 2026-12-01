// Oyun ekranı: tuval, kelime kutucukları, süre, tahminler, klavye, oyuncular.
import { frag, esc } from './dom.js';
import { DrawingCanvas, PALETTE, SIZES } from './canvas.js';
import { createKeyboard } from './keyboard.js';
import { keyToLetter, normalizeWord } from '../lib/turkish.js';
import { mergeKeyStates } from '../lib/wordle.js';
import { CLIENT_CFG } from '../config.js';
import { createTickScheduler } from '../lib/tick-scheduler.js';
import { DIFFICULTY, GUESS_REASONS, errorText } from './messages.js';
import { toast } from './toast.js';

const REACTIONS = ['👏', '😂', '🤔', '🔥'];
const MAX_ATTEMPTS = 6;
const CHOOSE_MS = 15000;
const REVEAL_MS = 6000;

/** @param {HTMLElement} container @param {any} ctx */
export function mountGame(container, ctx) {
  const { api, me, clock, sound } = ctx;
  container.append(frag(`
    <section class="game">
      <div class="left">
        <div class="status-line">
          <span class="who" data-ref="who"></span>
          <span class="muted" data-ref="turnno"></span>
        </div>
        <div class="timer" data-ref="timerbar" data-testid="timer" role="timer" aria-live="off"><div></div></div>
        <div class="canvas-wrap">
          <canvas data-testid="canvas" aria-label="Çizim alanı"></canvas>
          <div class="overlay" data-ref="overlay" hidden></div>
        </div>
        <div class="sheet players-box">
          <div class="inline" style="justify-content:space-between;align-items:baseline">
            <h2>Oyuncular</h2><span class="muted" data-ref="target"></span>
          </div>
          <ul class="player-list" data-ref="players"></ul>
          <div class="inline" style="justify-content:space-between;align-items:center;margin-top:0.5rem">
            <div class="reactions">${REACTIONS.map((r) => `<button type="button" data-react="${r}" data-testid="reaction-${r}" aria-label="Tepki ${r}">${r}</button>`).join('')}</div>
            <button class="btn quiet small" type="button" data-act="leave">Odadan çık</button>
          </div>
        </div>
      </div>
      <div class="right">
        <div class="secret" data-ref="secret" hidden></div>
        <div class="toolbar" data-ref="toolbar" hidden></div>
        <div class="banner" data-ref="watcher" data-testid="watcher-banner" hidden>Bu kelime senin! Bu tur izliyorsun. Bulan herkes sana +1 puan kazandırır.</div>
        <div class="slots" data-ref="slots" data-testid="slots" aria-label="Kelimenin harfleri"></div>
        <div data-ref="guessarea">
          <div class="guesses" data-ref="guesses"></div>
          <p class="guess-msg" data-ref="msg" role="status" aria-live="polite"></p>
          <div data-ref="kbd"></div>
        </div>
      </div>
    </section>`));
  const root = /** @type {HTMLElement} */ (container.querySelector('.game'));

  const ref = (n) => /** @type {HTMLElement} */ (container.querySelector(`[data-ref="${n}"]`));
  const canvasEl = /** @type {HTMLCanvasElement} */ (container.querySelector('canvas'));
  const canvas = new DrawingCanvas(canvasEl, {
    editable: false,
    batchMs: CLIENT_CFG.strokeBatchMs,
    onStrokeMsg: (ev, payload) => ctx.send(ev, payload),
  });
  const keyboard = createKeyboard(ref('kbd'), onKey);

  let state = null;
  let turnId = null;
  let phase = null;
  let draft = '';
  let pending = false;
  let toolColor = PALETTE[0];
  let toolSize = 1;
  let tool = 'pen';
  let alive = true;
  const ticker = createTickScheduler({
    run: () => api.tick(me.roomId).then(() => ctx.store.refresh()),
    jitterMs: CLIENT_CFG.tickJitterMs,
  });
  const bubbles = new Map();
  let raf = 0;

  // --- yardımcılar ---
  const turn = () => state?.turn;
  const isDrawer = () => !!state?.me.is_drawer;
  const isWatcher = () => !!state?.me.is_watcher;
  const nameOf = (id) => state?.players.find((p) => p.id === id)?.nickname ?? 'Biri';
  const wordLen = () => turn()?.word_length ?? 0;
  const canGuess = () => {
    const t = turn();
    return !!t && t.phase === 'drawing' && !isDrawer() && !isWatcher() && !state.me.solved
      && (state.me.attempts_left ?? 0) > 0 && clock.remainingMs(t.drawing_deadline) > 0;
  };
  const setMsg = (text, shake = false) => {
    const m = ref('msg');
    m.textContent = text;
    if (shake) {
      const row = ref('guesses').querySelector('.current');
      row?.classList.remove('shake');
      void row?.offsetWidth;
      row?.classList.add('shake');
    }
  };

  // --- giriş ---
  function onKey(key) {
    if (!canGuess() || pending) return;
    if (key === 'ENTER') return submit();
    if (key === 'BACK') { draft = [...draft].slice(0, -1).join(''); setMsg(''); return renderGuesses(); }
    if ([...draft].length < wordLen()) { draft += key; renderGuesses(); }
  }

  const onKeyDown = (e) => {
    const tag = /** @type {HTMLElement} */ (e.target).tagName;
    if (tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || e.ctrlKey || e.metaKey || e.altKey) return;
    if (e.key === 'Enter') { if (canGuess()) { e.preventDefault(); onKey('ENTER'); } return; }
    if (e.key === 'Backspace') { if (canGuess()) { e.preventDefault(); onKey('BACK'); } return; }
    const l = keyToLetter(e.key);
    if (l) onKey(l);
  };
  const onPaste = (e) => {
    if (!canGuess()) return;
    const w = normalizeWord(e.clipboardData?.getData('text') ?? '');
    if (w) { draft = [...w].slice(0, wordLen()).join(''); renderGuesses(); }
  };
  document.addEventListener('keydown', onKeyDown);
  document.addEventListener('paste', onPaste);

  async function submit() {
    const n = wordLen();
    if ([...draft].length !== n) { setMsg(GUESS_REASONS.LENGTH(n), true); return; }
    pending = true;
    keyboard.setEnabled(false);
    const guess = draft;
    try {
      const r = await api.submitGuess(turnId, guess);
      if (r.status === 'invalid') {
        setMsg((GUESS_REASONS[r.reason] ?? GUESS_REASONS.NOT_A_WORD)(n), true);
      } else {
        state.me.guesses = [...state.me.guesses, { guess, pattern: r.pattern }];
        state.me.attempts_left = r.attempts_left;
        if (r.solved) { state.me.solved = true; setMsg(`Buldun! +${r.points} puan`); sound.solved(); }
        else setMsg(r.attempts_left > 0 ? `${r.attempts_left} hakkın kaldı` : 'Hakların bitti. Kelime tur sonunda görünecek.');
        draft = '';
        renderGuesses();
        ctx.store.refresh().catch(() => {});
      }
    } catch (e) {
      setMsg(errorText(e));
    } finally {
      pending = false;
      keyboard.setEnabled(canGuess());
    }
  }

  // --- tıklamalar ---
  root.addEventListener('click', (e) => {
    const t = /** @type {HTMLElement} */ (e.target);
    const react = t.closest('[data-react]')?.getAttribute('data-react');
    if (react) { ctx.send('reaction', { emoji: react }); showBubble(me.playerId, react); return; }
    const opt = t.closest('[data-option]')?.getAttribute('data-option');
    if (opt != null) {
      const buttons = [...root.querySelectorAll('[data-option]')];
      if (buttons.some((b) => /** @type {HTMLButtonElement} */ (b).disabled)) return;
      buttons.forEach((b) => { /** @type {HTMLButtonElement} */ (b).disabled = true; });
      api.chooseWord(turnId, Number(opt)).then(() => ctx.store.refresh()).catch((err) => {
        buttons.forEach((b) => { /** @type {HTMLButtonElement} */ (b).disabled = false; });
        toast(errorText(err));
      });
      return;
    }
    const act = t.closest('[data-act]')?.getAttribute('data-act');
    if (act === 'leave') ctx.leave();
    if (act === 'undo') canvas.undo();
    if (act === 'clear') canvas.clear();
    if (act === 'eraser') { tool = tool === 'eraser' ? 'pen' : 'eraser'; canvas.setTool(/** @type {any} */ (tool)); renderToolbar(); }
    const color = t.closest('[data-color]')?.getAttribute('data-color');
    if (color) { toolColor = color; tool = 'pen'; canvas.setColor(color); renderToolbar(); }
    const size = t.closest('[data-size]')?.getAttribute('data-size');
    if (size != null) { toolSize = Number(size); canvas.setSize(/** @type {any} */ (toolSize)); renderToolbar(); }
  });

  // --- kanal olayları ---
  const off = ctx.onEvent((ev, p) => {
    const t = turn();
    if (!t) return;
    const fromDrawer = p.pid && p.pid === t.drawer_player_id;
    if ((ev === 'stroke' || ev === 'undo' || ev === 'clear') && fromDrawer && !isDrawer()) canvas.applyRemote(ev, p);
    else if (ev === 'canvas_sync_request' && isDrawer()) ctx.send('canvas_sync', { turn_id: turnId, strokes: canvas.strokes() });
    else if (ev === 'canvas_sync' && fromDrawer && !isDrawer() && p.turn_id === turnId) canvas.applyRemote('canvas_sync', p);
    else if (ev === 'guess_pattern') {
      const list = (state.patterns[p.player_id] ??= []);
      if (list.length < p.attempt) list[p.attempt - 1] = p.pattern;
      renderPlayers();
    } else if (ev === 'player_solved' && p.player_id !== me.playerId) {
      sound.solved();
      toast(`🎉 ${nameOf(p.player_id)} buldu!`);
    } else if (ev === 'reaction' && p.pid) showBubble(p.pid, p.emoji);
  });

  function showBubble(pid, emoji) {
    if (!REACTIONS.includes(emoji)) return;
    bubbles.set(pid, emoji);
    renderPlayers();
    setTimeout(() => { if (alive && bubbles.get(pid) === emoji) { bubbles.delete(pid); renderPlayers(); } }, 2000);
  }

  // --- süre ve tick ---
  const scheduleTick = (key) => ticker.schedule(key);

  function frame() {
    raf = requestAnimationFrame(frame);
    const t = turn();
    if (!t) return;
    const bar = ref('timerbar');
    const remaining = clock.remainingMs(t.phase_deadline);
    let total = REVEAL_MS;
    if (t.phase === 'choosing') total = CHOOSE_MS;
    if (t.phase === 'drawing') total = Date.parse(t.drawing_deadline) - Date.parse(t.drawing_started_at);
    const frac = Math.max(0, Math.min(1, remaining / total));
    /** @type {HTMLElement} */ (bar.firstElementChild).style.transform = `scaleX(${frac})`;
    bar.classList.toggle('low', t.phase === 'drawing' && remaining < 15000);
    const secs = Math.ceil(remaining / 1000);
    ref('turnno').textContent = `Tur ${t.turn_no} · ${Math.floor(secs / 60)}:${String(secs % 60).padStart(2, '0')}`;
    bar.setAttribute('aria-label', `${secs} saniye kaldı`);
    bar.dataset.remaining = String(secs);
    if (remaining <= 0) scheduleTick(`${t.id}:${t.phase}:end`);
    if (t.phase === 'drawing') {
      const elapsed = 1 - frac;
      if (elapsed >= 0.5 && t.revealed.length < 1) scheduleTick(`${t.id}:h1`);
      if (elapsed >= 0.75 && t.word_length >= 6 && t.revealed.length < 2) scheduleTick(`${t.id}:h2`);
    }
    keyboard.setEnabled(canGuess() && !pending);
  }

  // --- çizim ---
  function renderToolbar() {
    const show = isDrawer() && turn()?.phase === 'drawing';
    const tb = ref('toolbar');
    tb.hidden = !show;
    if (!show) return;
    tb.innerHTML = `
      ${PALETTE.map((c) => `<button type="button" class="swatch" data-color="${c}" style="background:${c}" aria-label="Renk ${c}" aria-pressed="${tool === 'pen' && c === toolColor}"></button>`).join('')}
      ${SIZES.map((s, i) => `<button type="button" class="btn small size-btn" data-size="${i}" aria-label="Kalınlık ${i + 1}" aria-pressed="${toolSize === i}"><span style="width:${s / 1.6 + 3}px;height:${s / 1.6 + 3}px"></span></button>`).join('')}
      <button type="button" class="btn small" data-act="eraser" aria-pressed="${tool === 'eraser'}">Silgi</button>
      <button type="button" class="btn small" data-act="undo">Geri al</button>
      <button type="button" class="btn small" data-act="clear">Temizle</button>`;
  }

  // --- bölümler ---
  function renderStatus() {
    const t = turn();
    const drawer = nameOf(t.drawer_player_id);
    let who = '';
    if (t.phase === 'choosing') who = isDrawer() ? 'Çizeceğin kelimeyi seç' : `${drawer} kelime seçiyor…`;
    else if (t.phase === 'drawing') who = isDrawer() ? 'Sen çiziyorsun' : `${drawer} çiziyor`;
    else who = 'Tur bitti';
    ref('who').textContent = who;
    ref('target').textContent = `Hedef: ${state.room.target_score} puan`;
  }

  function renderOverlay() {
    const t = turn();
    const ov = ref('overlay');
    if (t.phase === 'choosing') {
      ov.hidden = false;
      ov.innerHTML = isDrawer() && state.me.options
        ? `<div><h2>Hangi kelimeyi çizmek istersin?</h2><div class="options">${state.me.options.map((o, i) => `<button class="btn" type="button" data-option="${i}" data-testid="option-${i}">${esc(o.word)}<small>${DIFFICULTY[o.difficulty] ?? ''}</small></button>`).join('')}</div>
           <p class="muted" style="margin-top:0.75rem">Seçmezsen kolay olan kendiliğinden seçilir.</p></div>`
        : `<div><h2>${esc(nameOf(t.drawer_player_id))} kelime seçiyor…</h2><p class="muted">Birazdan çizim başlayacak.</p></div>`;
    } else if (t.phase === 'reveal' || t.phase === 'done') {
      ov.hidden = false;
      const results = new Map((t.results ?? []).map((r) => [r.player_id, r]));
      const lines = state.players.map((p) => {
        if (p.id === t.drawer_player_id) return `<li>✏️ <strong>${esc(p.nickname)}</strong> çizdi · +${t.drawer_points ?? 0} puan</li>`;
        if (p.id === t.watcher_player_id) return `<li>👁 <strong>${esc(p.nickname)}</strong> izledi (kelime onundu)</li>`;
        const r = results.get(p.id);
        if (!r) return `<li><strong>${esc(p.nickname)}</strong> tahmin etmedi</li>`;
        return r.solved
          ? `<li>✅ <strong>${esc(p.nickname)}</strong> ${r.attempts}. denemede buldu · +${r.points} puan</li>`
          : `<li><strong>${esc(p.nickname)}</strong> bu sefer bulamadı</li>`;
      }).join('');
      const mine = results.get(me.playerId);
      const personal = !isDrawer() && !isWatcher() && !(mine?.solved) ? '<p>Bu sefer olmadı, bir dahakine!</p>' : '';
      const left = t.ended_reason === 'drawer_left' ? '<p class="muted">Çizenin bağlantısı koptu, tur erken bitti.</p>' : '';
      ov.innerHTML = `<div data-testid="reveal"><p class="muted">Kelime</p><div class="reveal-word">${esc(t.word ?? '')}</div>${personal}${left}<ul class="results">${lines}</ul></div>`;
    } else {
      ov.hidden = true;
      ov.innerHTML = '';
    }
  }

  function renderWordArea() {
    const t = turn();
    const drawing = t.phase === 'drawing';
    const sec = ref('secret');
    sec.hidden = !(isDrawer() && state.me.word && drawing);
    sec.innerHTML = sec.hidden ? '' : `Kelimen: <strong data-testid="secret-word">${esc(state.me.word)}</strong>`;
    ref('watcher').hidden = !(isWatcher() && drawing);
    const n = t.word_length ?? 0;
    const revealed = new Map((t.revealed ?? []).map((h) => [h.i, h.ch]));
    const solvedWord = state.me.solved ? state.me.guesses.at(-1)?.guess : null;
    const letters = solvedWord ? [...solvedWord] : null;
    ref('slots').hidden = !(drawing && n);
    ref('slots').innerHTML = Array.from({ length: n }, (_, i) => {
      if (letters) return `<span class="tile G">${letters[i]}</span>`;
      const ch = revealed.get(i);
      return ch ? `<span class="tile hint">${ch}</span>` : '<span class="tile"></span>';
    }).join('');
  }

  function renderGuesses() {
    const t = turn();
    const show = t.phase === 'drawing' && !isDrawer() && !isWatcher();
    ref('guessarea').hidden = !show;
    if (!show) return;
    const n = t.word_length;
    const rows = [];
    for (const g of state.me.guesses) {
      const ls = [...g.guess];
      const ps = [...g.pattern];
      rows.push(`<div class="row">${ls.map((l, i) => `<span class="tile ${ps[i]}">${l}</span>`).join('')}</div>`);
    }
    if (rows.length < MAX_ATTEMPTS && !state.me.solved && (state.me.attempts_left ?? 0) > 0) {
      const ls = [...draft];
      rows.push(`<div class="row current">${Array.from({ length: n }, (_, i) => `<span class="tile ${ls[i] ? 'filled' : ''}">${ls[i] ?? ''}</span>`).join('')}</div>`);
    }
    while (rows.length < MAX_ATTEMPTS) rows.push(`<div class="row">${'<span class="tile"></span>'.repeat(n)}</div>`);
    ref('guesses').innerHTML = rows.map((r, i) => r.replace('<div class="row', `<div data-testid="guess-row-${i + 1}" class="row`)).join('');
    keyboard.setStates(mergeKeyStates(state.me.guesses));
  }

  function renderPlayers() {
    if (!state) return;
    const t = turn();
    const sorted = [...state.players].sort((a, b) => b.score - a.score || a.seat - b.seat);
    ref('players').innerHTML = sorted.map((p) => {
      const pats = state.patterns[p.id] ?? [];
      const solved = pats.some((x) => /^G+$/.test(x));
      const role = p.id === t?.drawer_player_id ? '<span class="badge">çiziyor</span>'
        : p.id === t?.watcher_player_id ? '<span class="badge">izliyor</span>'
        : solved ? '<span class="badge">buldu ✓</span>' : '';
      const bubble = bubbles.get(p.id) ? `<span class="bubble">${bubbles.get(p.id)}</span>` : '';
      const mini = pats.length
        ? `<div class="mini" data-testid="pattern-${p.id}">${pats.map((pat) => `<div class="mrow">${[...(pat ?? '')].map((c) => `<span class="${c}"></span>`).join('')}</div>`).join('')}</div>`
        : `<div class="mini" data-testid="pattern-${p.id}"></div>`;
      return `<li class="${p.active ? '' : 'inactive'}" data-testid="player-${p.id}">
        <span class="dot" style="background:${esc(p.color)}"></span>
        <span class="name">${esc(p.nickname)}${p.is_me ? ' (sen)' : ''} ${bubble}</span>
        ${role}<span class="score" data-testid="score-${p.id}">${p.score}</span>${mini}</li>`;
    }).join('');
  }

  raf = requestAnimationFrame(frame);

  return {
    update(s) {
      state = s;
      const t = s.turn;
      if (!t) return;
      if (t.id !== turnId) {
        turnId = t.id;
        draft = '';
        setMsg('');
        canvas.reset();
        if (!s.me.is_drawer) ctx.send('canvas_sync_request', {});
      }
      if (t.phase !== phase) {
        if (t.phase === 'drawing') {
          sound.turnStart();
          if (!s.me.is_drawer) ctx.send('canvas_sync_request', {});
        }
        phase = t.phase;
      }
      canvas.setEditable(s.me.is_drawer && t.phase === 'drawing');
      renderStatus();
      renderOverlay();
      renderToolbar();
      renderWordArea();
      renderGuesses();
      renderPlayers();
    },
    presence() {},
    /** Kanal (yeniden) bağlandığında tuvali çizenden iste. */
    onSubscribed() {
      if (state?.turn && !state.me.is_drawer) ctx.send('canvas_sync_request', {});
    },
    unmount() {
      alive = false;
      cancelAnimationFrame(raf);
      off();
      document.removeEventListener('keydown', onKeyDown);
      document.removeEventListener('paste', onPaste);
      keyboard.destroy();
      canvas.destroy();
    },
  };
}
