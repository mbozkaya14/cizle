// Süre/ipucu zamanı gelince sunucuya "tick" gönderir. Aynı anahtar için tek istek;
// istek bittikten (başarılı ya da başarısız) sonra retryMs boyunca bekler, sonra
// koşul hâlâ geçerliyse yeniden denenebilir (erken düşen ya da ağda kaybolan tick'ler için).

/**
 * @param {{
 *   run: () => Promise<unknown>,
 *   jitterMs: number,
 *   retryMs?: number,
 *   setTimer?: (fn: () => void, ms: number) => any,
 *   random?: () => number,
 * }} opts
 */
export function createTickScheduler({ run, jitterMs, retryMs = 3000, setTimer = setTimeout, random = Math.random }) {
  const busy = new Set();
  return {
    /** @param {string} key */
    schedule(key) {
      if (busy.has(key)) return;
      busy.add(key);
      setTimer(async () => {
        try { await run(); } catch { /* yeniden denenecek */ }
        setTimer(() => busy.delete(key), retryMs);
      }, random() * jitterMs);
    },
  };
}
