// Sunucu saatiyle eşitlenen saat. Bütün geri sayımlar sunucu zamanına göre
// gösterilir, böylece her ekran aynı kalan süreyi görür.

/**
 * @param {() => Promise<number>} fetchServerNowMs Sunucu zamanını ms cinsinden döner.
 * @param {() => number} [localNow]
 */
export function createClock(fetchServerNowMs, localNow = () => Date.now()) {
  const clock = {
    offsetMs: 0,
    /** @param {number} [samples] */
    async sync(samples = 3) {
      let best = null;
      for (let i = 0; i < samples; i++) {
        const t0 = localNow();
        const server = await fetchServerNowMs();
        const t1 = localNow();
        const rtt = t1 - t0;
        if (best === null || rtt < best.rtt) best = { rtt, offset: server - (t0 + t1) / 2 };
      }
      if (best) clock.offsetMs = best.offset;
    },
    serverNow() {
      return localNow() + clock.offsetMs;
    },
    /** @param {string} deadlineIso */
    remainingMs(deadlineIso) {
      return Math.max(0, Date.parse(deadlineIso) - clock.serverNow());
    },
  };
  return clock;
}
