// Supabase bağlantısı. Bu değerler herkese açık olabilir: güvenlik, veritabanındaki
// fonksiyonlar ve satır kurallarıyla sağlanır. Gizli anahtar (service role) asla buraya girmez.
export const SUPABASE_URL = 'https://pcxvgmttlefcozwzixai.supabase.co';
export const SUPABASE_PUBLISHABLE_KEY = 'sb_publishable_ALpusSMA6gY4QgAmIgmRJw_YsRtfbku';

export const CLIENT_CFG = {
  heartbeatMs: 5000,
  strokeBatchMs: 100,
  tickJitterMs: 300,
  clockResyncMs: 120000,
};
