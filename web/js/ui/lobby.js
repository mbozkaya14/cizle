// Lobi: oda kodu, oyuncular, ayarlar (oda sahibi), kişinin kendi özel kelimeleri, başla.
import { frag, esc } from './dom.js';
import { CATEGORIES, errorText } from './messages.js';
import { toast } from './toast.js';

const TARGETS = [60, 90, 120, 150, 200];

/** @param {HTMLElement} container @param {any} ctx */
export function mountLobby(container, ctx) {
  const { api, me } = ctx;
  container.append(frag(`
    <section class="lobby">
      <div class="sheet">
        <h2>Oda kodu</h2>
        <div class="inline" style="align-items:center;flex-wrap:wrap">
          <span class="room-code" data-testid="room-code">${esc(me.code)}</span>
          <button class="btn small" type="button" data-act="copy">Kodu kopyala</button>
        </div>
        <p class="muted">Arkadaşların bu kodla katılır.</p>
        <h2 style="margin-top:1rem">Oyuncular</h2>
        <ul class="player-list" data-ref="players"></ul>
      </div>
      <div>
        <div class="sheet" style="margin-bottom:1rem">
          <h2>Ayarlar</h2>
          <div data-ref="settings"></div>
        </div>
        <div class="sheet" style="margin-bottom:1rem">
          <h2>Kelimelerim</h2>
          <p class="muted">Eklediğin kelimeleri yalnızca sen görürsün. Senin kelimen çıkınca o tur izlersin; bulan herkes sana +1 puan kazandırır.</p>
          <form class="inline" data-ref="wordform">
            <input type="text" maxlength="7" data-testid="word-input" aria-label="Yeni kelime" autocomplete="off" spellcheck="false">
            <button class="btn" type="submit" data-testid="add-word-btn">Ekle</button>
          </form>
          <p class="error" data-ref="worderr" role="alert"></p>
          <div class="word-chips" data-ref="mywords" data-testid="my-words"></div>
          <p class="muted" data-ref="wordcount"></p>
        </div>
        <div class="inline" style="justify-content:space-between">
          <button class="btn quiet" type="button" data-act="leave">Odadan çık</button>
          <button class="btn primary" type="button" data-act="start" data-testid="start-btn">Oyunu başlat</button>
        </div>
        <p class="muted" data-ref="startnote"></p>
      </div>
    </section>`));
  const root = /** @type {HTMLElement} */ (container.querySelector('.lobby'));
  const ref = (n) => container.querySelector(`[data-ref="${n}"]`);
  const startBtn = container.querySelector('[data-act="start"]');
  let state = null;

  const run = (p) => p.catch((e) => toast(errorText(e)));

  root.addEventListener('click', (e) => {
    const t = /** @type {HTMLElement} */ (e.target);
    const act = t.closest('[data-act]')?.getAttribute('data-act');
    if (!act || !state) return;
    if (act === 'copy') {
      navigator.clipboard?.writeText(me.code).then(() => toast('Kod kopyalandı'), () => toast(me.code));
    } else if (act === 'start') {
      run(api.startGame(me.roomId));
    } else if (act === 'leave') {
      ctx.leave();
    } else if (act === 'owner') {
      run(api.transferOwner(me.roomId, t.dataset.pid));
    } else if (act === 'kick') {
      run(api.kickPlayer(me.roomId, t.dataset.pid));
    } else if (act === 'secs') {
      saveSettings({ secs: Number(t.dataset.v) });
    } else if (act === 'rmword') {
      run(api.removeRoomWord(me.roomId, t.dataset.w).then(() => ctx.store.refresh()));
    }
  });
  root.addEventListener('change', (e) => {
    const t = /** @type {HTMLInputElement} */ (e.target);
    if (t.name === 'target') saveSettings({ target: Number(t.value) });
    if (t.name === 'cat') {
      const cats = [...container.querySelectorAll('input[name="cat"]:checked')].map((i) => /** @type {HTMLInputElement} */ (i).value);
      if (!cats.length) { t.checked = true; toast('En az bir kategori seçili olmalı.'); return; }
      saveSettings({ cats });
    }
  });

  function saveSettings({ secs, target, cats }) {
    const r = state.room;
    run(api.updateSettings(me.roomId, secs ?? r.turn_seconds, target ?? r.target_score, cats ?? r.categories));
  }

  ref('wordform').addEventListener('submit', async (e) => {
    e.preventDefault();
    const input = /** @type {HTMLInputElement} */ (ref('wordform').querySelector('input'));
    ref('worderr').textContent = '';
    try {
      await api.addRoomWord(me.roomId, input.value);
      input.value = '';
      await ctx.store.refresh();
    } catch (err) {
      ref('worderr').textContent = errorText(err);
    }
  });

  function renderPlayers() {
    const isOwner = state.room.owner_player_id === me.playerId;
    ref('players').innerHTML = state.players.map((p) => {
      const online = p.active;
      const owner = p.id === state.room.owner_player_id;
      const actions = isOwner && !p.is_me
        ? `<button class="btn small quiet" type="button" data-act="owner" data-pid="${p.id}">Sahibi yap</button>${online ? '' : `<button class="btn small quiet" type="button" data-act="kick" data-pid="${p.id}">Çıkar</button>`}`
        : '';
      return `<li class="${online ? '' : 'inactive'}" data-testid="player-${p.id}">
        <span class="dot" style="background:${esc(p.color)}"></span>
        <span class="name">${esc(p.nickname)}${p.is_me ? ' (sen)' : ''}</span>
        ${owner ? '<span class="badge">oda sahibi</span>' : ''}${online ? '' : '<span class="badge">bağlı değil</span>'}
        ${actions}</li>`;
    }).join('');
  }

  function renderSettings() {
    const r = state.room;
    const isOwner = r.owner_player_id === me.playerId;
    const dis = isOwner ? '' : 'disabled';
    ref('settings').innerHTML = `
      <div class="field"><label>Tur süresi</label>
        <div class="seg">${[60, 90, 120].map((s) => `<button class="btn small" type="button" data-act="secs" data-v="${s}" aria-pressed="${r.turn_seconds === s}" ${dis}>${s} sn</button>`).join('')}</div></div>
      <div class="field"><label for="target">Hedef puan</label>
        <select id="target" name="target" ${dis}>${TARGETS.map((t) => `<option value="${t}" ${t === r.target_score ? 'selected' : ''}>${t}</option>`).join('')}${TARGETS.includes(r.target_score) ? '' : `<option selected>${r.target_score}</option>`}</select></div>
      <div class="field"><label>Kategoriler</label>
        <div class="checks">${CATEGORIES.map(([k, name]) => `<label><input type="checkbox" name="cat" value="${k}" ${r.categories.includes(k) ? 'checked' : ''} ${dis}> ${name}</label>`).join('')}</div></div>
      ${isOwner ? '' : '<p class="muted">Ayarları oda sahibi değiştirebilir.</p>'}`;
  }

  function renderWords() {
    const mine = state.me.my_words ?? [];
    ref('mywords').innerHTML = mine.map((w) => `<span class="chip">${esc(w)}<button type="button" data-act="rmword" data-w="${esc(w)}" aria-label="${esc(w)} kelimesini sil">×</button></span>`).join('')
      || '<span class="muted">Henüz kelime eklemedin.</span>';
    ref('wordcount').textContent = `Odada toplam ${state.me.room_word_count} özel kelime var.`;
  }

  return {
    update(s) {
      state = s;
      const isOwner = s.room.owner_player_id === me.playerId;
      const active = s.players.filter((p) => p.active).length;
      startBtn.hidden = !isOwner;
      startBtn.disabled = active < 2;
      ref('startnote').textContent = isOwner
        ? (active < 2 ? 'Başlamak için en az 2 kişi gerekiyor.' : '')
        : 'Oyunu oda sahibi başlatacak.';
      renderPlayers();
      renderSettings();
      renderWords();
    },
    presence() {},
    unmount() {},
  };
}
