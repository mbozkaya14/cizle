// Supabase istemcisi ve anonim oturum.
// ?profil=ad parametresi, aynı tarayıcıda ayrı oyuncu kimlikleri açmaya yarar
// (test için ya da tek bilgisayarı paylaşan iki kişi için).
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.49.4';
import { SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY } from '../config.js';

/** @type {import('https://esm.sh/@supabase/supabase-js@2.49.4').SupabaseClient | null} */
let client = null;

export function profileName() {
  const p = new URLSearchParams(location.search).get('profil');
  return p && /^[\w-]{1,20}$/.test(p) ? p : null;
}

export function getClient() {
  if (!client) {
    const profile = profileName();
    client = createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
      auth: {
        storageKey: profile ? `cizle-auth-${profile}` : 'cizle-auth',
        persistSession: true,
        autoRefreshToken: true,
        detectSessionInUrl: false,
      },
    });
    client.auth.onAuthStateChange((_event, session) => {
      if (session?.access_token) client?.realtime.setAuth(session.access_token);
    });
  }
  return client;
}

/** Oturum yoksa anonim oturum açar. Kullanıcı kimliğini döner. */
export async function ensureSession() {
  const c = getClient();
  const { data } = await c.auth.getSession();
  if (data.session) return data.session.user.id;
  const { data: d, error } = await c.auth.signInAnonymously();
  if (error) {
    const e = new Error(/anonymous/i.test(error.message) ? 'ANON_DISABLED' : 'SERVER_UNAVAILABLE');
    // @ts-ignore
    e.code = e.message;
    throw e;
  }
  return d.user.id;
}
