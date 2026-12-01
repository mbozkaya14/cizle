// Kanal hazır olmadan gönderilen yayınları biriktirir; kanal hazır olunca sırayla gönderir.
// (Ör. oyun ekranı açılır açılmaz istenen tuval eşitlemesi kaybolmasın.)

/** @param {number} [max] taşarsa en eski mesajlar atılır */
export function createSendQueue(max = 200) {
  /** @type {[string, any][]} */
  let pending = [];
  /** @type {{ send: (event: string, payload: any) => any } | null} */
  let channel = null;
  return {
    /** @param {string} event @param {any} payload */
    send(event, payload) {
      if (channel) return channel.send(event, payload);
      pending.push([event, payload]);
      if (pending.length > max) pending = pending.slice(-max);
      return undefined;
    },
    /** @param {{ send: (event: string, payload: any) => any }} ch */
    ready(ch) {
      channel = ch;
      const list = pending;
      pending = [];
      for (const [ev, p] of list) ch.send(ev, p);
    },
  };
}
