import os
import pytest
from playwright.sync_api import sync_playwright

BASE = os.environ.get('CIZLE_BASE_URL', 'http://localhost:8080')


@pytest.fixture(scope='session')
def browser():
    with sync_playwright() as p:
        kw = {'args': ['--no-sandbox']}
        if os.environ.get('CIZLE_BROWSER_CHANNEL', 'chrome'):
            kw['channel'] = os.environ.get('CIZLE_BROWSER_CHANNEL', 'chrome')
        b = p.chromium.launch(**kw)
        yield b
        b.close()


@pytest.fixture
def base_url():
    return BASE
