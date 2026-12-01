// Bu tarayıcının hangi odalarda hangi oyuncu olduğunu ve son kullanılan adı hatırlar.
// ?profil=ad ile açılan sekmeler ayrı kayıt tutar.
const prof = new URLSearchParams(location.search).get('profil') || '';
const k = (name) => `cizle.${name}${prof ? '.' + prof : ''}`;

function read(name, fallback) {
  try { return JSON.parse(localStorage.getItem(k(name)) ?? 'null') ?? fallback; } catch { return fallback; }
}
function write(name, value) {
  try { localStorage.setItem(k(name), JSON.stringify(value)); } catch { /* yok say */ }
}

export const memory = {
  /** @param {string} code */
  room(code) { return read('rooms', {})[code] ?? null; },
  /** @param {string} code @param {{roomId: string, playerId: string}} m */
  rememberRoom(code, m) { const all = read('rooms', {}); all[code] = m; write('rooms', all); write('lastRoom', code); },
  forgetRoom(code) { const all = read('rooms', {}); delete all[code]; write('rooms', all); },
  get lastRoom() { return read('lastRoom', ''); },
  get nickname() { return read('lastNickname', ''); },
  set nickname(v) { write('lastNickname', v); },
  get color() { return read('lastColor', ''); },
  set color(v) { write('lastColor', v); },
};
