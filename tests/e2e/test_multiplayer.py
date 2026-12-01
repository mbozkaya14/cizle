# Canlı Supabase projesine karşı üç oyunculu uçtan uca test.
# Çalıştırma: CIZLE_BASE_URL=https://<kullanıcı>.github.io/cizle python3 -m pytest tests/e2e/test_multiplayer.py -v
# Supabase'de anonim giriş açık olmalı. Bütün takma adlar "E2E-" ile başlar.
import os
import random
import re
from pathlib import Path

import pytest

LIVE = os.environ.get('CIZLE_LIVE') == '1'
pytestmark = pytest.mark.skipif(not LIVE, reason='CIZLE_LIVE=1 değil (canlı sunucu gerekir)')

POOL = [l.split(',')[0] for l in (Path(__file__).parents[2] / 'data' / 'word_pool.csv').read_text().splitlines()[1:]]


def new_player(browser, base_url, name):
    ctx = browser.new_context(viewport={'width': 1200, 'height': 900})
    page = ctx.new_page()
    page.goto(f'{base_url}/#/')
    page.fill('#nick', name)
    return ctx, page


def make_room(browser, base_url, n=3):
    pages = []
    ctx, a = new_player(browser, base_url, 'E2E-A')
    a.click('[data-mode=create]')
    a.click('#go')
    a.wait_for_selector('[data-testid=room-code]', timeout=20000)
    code = a.inner_text('[data-testid=room-code]').strip()
    a.click('[data-act=secs][data-v="60"]')
    a.select_option('#target', '60')
    pages.append((ctx, a))
    for name in ['E2E-B', 'E2E-C'][: n - 1]:
        c, p = new_player(browser, base_url, name)
        p.goto(f'{base_url}/#/oda/{code}')
        p.fill('#nick', name)
        p.click('#go')
        p.wait_for_selector('[data-testid=room-code]', timeout=20000)
        pages.append((c, p))
    a.wait_for_function("!document.querySelector('[data-testid=start-btn]').disabled", timeout=20000)
    return code, pages


def drawer_page(pages, timeout=30000):
    first = pages[0][1]
    first.wait_for_function(
        "() => !!document.querySelector('[data-testid=reveal]') || !!document.querySelector('[data-testid=leaderboard]') || document.body.innerText.includes('kelime seçiyor') || !!document.querySelector('[data-testid=option-0]')",
        timeout=timeout)
    for _, p in pages:
        if p.query_selector('[data-testid=option-0]'):
            return p
    return None


def wrong_word(secret):
    return random.choice([w for w in POOL if len(w) == len(secret) and w != secret])


def play_turn(pages, wrong_first=False):
    d = None
    for _ in range(40):
        d = drawer_page(pages)
        if d or any(p.query_selector('[data-testid=leaderboard]') for _, p in pages):
            break
        pages[0][1].wait_for_timeout(500)
    if not d:
        return None
    d.click('[data-testid=option-0]')
    d.wait_for_selector('[data-testid=secret-word]', timeout=15000)
    secret = d.inner_text('[data-testid=secret-word]').strip()
    guessers = [p for _, p in pages if p is not d]
    for i, g in enumerate(guessers):
        g.wait_for_selector('[data-testid=guess-row-1]', timeout=15000)
        if wrong_first and i == 0:
            g.keyboard.type(wrong_word(secret))
            g.keyboard.press('Enter')
            g.wait_for_timeout(600)
        g.keyboard.type(secret)
        g.keyboard.press('Enter')
    for _, p in pages:
        p.wait_for_selector('[data-testid=reveal], [data-testid=leaderboard]', timeout=30000)
    return secret


def scores(page):
    return {el.get_attribute('data-testid'): el.inner_text() for el in page.query_selector_all('[data-testid^=score-]')}


def test_full_round_three_players(browser, base_url):
    code, pages = make_room(browser, base_url)
    a = pages[0][1]
    a.click('[data-testid=start-btn]')
    for turn in range(25):
        if any(p.query_selector('[data-testid=leaderboard]') for _, p in pages):
            break
        before = [scores(p) for _, p in pages]
        if play_turn(pages, wrong_first=(turn == 0)) is None:
            break
        a.wait_for_timeout(800)
        after = [scores(p) for _, p in pages]
        assert after[0] == after[1] == after[2], f'puanlar farklı: {after}'
        assert before != after or turn > 0
    for _, p in pages:
        p.wait_for_selector('[data-testid=leaderboard]', timeout=60000)
    boards = [p.inner_text('[data-testid=leaderboard]') for _, p in pages]
    assert boards[0] == boards[1] == boards[2]
    for c, _ in pages:
        c.close()


def test_patterns_visible_letters_hidden(browser, base_url):
    code, pages = make_room(browser, base_url)
    pages[0][1].click('[data-testid=start-btn]')
    d = drawer_page(pages)
    d.click('[data-testid=option-0]')
    d.wait_for_selector('[data-testid=secret-word]')
    secret = d.inner_text('[data-testid=secret-word]').strip()
    g1, g2 = [p for _, p in pages if p is not d]
    g1.wait_for_selector('[data-testid=guess-row-1]')
    wrong = wrong_word(secret)
    g1.keyboard.type(wrong)
    g1.keyboard.press('Enter')
    g1.wait_for_timeout(1500)
    pid = re.search(r'player-([0-9a-f-]{36})', g1.inner_html('.players-box li:has-text("(sen)")')).group(1)
    g2.wait_for_selector(f'[data-testid=pattern-{pid}] .mrow', timeout=10000)
    assert wrong not in g2.content()
    for c, _ in pages:
        c.close()


def test_all_clients_show_same_remaining_time(browser, base_url):
    code, pages = make_room(browser, base_url)
    pages[0][1].click('[data-testid=start-btn]')
    d = drawer_page(pages)
    d.click('[data-testid=option-0]')
    for _, p in pages:
        p.wait_for_selector('[data-testid=secret-word], [data-testid=guess-row-1]')
    vals = [int(p.get_attribute('[data-testid=timer]', 'data-remaining')) for _, p in pages]
    assert max(vals) - min(vals) <= 1, vals
    for c, _ in pages:
        c.close()


def test_reconnect_keeps_score_and_canvas(browser, base_url):
    code, pages = make_room(browser, base_url)
    pages[0][1].click('[data-testid=start-btn]')
    d = drawer_page(pages)
    d.click('[data-testid=option-0]')
    d.wait_for_selector('[data-testid=secret-word]')
    box = d.locator('canvas').bounding_box()
    d.mouse.move(box['x'] + 50, box['y'] + 50)
    d.mouse.down()
    d.mouse.move(box['x'] + 300, box['y'] + 200, steps=10)
    d.mouse.up()
    g = [p for _, p in pages if p is not d][0]
    g.wait_for_timeout(1000)
    before = scores(g)
    g.reload()
    g.wait_for_selector('[data-testid=guess-row-1]', timeout=20000)
    g.wait_for_timeout(2000)
    assert scores(g) == before
    # Tuval yeniden eşitlendi: boş beyaz değil
    nonwhite = g.evaluate("""() => { const c = document.querySelector('canvas'); const d = c.getContext('2d').getImageData(0, 0, c.width, c.height).data;
      let n = 0; for (let i = 0; i < d.length; i += 16) if (d[i] < 200) n++; return n; }""")
    assert nonwhite > 0
    for c, _ in pages:
        c.close()


def test_drawer_disconnect_ends_turn(browser, base_url):
    code, pages = make_room(browser, base_url)
    pages[0][1].click('[data-testid=start-btn]')
    d = drawer_page(pages)
    d.click('[data-testid=option-0]')
    d.wait_for_selector('[data-testid=secret-word]')
    others = [p for _, p in pages if p is not d]
    [c for c, p in pages if p is d][0].close()
    for p in others:
        p.wait_for_selector('[data-testid=reveal]', timeout=40000)
    for c, p in pages:
        if p is not d:
            c.close()
