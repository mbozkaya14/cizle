// Türkçe ekran klavyesi (Q düzeni, Q W X yok). Tuşlar oyuncunun kendi tahminlerine göre renklenir.
import { KEYBOARD_ROWS } from '../lib/turkish.js';

/** @param {HTMLElement} container @param {(key: string) => void} onKey 'ENTER' | 'BACK' | harf */
export function createKeyboard(container, onKey) {
  container.classList.add('keyboard');
  container.setAttribute('aria-label', 'Klavye');
  container.innerHTML = KEYBOARD_ROWS.map((row, i) => {
    const keys = row.map((k) => `<button type="button" class="key" data-key="${k}" data-testid="kbd-${k}">${k}</button>`).join('');
    const extra = i === 2
      ? `<button type="button" class="key wide" data-key="ENTER" data-testid="kbd-ENTER">Gönder</button>${keys}<button type="button" class="key wide" data-key="BACK" data-testid="kbd-BACK" aria-label="Sil">⌫</button>`
      : keys;
    return `<div class="krow">${extra}</div>`;
  }).join('');
  const onClick = (e) => {
    const k = /** @type {HTMLElement} */ (e.target).closest('[data-key]');
    if (k) onKey(k.dataset.key);
  };
  container.addEventListener('click', onClick);
  return {
    /** @param {Record<string, 'G'|'Y'|'B'>} states */
    setStates(states) {
      container.querySelectorAll('[data-key]').forEach((b) => {
        b.classList.remove('G', 'Y', 'B');
        const s = states[b.dataset.key];
        if (s) b.classList.add(s);
      });
    },
    setEnabled(on) {
      container.querySelectorAll('button').forEach((b) => { b.disabled = !on; });
    },
    destroy() { container.removeEventListener('click', onClick); },
  };
}
