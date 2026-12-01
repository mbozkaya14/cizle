// Giriş ekranı: oda aç ya da kodla katıl. Hesap yok: takma ad ve renk yeter.
import { frag, esc } from './dom.js';
import { memory } from './memory.js';
import { PLAYER_COLORS, errorText } from './messages.js';
import { fullscreenMessage } from './toast.js';

const DEMO = [['Ç', 'G'], ['İ', 'Y'], ['Z', 'B'], ['L', 'G'], ['E', 'Y']];

/** @param {HTMLElement} container @param {{initialCode: string, onEntered: (r: {code: string, roomId: string, playerId: string}) => void}} opts */
export function mountHome(container, { initialCode, onEntered }) {
  let mode = initialCode ? 'join' : 'join';
  let color = memory.color || PLAYER_COLORS[Math.floor(Math.random() * PLAYER_COLORS.length)];

  container.append(frag(`
    <section class="home">
      <div class="intro">
        <h1>Çiz, harf harf tahmin et.</h1>
        <div class="demo" aria-hidden="true">${DEMO.map(([ch, c]) => `<span class="tile ${c}">${ch}</span>`).join('')}</div>
        <p>Sırası gelen bir kelimeyi çizer, diğerleri tahmin eder. Her tahminden sonra harfler renklenir:
        yeşil doğru yerde, sarı kelimede var ama başka yerde, gri kelimede yok.</p>
        <p class="muted">Hesap gerekmez. Bir kişi oda açar, oda kodunu diğerlerine söyler.</p>
      </div>
      <form class="sheet" novalidate>
        <div class="tabs" role="tablist">
          <button class="btn" type="button" role="tab" data-mode="join">Odaya katıl</button>
          <button class="btn" type="button" role="tab" data-mode="create">Oda aç</button>
        </div>
        <div class="field" data-only="join">
          <label for="code">Oda kodu</label>
          <input id="code" class="code-input" type="text" maxlength="5" autocomplete="off" autocapitalize="characters" spellcheck="false" value="${esc(initialCode)}">
        </div>
        <div class="field">
          <label for="nick">Takma adın</label>
          <input id="nick" type="text" maxlength="16" autocomplete="nickname" value="${esc(memory.nickname)}">
        </div>
        <div class="field">
          <label id="color-label">Rengin</label>
          <div class="color-pick" role="group" aria-labelledby="color-label">
            ${PLAYER_COLORS.map((c) => `<button type="button" data-color="${c}" style="background:${c}" aria-label="Renk ${c}"></button>`).join('')}
          </div>
        </div>
        <p class="error" role="alert"></p>
        <button class="btn primary" type="submit" id="go"></button>
      </form>
    </section>`));

  const form = container.querySelector('form');
  const err = form.querySelector('.error');
  const goBtn = form.querySelector('#go');
  const codeInput = /** @type {HTMLInputElement} */ (form.querySelector('#code'));
  const nickInput = /** @type {HTMLInputElement} */ (form.querySelector('#nick'));

  function paint() {
    form.querySelectorAll('[data-mode]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.mode === mode)));
    form.querySelectorAll('[data-only]').forEach((el) => { el.hidden = el.dataset.only !== mode; });
    form.querySelectorAll('[data-color]').forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.color === color)));
    goBtn.textContent = mode === 'join' ? 'Odaya katıl' : 'Oda aç';
  }
  form.addEventListener('click', (e) => {
    const t = /** @type {HTMLElement} */ (e.target);
    if (t.dataset.mode) { mode = t.dataset.mode; err.textContent = ''; paint(); }
    if (t.dataset.color) { color = t.dataset.color; paint(); }
  });
  codeInput.addEventListener('input', () => {
    codeInput.value = codeInput.value.toUpperCase().replace(/[^A-Z0-9]/g, '');
  });

  async function submit(reclaim = false) {
    err.textContent = '';
    const nick = nickInput.value.trim();
    const code = codeInput.value.trim().toUpperCase();
    if (!nick) { err.textContent = 'Bir takma ad yaz.'; nickInput.focus(); return; }
    if (mode === 'join' && code.length !== 5) { err.textContent = 'Oda kodu 5 karakter.'; codeInput.focus(); return; }
    goBtn.disabled = true;
    try {
      const [{ ensureSession }, api] = await Promise.all([import('../net/supabase.js'), import('../net/api.js')]);
      await ensureSession();
      memory.nickname = nick;
      memory.color = color;
      if (mode === 'create') {
        const r = await api.createRoom(nick, color);
        onEntered({ code: r.room_code, roomId: r.room_id, playerId: r.player_id });
        return;
      }
      const r = await api.joinRoom(code, nick, color, reclaim);
      if (r.needs_reclaim) {
        const close = fullscreenMessage(
          'Bu sen misin?',
          `Bu odada "${r.nickname}" adında, şu an bağlı olmayan bir oyuncu var. Sen isen kaldığın yerden, puanınla devam edersin.`,
          'Evet, benim', () => submit(true));
        const no = document.createElement('button');
        no.className = 'btn quiet';
        no.type = 'button';
        no.textContent = 'Hayır, başka ad seçeceğim';
        no.style.marginLeft = '0.5rem';
        no.addEventListener('click', () => { close(); nickInput.focus(); });
        document.querySelector('.fullscreen .dialog')?.append(no);
        return;
      }
      onEntered({ code, roomId: r.room_id, playerId: r.player_id });
    } catch (e) {
      // @ts-ignore
      err.textContent = e?.code === 'SERVER_UNAVAILABLE' || !e?.code ? 'Sunucuya ulaşılamıyor. İnternet bağlantını kontrol edip tekrar dene.' : errorText(e);
    } finally {
      goBtn.disabled = false;
    }
  }
  form.addEventListener('submit', (e) => { e.preventDefault(); submit(false); });
  paint();
  (initialCode ? nickInput : nickInput.value ? goBtn : nickInput).focus();
  return { unmount() {} };
}
