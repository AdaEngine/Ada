import json
import tempfile
import threading
import unittest
from http.client import HTTPConnection
from http.server import ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

from dev_inbox import MARKER, inject_html, mailbox_handler, script


class InboxTests(unittest.TestCase):
    def test_injection_preserves_markup_and_only_adds_one_module(self):
        original = '<html><body>Привет</body></html>'.encode()
        injected = inject_html(original)
        self.assertEqual(injected.count(MARKER), 1)
        self.assertIn('Привет'.encode(), injected)
        self.assertEqual(inject_html(injected), injected)
        self.assertNotIn(MARKER, original)

    def test_shortcut_uses_shared_language_preference_and_local_inbox(self):
        ui = Path(__file__).resolve().parents[1]
        module = script(ui).decode()
        self.assertIn('Open test inbox', module)
        self.assertIn('Открыть тестовую почту', module)
        self.assertIn('from "/__dev/localization.js"', module)
        self.assertIn('http://127.0.0.1:28088/', module)
        self.assertNotIn(MARKER, (ui / 'index.html').read_bytes())


class MailboxTests(unittest.TestCase):
    def setUp(self):
        state = self.enterContext(tempfile.TemporaryDirectory())
        handler = mailbox_handler(Path(state) / 'inbox', 'test-mail-delivery', 'http://localhost:8180')
        server = self.enterContext(ThreadingHTTPServer(('127.0.0.1', 0), handler))
        thread = threading.Thread(target=server.serve_forever)
        thread.start()
        self.addCleanup(thread.join)
        self.addCleanup(server.shutdown)
        self.port = server.server_port

    def request(self, method='GET', body=None, headers=None):
        connection = HTTPConnection('127.0.0.1', self.port, timeout=5)
        try:
            connection.request(method, '/', body, headers or {})
            response = connection.getresponse()
            return response.status, response.read().decode()
        finally:
            connection.close()

    def deliver(self, address, code, timestamp):
        headers = {'Authorization': 'Bearer test-mail-delivery', 'Content-Type': 'application/json'}
        with patch('dev_inbox.time.time', return_value=timestamp):
            status, _ = self.request('POST', json.dumps({'to': address, 'code': code}), headers)
        self.assertEqual(status, 204)

    def test_returning_browser_sees_address_and_only_the_fresh_code(self):
        address = 'returning@example.test'
        self.deliver(address, '123456', 2000)
        with patch('dev_inbox.time.time', return_value=2600):
            status, listing = self.request()
        self.assertEqual(status, 200)
        self.assertIn(address, listing, 'The returning user still needs their test email address')
        self.assertNotIn('123456', listing)
        self.assertIn('Send code', listing)

        self.deliver(address, '654321', 2601)
        with patch('dev_inbox.time.time', return_value=2602):
            status, listing = self.request()
        self.assertEqual(status, 200)
        self.assertIn(f'{address}: <strong>654321</strong>', listing)
        self.assertNotIn('123456', listing)

    def test_empty_inbox_points_to_the_local_sign_in_page(self):
        status, listing = self.request(headers={'Accept-Language': 'ru-RU,ru;q=0.9,en;q=0.8'})
        self.assertEqual(status, 200)
        self.assertIn('href="http://localhost:8180/account"', listing)
        self.assertIn('Отправить код', listing)
