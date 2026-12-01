// Oda denetleyicisi: oturum, saat, durum deposu, kanal, heartbeat.
// Oda durumuna göre lobi, oyun ya da raunt sonu görünümünü bağlar.
import * as api from '../net/api.js';
import { getClient, ensureSession } from '../net/supabase.js';
import { joinRoomChannel } from '../net/channel.js';
import { createClock } from '../lib/clock.js';
import { createRoomStore } from '../state/room-store.js';
import { createSendQueue } from '../lib/send-queue.js';
import { CLIENT_CFG } from '../config.js';
import { prefs } from './prefs.js';
import { sound } from './sound.js';
import { memory } from './memory.js';
import { toast, fullscreenMessage } from './toast.js';
import { errorText } from './messages.js';
import { go } from './router.js';
import { mountLobby } from './lobby.js';
import { mountGame } from './game.js';
import { mountResults } from './results.js';

const VIEWS = { lobby: mountLobby, playing: mountGame, finished: mountResults };

/** @param {HTMLElement} container @param {{code: string, roomId: string, playerId: string}} me */
export async function mountRoom(container, me) {
  const timers = [];
  const listeners = new Set();
  let channel = null;
  const outbox = createSendQueue();
  let view = null;
  let viewKind = null;
  let closed = false;
  let sleepNotice = null;

  function handleError(e) {
    // @ts-ignore
    const code = e?.code;
    if (code === 'NOT_IN_ROOM') {
      memory.forgetRoom(me.code);
      toast(errorText(e));
      go(`#/oda/${me.code}`);
      return;
    }
    if (code === 'SERVER_UNAVAILABLE' || code === 'ANON_DISABLED') {
      if (!sleepNotice) {
        sleepNotice = fullscreenMessage(
          code === 'ANON_DISABLED' ? 'Giriş kapalı' : 'Sunucu şu an uyuyor',
          code === 'ANON_DISABLED' ? errorText(e) : 'Sunucuya ulaşılamıyor. İnternet bağlantını kontrol et; sorun sürerse yöneticiye haber verir misin?',
          'Tekrar dene', () => location.reload());
      }
      return;
    }
    toast(errorText(e));
  }

  const ctx = {
    api,
    me,
    prefs,
    sound,
    clock: createClock(async () => Date.parse(await api.serverNow())),
    online: new Set(),
    /** Görünümler kanal olaylarını dinler. */
    onEvent(fn) { listeners.add(fn); return () => listeners.delete(fn); },
    /** İstemciden istemciye yayın; gönderenin oyuncu kimliği eklenir. */
    send(event, payload = {}) { return outbox.send(event, { ...payload, pid: me.playerId }); },
    handleError,
    leave: async () => {
      try { await api.leaveRoom(me.roomId); } catch { /* yine de çık */ }
      memory.forgetRoom(me.code);
      go('#/');
    },
    store: null,
  };

  function render(state) {
    if (closed) return;
    const kind = state.room.status;
    if (kind !== viewKind) {
      view?.unmount();
      container.replaceChildren();
      viewKind = kind;
      view = VIEWS[kind](container, ctx);
    }
    view.update(state);
  }

  const store = createRoomStore({ fetchState: () => api.getRoomState(me.roomId), clock: ctx.clock, onChange: render });
  ctx.store = store;

  try {
    await ensureSession();
    await ctx.clock.sync();
    await store.refresh();
  } catch (e) {
    handleError(e);
    return { unmount() { closed = true; } };
  }

  channel = await joinRoomChannel(getClient(), me.roomId, me.playerId, {
    onEvent(ev, payload) {
      if (ev === 'state_changed') store.handleStateChanged(Number(payload.version));
      listeners.forEach((fn) => fn(ev, payload));
    },
    onPresence(ids) {
      ctx.online = new Set(ids);
      view?.presence?.(ctx.online);
    },
    onStatus(status) {
      if (status !== 'SUBSCRIBED') return;
      store.refresh().catch(handleError);
      // İlk bağlantıda ve her yeniden bağlanmada tuval yeniden istenir.
      view?.onSubscribed?.();
    },
  });
  outbox.ready(channel);

  const beat = () => api.heartbeat(me.roomId).then(() => { sleepNotice?.(); sleepNotice = null; }).catch(handleError);
  beat();
  timers.push(setInterval(beat, CLIENT_CFG.heartbeatMs));
  timers.push(setInterval(() => ctx.clock.sync().catch(() => {}), CLIENT_CFG.clockResyncMs));
  // Kaçırılan bir olay olsa bile durum en geç 15 sn'de bir tazelenir.
  timers.push(setInterval(() => store.refresh().catch(() => {}), 15000));
  const onVisible = () => { if (document.visibilityState === 'visible') store.resume().catch(handleError); };
  document.addEventListener('visibilitychange', onVisible);

  return {
    unmount() {
      closed = true;
      timers.forEach(clearInterval);
      document.removeEventListener('visibilitychange', onVisible);
      listeners.clear();
      view?.unmount();
      channel?.leave();
    },
  };
}
