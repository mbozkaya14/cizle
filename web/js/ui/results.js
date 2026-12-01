// Raunt sonu: sıralama tablosu. Oda sahibi yeni oyun başlatabilir.
import { frag, esc } from './dom.js';
import { errorText } from './messages.js';
import { toast } from './toast.js';

const MEDALS = { 1: '🥇', 2: '🥈', 3: '🥉' };

/** @param {HTMLElement} container @param {any} ctx */
export function mountResults(container, ctx) {
  const { api, me } = ctx;
  container.append(frag(`
    <section class="board sheet">
      <h1>Raunt bitti!</h1>
      <p class="muted" data-ref="sub"></p>
      <ol data-testid="leaderboard" data-ref="list"></ol>
      <div class="inline" style="justify-content:space-between;align-items:center">
        <button class="btn quiet" type="button" data-act="leave">Odadan çık</button>
        <button class="btn primary" type="button" data-act="again" data-testid="play-again">Tekrar oyna</button>
      </div>
      <p class="muted" data-ref="note" style="margin-top:0.75rem"></p>
    </section>`));
  const root = /** @type {HTMLElement} */ (container.querySelector('.board'));
  const ref = (n) => container.querySelector(`[data-ref="${n}"]`);
  const again = container.querySelector('[data-act="again"]');
  root.addEventListener('click', (e) => {
    const act = /** @type {HTMLElement} */ (e.target).closest('[data-act]')?.getAttribute('data-act');
    if (act === 'again') api.playAgain(me.roomId).then(() => ctx.store.refresh()).catch((err) => toast(errorText(err)));
    if (act === 'leave') ctx.leave();
  });
  return {
    update(state) {
      const lb = state.leaderboard ?? [];
      const winners = lb.filter((r) => r.rank === 1).map((r) => r.nickname);
      ref('sub').textContent = winners.length > 1
        ? `${winners.join(' ve ')} birinciliği paylaştı. Tebrikler!`
        : winners.length ? `${winners[0]} kazandı. Tebrikler!` : '';
      ref('list').innerHTML = lb.map((r, i) => `
        <li data-testid="rank-${i + 1}">
          <span class="rank" aria-label="${r.rank}. sıra">${MEDALS[r.rank] ?? r.rank}</span>
          <span class="dot" style="background:${esc(r.color)}"></span>
          <span class="name">${esc(r.nickname)}${r.player_id === me.playerId ? ' (sen)' : ''}</span>
          <span class="score">${r.score}</span>
        </li>`).join('');
      const isOwner = state.room.owner_player_id === me.playerId;
      again.hidden = !isOwner;
      ref('note').textContent = isOwner ? 'Tekrar oyna: puanlar sıfırlanır, aynı odada devam edilir.' : 'Oda sahibi yeni oyunu başlatabilir.';
    },
    presence() {},
    unmount() {},
  };
}
