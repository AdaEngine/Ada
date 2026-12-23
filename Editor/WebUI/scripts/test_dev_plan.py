"""Local plan contract. No paid calls or real credentials."""
import importlib.util
from pathlib import Path
import unittest

spec = importlib.util.spec_from_file_location('dev_cloud', Path(__file__).with_name('dev-cloud.py'))
dev = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dev)


class PlanBoundaryTests(unittest.TestCase):
    def test_state_outside_static_files(self):
        website = Path.cwd() / 'public'
        dev.check_private_state(Path.cwd() / 'state', website)
        with self.assertRaises(ValueError):
            dev.check_private_state(website / 'assets' / '..' / 'state', website)

    def test_session_lost_during_exchange(self):
        import tempfile
        from unittest.mock import patch
        from dev_plan_auth import PlanError
        with tempfile.TemporaryDirectory() as folder:
            plan = dev.LocalPlan(Path(folder))
            self.addCleanup(plan.close)
            session = ('ada', 'tab')
            start = plan.start(session, True)
            plan.find(session, start['id']).result = ('client', 'code')
            grant = dict(client='one', sub='owner', account='example', access='secret', refresh='secret')
            with patch('dev_plan.exchange', return_value=grant), patch('dev_plan.verified_session', return_value=(401, None)):
                with self.assertRaises(PlanError):
                    plan.commit(session, start['id'], object())
            self.assertEqual(plan.status(session)['status'], 'disconnected')

    def test_plan_paths_never_proxy_to_cloud(self):
        for suffix in ('', '/generate', '/authorize?launch=private', '/attempts', '/anything'):
            self.assertIsNone(dev.route('/v1/ai/chatgpt-plan' + suffix))
        self.assertEqual(dev.route('/v1/ai/generate'), 28090)

    def test_isolated_sign_in_and_restart(self):
        import http.client
        import tempfile
        from urllib.parse import parse_qs, urlencode, urlsplit
        from unittest.mock import patch

        with tempfile.TemporaryDirectory() as folder:
            self.assertTrue(hasattr(dev, 'LocalPlan'), 'Local plan is not available')
            root = Path(folder)
            plan = dev.LocalPlan(root)
            self.addCleanup(plan.close)
            session = ('ada', 'session')
            first = plan.start(session, False)
            second = plan.start(session, False)
            with self.assertRaises(ValueError):
                plan.launch(session, first['id'])
            with self.assertRaises(ValueError):
                plan.launch(('ada', 'other'), second['id'])
            url = plan.launch(session, second['id'])
            args = parse_qs(urlsplit(url).query)
            self.assertEqual(args['client_id'], ['dynamic_agent_client'])
            self.assertEqual(args['code_challenge_method'], ['S256'])
            with self.assertRaises(ValueError):
                plan.launch(session, second['id'])
            target = urlsplit(args['redirect_uri'][0])
            self.assertEqual(target.hostname, '127.0.0.1')

            def callback(state):
                client = http.client.HTTPConnection(target.hostname, target.port, timeout=3)
                try:
                    query = urlencode(dict(code='approval', state=state, client_id='issued'))
                    client.request('GET', target.path + '?' + query)
                    return client.getresponse().status
                finally:
                    client.close()

            self.assertEqual(callback('untrusted'), 400)
            self.assertEqual(callback(args['state'][0]), 200)
            self.assertEqual(plan.status(session)['status'], 'disconnected')
            self.assertEqual(plan.poll(session, second['id'])['status'], 'authorized')
            credentials = dict(client='issued', sub='verified', account='example', access='private',
                               refresh='private', expires=4102444800)
            with patch('dev_plan.exchange', return_value=credentials):
                plan.commit(session, second['id'])
            self.assertEqual(plan.status(session)['status'], 'connected')
            self.assertNotIn('private', str(plan.status(session)))
            self.assertEqual(plan.status(('other', 'owner'))['status'], 'disconnected')
            plan.close()
            restored = dev.LocalPlan(root)
            self.addCleanup(restored.close)
            self.assertEqual(restored.status(session)['status'], 'connected')
            with patch('dev_plan.revoke', return_value=True):
                restored.disconnect(session, restored.status(session)['connectionID'])
            again = restored.start(session, False)
            redirect = parse_qs(urlsplit(restored.launch(session, again['id'])).query)
            self.assertEqual(redirect['client_id'], ['issued'])
            self.assertEqual(redirect['ext_agent_host_id'], args['ext_agent_host_id'])
            restored.cancel(session, again['id'])
            with self.assertRaises(ValueError):
                restored.commit(session, again['id'])

    def test_return_to_registered_account(self):
        import tempfile
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as folder, patch('dev_plan.revoke', return_value=True):
            plan = dev.LocalPlan(Path(folder))
            self.addCleanup(plan.close)
            session = ('ada', 'tab')
            for name in ('first', 'second'):
                start = plan.start(session, True)
                plan.find(session, start['id']).result = (name, 'code')
                grant = dict(client=name, sub=name, account=name, access='secret', refresh='secret')
                with patch('dev_plan.exchange', return_value=grant):
                    plan.commit(session, start['id'])
            saved, = plan.status(session)['alternatives']
            self.assertEqual(saved['account'], 'first')
            self.assertNotIn('secret', str(saved))
            with self.assertRaises(ValueError):
                plan.start(('another', 'tab'), False, saved['id'])
            again = plan.start(session, False, saved['id'])
            self.assertIn('client_id=first', plan.launch(session, again['id']))
            self.assertEqual(plan.status(session)['account'], 'second')
            third = plan.start(session, True)
            plan.find(session, third['id']).result = ('third', 'code')
            grant = dict(client='third', sub='third', account='first', access='secret', refresh='secret')
            with patch('dev_plan.exchange', return_value=grant):
                plan.commit(session, third['id'])
            self.assertEqual(plan.status(session)['account'], 'first (2)')
            self.assertEqual(plan.status(session)['alternatives'][0]['account'], 'first (1)')

    def test_disconnect_and_browser_stop_interrupt_stalled_turn(self):
        import socket
        import tempfile
        from unittest.mock import patch
        from dev_plan_responses import ActiveTurn
        from dev_plan_auth import PlanError
        with tempfile.TemporaryDirectory() as folder, patch('dev_plan.revoke', return_value=True):
            plan = dev.LocalPlan(Path(folder))
            self.addCleanup(plan.close)
            session = ('ada', 'tab')
            plan.store.write(plan.key(session), dict(client='one', sub='owner', welcomed=True, access='a',
                                                     refresh='r', connectionID='active'))
            for disconnect in (False, True):
                browser, edge = socket.socketpair()
                upstream, provider = socket.socketpair()
                with browser, edge, upstream, provider, ActiveTurn(plan, session, 'active', edge) as turn:
                    turn.attach(upstream)
                    provider.settimeout(2)
                    if disconnect:
                        plan.disconnect(session, 'active')
                    else:
                        browser.close()
                    self.assertEqual(provider.recv(1), b'')
                    with self.assertRaises(PlanError):
                        turn.attach(upstream)


    def test_signed_grant_checks_identity_scope_and_rotating_credentials(self):
        import json
        import time
        from types import SimpleNamespace
        from unittest.mock import patch

        from cryptography.hazmat.primitives.asymmetric import rsa
        import jwt
        import dev_plan_auth as auth

        key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
        public = json.loads(jwt.algorithms.RSAAlgorithm.to_jwk(key.public_key()))
        claims = dict(iss=auth.ISSUER, aud='issued', nonce='fresh', sub='owner',
                      exp=int(time.time()) + 600, iat=int(time.time()))
        attempt = SimpleNamespace(result=('issued', 'code'), nonce='fresh', redirect='http://127.0.0.1:1234/auth/callback',
                                  verifier='verifier', previous=None)
        response = dict(access_token='access', refresh_token='refresh', expires_in=600, scope=auth.SCOPE)

        def upstream(url, *, form=None):
            if url == auth.TOKEN_URL:
                self.assertEqual(form['client_id'], 'issued')
                self.assertEqual(form['resource'], auth.RESOURCE)
                if form['grant_type'] == 'refresh_token':
                    self.assertEqual(form['refresh_token'], 'refresh')
                    return dict(access_token='renewed', refresh_token='rotated', expires_in=3600)
                self.assertEqual(form['redirect_uri'], attempt.redirect)
                token = jwt.encode(claims, key, algorithm='RS256', headers={'kid': 'current'})
                return dict(response, id_token=token)
            if url.endswith('openid-configuration'):
                return dict(issuer=auth.ISSUER, jwks_uri=auth.ISSUER + '/keys')
            self.assertEqual(url, auth.ISSUER + '/keys')
            return {'keys': [dict(public, kid='current')]}

        with patch.object(auth, 'request_json', upstream):
            record = auth.exchange(attempt)
            self.assertEqual(record['sub'], 'owner')
            self.assertEqual(auth.refresh(record)['refresh'], 'rotated')
            for field, invalid in [('aud', 'other'), ('iss', 'other'), ('nonce', 'old'), ('exp', 1)]:
                with self.subTest(field=field), patch.dict(claims, {field: invalid}):
                    with self.assertRaises((jwt.InvalidTokenError, ValueError)):
                        auth.exchange(attempt)
            with patch.dict(response, scope='openid'), self.assertRaises(auth.PlanError):
                auth.exchange(attempt)
            attempt.previous = {'sub': 'another'}
            with self.assertRaises(ValueError):
                auth.exchange(attempt)

    def test_competing_sessions_and_renewals(self):
        from concurrent.futures import ThreadPoolExecutor
        import tempfile
        from unittest.mock import patch
        from dev_plan_auth import PlanError

        with tempfile.TemporaryDirectory() as folder:
            plan = dev.LocalPlan(Path(folder))
            self.addCleanup(plan.close)
            first, second = ('a', 'session'), ('a', 'other')
            active = plan.start(first, False)['id']
            competing = plan.start(second, False)['id']
            grant = dict(client='client', account='test', sub='owner', access='old', refresh='renewal', expires=1)
            plan.find(first, active).result = ('client', 'code')
            with patch('dev_plan.exchange', return_value=grant):
                plan.commit(first, active)
            with self.assertRaises(ValueError):
                plan.poll(second, competing)
            connection = plan.status(first)['connectionID']
            with self.assertRaises(PlanError):
                plan.token(('b', 'other'), connection)
            record = plan.current(first, connection)
            with patch('dev_plan.refresh', return_value=dict(record, access='new', expires=4102444800)) as renew:
                with ThreadPoolExecutor(max_workers=2) as pool:
                    self.assertEqual(list(pool.map(lambda s: plan.token(s, connection), (first, second))), ['new', 'new'])
                renew.assert_called_once()
            with patch('dev_plan.revoke', return_value=False):
                self.assertFalse(plan.disconnect(first, connection)['revoked'])
            with self.assertRaises(PlanError):
                plan.token(first, connection)
            plan.close()

