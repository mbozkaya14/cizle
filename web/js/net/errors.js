// Supabase hata nesnesini oyunun hata koduna çevirir (saf fonksiyon, test edilir).

/** @param {any} error @param {number} status */
export function errorCode(error, status) {
  const msg = String(error?.message ?? '');
  if (error?.code === 'P0001' && /^[A-Z_]+$/.test(msg)) return msg;
  if (status === 0 || status >= 500 || /fetch|network|Load failed/i.test(msg)) return 'SERVER_UNAVAILABLE';
  if (status === 401 || error?.code === 'PGRST301') return 'NOT_AUTHENTICATED';
  return 'UNKNOWN';
}
