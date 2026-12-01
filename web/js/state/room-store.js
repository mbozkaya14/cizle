// Oda durumu deposu. Sunucudan gelen `state_changed {version}` olayları yalnızca
// bir uyarıdır: depo güncel durumu `get_room_state` ile çeker. Aynı anda gelen
// istekler tek çekmeye birleştirilir; eski sürümler yok sayılır.

/**
 * @param {{
 *   fetchState: () => Promise<any>,
 *   clock: { sync: () => Promise<void> },
 *   onChange: (state: any) => void,
 * }} opts
 */
export function createRoomStore({ fetchState, clock, onChange }) {
  /** @type {Promise<void> | null} */
  let inflight = null;
  let trailing = false;

  const store = {
    /** @type {any} */
    state: null,

    /** @param {any} next */
    apply(next) {
      if (!next) return;
      if (store.state && typeof next.version === 'number' && next.version < store.state.version) return;
      store.state = next;
      onChange(next);
    },

    /** @returns {Promise<void>} */
    refresh() {
      if (inflight) {
        trailing = true;
        return inflight;
      }
      inflight = (async () => {
        try {
          do {
            trailing = false;
            store.apply(await fetchState());
          } while (trailing);
        } finally {
          inflight = null;
        }
      })();
      return inflight;
    },

    /** @param {number} version */
    handleStateChanged(version) {
      if (!store.state || version > store.state.version) store.refresh().catch(() => {});
    },

    async resume() {
      await Promise.all([clock.sync(), store.refresh()]);
    },
  };
  return store;
}
