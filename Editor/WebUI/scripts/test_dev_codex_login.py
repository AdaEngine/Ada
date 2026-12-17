import base64
import importlib.util
import json
from collections import deque
from pathlib import Path
import queue
import threading
import unittest
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4


ORIGIN = 'http://localhost:8080'
VERIFY = 'https://auth.openai.com/codex/device'


class AppServer:
    def __init__(self):
        self.notifications = queue.Queue()
        self.events = deque()
        self.cancelled = threading.Event()
        self.opened = threading.Event()
        self.login_id = str(uuid4())

    def __enter__(self):
        return self

    def __exit__(self, *_):
        pass

    def rpc(self, method, params):
        if method == 'account/login/start':
            assert params == {'type': 'chatgptDeviceCode'}
            return {'type': 'chatgptDeviceCode', 'loginId': self.login_id,
                    'userCode': 'TEST-CODE', 'verificationUrl': VERIFY, 'private': 'never expose'}
        if method == 'account/login/cancel':
            assert params == {'loginId': self.login_id}
            self.cancelled.set()
            return {'status': 'canceled'}
        raise AssertionError(method)

    def read(self, timeout):
        self.opened.set()
        try:
            return self.notifications.get(timeout=timeout)
        except queue.Empty:
            raise TimeoutError from None


class LoginTests(unittest.TestCase):
    def setUp(self):
        self.assertIsNotNone(importlib.util.find_spec('dev_codex_login'), 'Missing device login lifecycle')
        import dev_codex_login as login
        self.login = login
        self.app = AppServer()
        self.catalog = {'id': 'local-codex', 'models': [{'id': 'test-model'}]}
        self.bridge = SimpleNamespace(executable='codex', directory=Path('.'), catalog=lambda client: self.catalog)
        self.bound = []
        self.owner = str(uuid4())
        self.session = str(uuid4())
        self.id = str(uuid4())

    def make_login(self, **kwargs):
        login = self.login.DeviceLogin(self.bridge, None, None, self.bound.append,
                                       client_factory=lambda *_: self.app, **kwargs)
        self.addCleanup(login.close)
        return login

    def test_only_initiating_session_sees_the_code_and_completion_enables_models(self):
        login = self.make_login()
        self.assertEqual(login.start(self.id, self.owner, self.session), (202, {'status': 'starting'}))
        self.assertTrue(self.app.opened.wait(2))
        self.assertEqual(login.status(self.id, self.owner, self.session),
                         (200, {'status': 'pending', 'userCode': 'TEST-CODE', 'verificationUrl': VERIFY}))
        self.assertEqual(login.status(self.id, self.owner, str(uuid4()))[0], 404)
        self.assertEqual(login.cancel(self.id, str(uuid4()), self.session)[0], 404)
        self.assertEqual(login.start(str(uuid4()), self.owner, self.session)[0], 409)
        self.app.notifications.put({'method': 'account/login/completed',
                                    'params': {'loginId': self.app.login_id, 'success': True}})
        self.assertTrue(login.attempt.finished.wait(2))
        self.assertEqual(login.status(self.id, self.owner, self.session), (200, {'status': 'connected'}))
        self.assertEqual(login.connection(), (self.catalog, self.owner))
        self.assertEqual(self.bound, [self.owner])

    def test_cancel_clears_code_and_releases_the_attempt(self):
        login = self.make_login()
        login.start(self.id, self.owner, self.session)
        self.assertTrue(self.app.opened.wait(2))
        self.assertEqual(login.cancel(self.id, self.owner, self.session), (200, {'status': 'cancelled'}))
        self.assertTrue(login.attempt.finished.wait(2))
        self.assertTrue(self.app.cancelled.is_set())
        self.assertEqual(login.status(self.id, self.owner, self.session), (200, {'status': 'cancelled'}))
        self.assertEqual(login.start(str(uuid4()), self.owner, self.session)[0], 202)

    def test_expiry_clears_code_and_requests_cancellation(self):
        login = self.make_login(lifetime=0.01)
        login.start(self.id, self.owner, self.session)
        self.assertTrue(login.attempt.finished.wait(2))
        self.assertEqual(login.status(self.id, self.owner, self.session), (200, {'status': 'expired'}))
        self.assertTrue(self.app.cancelled.is_set())
        self.assertEqual(self.bound, [])

    def test_origin_and_identity_are_checked_before_the_attempt_is_read(self):
        token = 'header.' + base64.urlsafe_b64encode(
            json.dumps({'sub': self.owner, 'sid': self.session}).encode()).decode().rstrip('=') + '.signature'
        request = SimpleNamespace(command='GET', headers={'Origin': 'http://foreign.test'},
                                  path='/v1/ai/local-codex/login/' + self.id)
        login = self.make_login()
        with patch.object(self.login, 'respond') as respond, patch.object(self.login, 'upstream') as upstream:
            self.assertTrue(self.login.handle_login(request, login, ORIGIN))
            self.assertEqual(respond.call_args.args[1], 403)
            upstream.assert_not_called()
            request.headers = {'Cookie': '__Host-ada_session=' + token, 'Sec-Fetch-Site': 'same-origin'}
            upstream.return_value = (401, b'{}')
            self.login.handle_login(request, login, ORIGIN)
            self.assertEqual(respond.call_args.args[1], 401)
            upstream.return_value = (200, json.dumps({'id': self.owner}).encode())
            login.start(self.id, self.owner, self.session)
            self.assertTrue(self.app.opened.wait(2))
            self.login.handle_login(request, login, ORIGIN)
            self.assertEqual(respond.call_args.args[2]['userCode'], 'TEST-CODE')


if __name__ == '__main__':
    unittest.main()
