// Ses ve yüksek kontrast tercihleri (tarayıcıda saklanır).
const KEY = 'cizle.prefs';

function load() {
  try {
    return { sound: true, highContrast: false, ...JSON.parse(localStorage.getItem(KEY) || '{}') };
  } catch {
    return { sound: true, highContrast: false };
  }
}

export const prefs = load();

export function savePrefs() {
  try { localStorage.setItem(KEY, JSON.stringify(prefs)); } catch { /* yok say */ }
  document.documentElement.classList.toggle('hc', prefs.highContrast);
}

/** Üst çubuktaki iki düğmeyi bağlar. */
export function bindPrefButtons() {
  const sound = document.getElementById('pref-sound');
  const hc = document.getElementById('pref-hc');
  const paint = () => {
    sound.setAttribute('aria-pressed', String(prefs.sound));
    sound.textContent = prefs.sound ? 'Ses açık' : 'Ses kapalı';
    hc.setAttribute('aria-pressed', String(prefs.highContrast));
  };
  sound.addEventListener('click', () => { prefs.sound = !prefs.sound; savePrefs(); paint(); });
  hc.addEventListener('click', () => { prefs.highContrast = !prefs.highContrast; savePrefs(); paint(); });
  savePrefs();
  paint();
}
