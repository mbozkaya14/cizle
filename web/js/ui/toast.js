let timer = null;
/** @param {string} text @param {number} [ms] */
export function toast(text, ms = 2600) {
  let el = document.querySelector('.toast');
  if (!el) {
    el = document.createElement('div');
    el.className = 'toast';
    el.setAttribute('role', 'status');
    document.body.append(el);
  }
  el.textContent = text;
  clearTimeout(timer);
  timer = setTimeout(() => el.remove(), ms);
}

/** Tam ekran mesaj. Düğme verilirse tıklanınca kapanır ve onAction çağrılır. */
export function fullscreenMessage(title, text, actionLabel, onAction) {
  document.querySelector('.fullscreen')?.remove();
  const wrap = document.createElement('div');
  wrap.className = 'fullscreen';
  wrap.innerHTML = `<div class="sheet dialog" role="alertdialog" aria-labelledby="fs-title">
    <h2 id="fs-title"></h2><p></p>${actionLabel ? '<button class="btn primary" type="button"></button>' : ''}</div>`;
  wrap.querySelector('h2').textContent = title;
  wrap.querySelector('p').textContent = text;
  const btn = wrap.querySelector('button');
  if (btn) {
    btn.textContent = actionLabel;
    btn.addEventListener('click', () => { wrap.remove(); onAction?.(); });
  }
  document.body.append(wrap);
  btn?.focus();
  return () => wrap.remove();
}
