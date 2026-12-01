# Tuval testleri (yerel sunucu: python3 -m http.server -d web 8080)

def open_page(browser, base_url, **ctx):
    context = browser.new_context(**ctx)
    page = context.new_page()
    page.goto(f'{base_url}/canvas-test.html')
    page.wait_for_function('window.__ready === true', timeout=5000)
    return context, page


def drag(page, selector, points, touch=False):
    box = page.locator(selector).bounding_box()
    pts = [(box['x'] + box['width'] * x, box['y'] + box['height'] * y) for x, y in points]
    if touch:
        # Dokunmatik sürükleme: Pointer Events ile (pointerType=touch)
        page.evaluate('''([sel, pts]) => {
          const el = document.querySelector(sel);
          const ev = (type, [x, y]) => el.dispatchEvent(new PointerEvent(type, {
            pointerId: 7, pointerType: 'touch', clientX: x, clientY: y, bubbles: true, cancelable: true, isPrimary: true, buttons: 1 }));
          ev('pointerdown', pts[0]);
          for (const p of pts.slice(1)) ev('pointermove', p);
          ev('pointerup', pts[pts.length - 1]);
        }''', [selector, pts])
    else:
        page.mouse.move(*pts[0])
        page.mouse.down()
        for p in pts[1:]:
            page.mouse.move(*p, steps=3)
        page.mouse.up()
    page.wait_for_timeout(120)


def test_mouse_drag_creates_one_stroke_with_points(browser, base_url):
    ctx, page = open_page(browser, base_url)
    drag(page, '#a', [(0.1, 0.1), (0.3, 0.2), (0.5, 0.5), (0.7, 0.6)])
    strokes = page.evaluate('window.__canvases.a.strokes()')
    assert len(strokes) == 1
    assert len(strokes[0]['p']) >= 4
    assert all(0 <= x <= 1 and 0 <= y <= 1 for x, y in strokes[0]['p'])
    ctx.close()


def test_touch_drawing_does_not_scroll(browser, base_url):
    ctx, page = open_page(browser, base_url, viewport={'width': 390, 'height': 844}, has_touch=True, is_mobile=True)
    assert page.evaluate("getComputedStyle(document.querySelector('#a')).touchAction") == 'none'
    drag(page, '#a', [(0.2, 0.2), (0.4, 0.5), (0.6, 0.8)], touch=True)
    assert page.evaluate('window.scrollY') == 0
    assert len(page.evaluate('window.__canvases.a.strokes()')) == 1
    ctx.close()


def test_remote_messages_render_same_strokes(browser, base_url):
    ctx, page = open_page(browser, base_url)
    drag(page, '#a', [(0.1, 0.1), (0.9, 0.9)])
    page.evaluate("window.__canvases.a.setColor('#e4572e'); window.__canvases.a.setSize(2)")
    drag(page, '#a', [(0.9, 0.1), (0.1, 0.9)])
    page.wait_for_timeout(150)
    a = page.evaluate('window.__canvases.a.strokes()')
    b = page.evaluate('window.__canvases.b.strokes()')
    assert len(a) == 2
    assert a == b
    assert b[1]['c'] == '#e4572e' and b[1]['w'] == 2
    sid = page.evaluate('window.__canvases.a.undo()')
    page.wait_for_timeout(50)
    assert sid == a[1]['sid']
    assert page.evaluate('window.__canvases.b.strokes().length') == 1
    page.evaluate('window.__canvases.a.clear()')
    page.wait_for_timeout(50)
    assert page.evaluate('window.__canvases.b.strokes().length') == 0
    ctx.close()


def test_canvas_sync_replays_full_list(browser, base_url):
    ctx, page = open_page(browser, base_url)
    drag(page, '#a', [(0.1, 0.5), (0.9, 0.5)])
    page.evaluate("window.__canvases.b.applyRemote('clear', {})")
    page.evaluate("window.__canvases.b.applyRemote('canvas_sync', { strokes: window.__canvases.a.strokes() })")
    assert page.evaluate('window.__canvases.b.strokes()') == page.evaluate('window.__canvases.a.strokes()')
    ctx.close()


def test_not_editable_ignores_pointer(browser, base_url):
    ctx, page = open_page(browser, base_url)
    page.evaluate("document.querySelector('#b').scrollIntoView()")
    drag(page, '#b', [(0.1, 0.1), (0.5, 0.5)])
    assert page.evaluate('window.__canvases.b.strokes().length') == 0
    ctx.close()


def test_second_pointer_is_ignored(browser, base_url):
    ctx, page = open_page(browser, base_url)
    box = page.locator('#a').bounding_box()
    page.evaluate('''([x, y, w, h]) => {
      const el = document.querySelector('#a');
      const ev = (type, id, fx, fy) => el.dispatchEvent(new PointerEvent(type, {
        pointerId: id, pointerType: 'touch', clientX: x + w * fx, clientY: y + h * fy, bubbles: true, cancelable: true, buttons: 1 }));
      ev('pointerdown', 1, 0.1, 0.1);
      ev('pointermove', 1, 0.2, 0.2);
      ev('pointerdown', 2, 0.9, 0.9);   // avuç / ikinci parmak
      ev('pointermove', 2, 0.8, 0.8);
      ev('pointerup', 2, 0.8, 0.8);
      ev('pointermove', 1, 0.3, 0.3);
      ev('pointerup', 1, 0.3, 0.3);
    }''', [box['x'], box['y'], box['width'], box['height']])
    page.wait_for_timeout(100)
    strokes = page.evaluate('window.__canvases.a.strokes()')
    assert len(strokes) == 1
    assert all(x < 0.5 and y < 0.5 for x, y in strokes[0]['p']), strokes[0]['p']
    ctx.close()


def test_read_only_canvas_allows_page_scroll(browser, base_url):
    ctx, page = open_page(browser, base_url)
    assert page.evaluate("getComputedStyle(document.querySelector('#b')).touchAction") == 'auto'
    ctx.close()
