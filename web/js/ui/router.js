// #/            → giriş ekranı
// #/oda/KOD     → oda (katılım kaydı yoksa kod dolu giriş ekranı)
import { memory } from './memory.js';
import { mountHome } from './home.js';

const view = () => document.getElementById('view');
let current = null;

export function go(hash) {
  if (location.hash === hash) render();
  else location.hash = hash;
}

async function render() {
  current?.unmount?.();
  current = null;
  const container = view();
  container.replaceChildren();
  const m = location.hash.match(/^#\/oda\/([A-Za-z0-9]{5})$/);
  const code = m ? m[1].toUpperCase() : null;
  const known = code ? memory.room(code) : null;
  if (code && known) {
    const { mountRoom } = await import('./room.js');
    current = await mountRoom(container, { code, ...known });
  } else {
    current = mountHome(container, {
      initialCode: code ?? '',
      onEntered: ({ code: c, roomId, playerId }) => {
        memory.rememberRoom(c, { roomId, playerId });
        go(`#/oda/${c}`);
      },
    });
  }
}

export function startRouter() {
  window.addEventListener('hashchange', render);
  render();
}
