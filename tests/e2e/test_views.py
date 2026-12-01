# Görünüm testleri: web/preview.html sahte durumla çalışır (sunucu gerekmez).

def open_preview(browser, base_url, ekran):
    ctx = browser.new_context()
    page = ctx.new_page()
    page.goto(f'{base_url}/preview.html?ekran={ekran}')
    page.wait_for_function('window.__ready === true', timeout=5000)
    return ctx, page


def test_remounted_lobby_fires_each_action_once(browser, base_url):
    ctx, page = open_preview(browser, base_url, 'lobi-sahip')
    page.evaluate('window.__remount()')
    page.evaluate('window.__remount()')
    page.evaluate('window.__calls.length = 0')
    page.click('[data-testid=start-btn]')
    page.wait_for_timeout(100)
    assert page.evaluate("window.__calls.filter(c => c === 'startGame').length") == 1
    ctx.close()


def test_game_requests_canvas_on_subscribe(browser, base_url):
    ctx, page = open_preview(browser, base_url, 'tahmin')
    page.evaluate('window.__sent.length = 0')
    page.evaluate('window.__view.onSubscribed()')
    assert page.evaluate("window.__sent.filter(s => s[0] === 'canvas_sync_request').length") == 1
    ctx.close()


def test_option_double_click_chooses_once(browser, base_url):
    ctx, page = open_preview(browser, base_url, 'secim')
    page.evaluate('window.__calls.length = 0')
    page.dblclick('[data-testid=option-1]')
    page.wait_for_timeout(100)
    assert page.evaluate("window.__calls.filter(c => c === 'chooseWord').length") == 1
    ctx.close()
