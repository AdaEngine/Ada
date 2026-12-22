import importlib.util
from base64 import urlsafe_b64encode
import json
from pathlib import Path
import tempfile
import threading
import unittest
from http.client import HTTPConnection
from http.server import ThreadingHTTPServer
from types import SimpleNamespace
from unittest.mock import patch
from uuid import uuid4

import dev_codex_login

spec = importlib.util.spec_from_file_location('dev_cloud', Path(__file__).with_name('dev-cloud.py'))
dev = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dev)


class RoutingTests(unittest.TestCase):
    def test_public_api_boundaries(self):
        self.assertEqual(dev.route('/v1/workspaces/123/history?limit=10'), 28091)
        self.assertEqual(dev.route('/v1/ai/generate'), 28090)
        self.assertEqual(dev.route('/v1/auth/email/verify'), 28081)
        for path in ['/internal/metrics', '/v1/workspaces-evil', '/v1/unknown', '/studio/']:
            self.assertIsNone(dev.route(path))


class FrontendTests(unittest.TestCase):
    def test_player_negotiates_existing_gzip_without_changing_content(self):
        import gzip
        from functools import partial
        from playground_static import PlayerHandler
        with tempfile.TemporaryDirectory() as folder:
            wasm = Path(folder) / "game.wasm"
            wasm.write_bytes(b"wasm fixture")
            compressed = wasm.with_suffix(".wasm.gz")
            compressed.write_bytes(gzip.compress(wasm.read_bytes()))
            with ThreadingHTTPServer(("127.0.0.1", 0), partial(PlayerHandler, directory=folder)) as server:
                thread = threading.Thread(target=server.serve_forever)
                thread.start()
                try:
                    for accepts, encoded in [("gzip", True), ("br, GZip;q=0.5", True), ("gzip;q=0, *", False), ("identity", False)]:
                        conn = HTTPConnection(*server.server_address, timeout=5)
                        conn.request("GET", "/game.wasm?v=1", headers={"Accept-Encoding": accepts})
                        res = conn.getresponse()
                        self.assertEqual(res.status, 200)
                        self.assertEqual(res.getheader("Vary"), "Accept-Encoding")
                        self.assertEqual(res.getheader("Content-Type"), "application/wasm")
                        self.assertEqual(res.getheader("Content-Encoding"), "gzip" if encoded else None)
                        data = res.read()
                        self.assertEqual(len(data), int(res.getheader("Content-Length")))
                        self.assertEqual(gzip.decompress(data) if encoded else data, wasm.read_bytes())
                        conn.close()
                finally:
                    server.shutdown()
                    thread.join()


    def test_all_public_screens_use_one_entry(self):
        from playground_static import target, redirect
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            site = root / 'site'
            ui = root / 'ui'
            site.mkdir()
            ui.mkdir()
            (ui / 'index.html').write_text('one shell')
            for path in ['/games', '/games/a', '/create', '/projects/private', '/account?code=x', '/publications/page', '/cloud/projects/new', '/legal/privacy']:
                self.assertEqual(target(path, site, ui), ui / 'index.html')
            for path in ['/', '/studio', '/studio/']:
                self.assertEqual(redirect(path), '/games')
            self.assertEqual(target('/studio/studio.js', site, ui), ui / 'studio.js')
            self.assertEqual(target('/studio/%2e%2e/private', site, ui), ui / '__missing__')


class StorageTests(unittest.TestCase):
    def test_acknowledged_objects_survive_emulator_restart(self):
        import boto3
        from moto.server import ThreadedMotoServer
        from dev_storage import persistent_s3
        with tempfile.TemporaryDirectory() as directory:
            for turn in range(3):
                moto = ThreadedMotoServer(ip_address='127.0.0.1', port=0, verbose=False)
                moto.start()
                host, port = moto.get_host_and_port()
                connection = HTTPConnection(host, port, timeout=5)
                try:
                    connection.request('POST', '/moto-api/reset', body=b'{}')
                    with connection.getresponse() as response:
                        self.assertEqual(response.status, 200)
                finally:
                    connection.close()
                options = dict(aws_access_key_id='test', aws_secret_access_key='test', region_name='us-east-1')
                inner = boto3.client('s3', endpoint_url=f'http://{host}:{port}', **options)
                handler = persistent_s3(inner, 'test-bucket', directory, lambda h, _, port=port: dev.forward(h, port))
                server = ThreadingHTTPServer(('127.0.0.1', 0), handler)
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                client = boto3.client('s3', endpoint_url=f'http://127.0.0.1:{server.server_port}', **options)
                try:
                    if turn == 0:
                        client.put_object(Bucket='test-bucket', Key='workspaces/test.json', Body=b'first', ContentType='application/json')
                        self.assertEqual(len(list(Path(directory).glob('*.object'))), 1)
                    elif turn == 1:
                        obj = client.get_object(Bucket='test-bucket', Key='workspaces/test.json')
                        self.assertEqual(obj['Body'].read(), b'first')
                        self.assertEqual(obj['ContentType'], 'application/json')
                        client.delete_object(Bucket='test-bucket', Key='workspaces/test.json')
                    else:
                        self.assertEqual(client.list_objects_v2(Bucket='test-bucket').get('KeyCount'), 0)
                finally:
                    server.shutdown()
                    server.server_close()
                    moto.stop()


class CodexPreferenceTests(unittest.TestCase):
    def test_explicit_choice_is_remembered_and_can_be_disabled(self):
        with tempfile.TemporaryDirectory() as folder:
            state = Path(folder)
            self.assertFalse(dev.codex_preference(state))
            self.assertTrue(dev.codex_preference(state, True))
            dev.remember_codex_preference(state, True)
            self.assertTrue(dev.codex_preference(state))
            self.assertFalse(dev.codex_preference(state, False))
            dev.remember_codex_preference(state, False)
            self.assertFalse(dev.codex_preference(state))

    def test_public_development_config_contains_catalog_metadata_only(self):
        self.assertEqual(dev.development_studio_config(None), {'development': True, 'codexEnabled': False, 'providers': []})
        provider = {'id': 'local-codex', 'transport': 'codex', 'models': [{'id': 'listed'}]}
        self.assertEqual(dev.development_studio_config(provider)['providers'], [provider])

    def test_explicit_flags_preserve_browser_account_ownership(self):
        with tempfile.TemporaryDirectory() as folder:
            state = Path(folder)
            owner = str(uuid4())
            dev.remember_codex_preference(state, True, owner)
            dev.remember_codex_preference(state, False, device_disabled=True)
            self.assertEqual(dev.codex_options(state), {'codex': False, 'codexOwner': owner, 'codexDeviceDisabled': True})
            dev.remember_codex_preference(state, True, device_disabled=False)
            self.assertEqual(dev.codex_options(state), {'codex': True, 'codexOwner': owner, 'codexDeviceDisabled': False})

    def test_existing_explicit_opt_out_disables_browser_sign_in(self):
        with tempfile.TemporaryDirectory() as folder:
            state = Path(folder)
            self.assertFalse(dev.codex_options(state).get('codexDeviceDisabled', False))
            (state / 'development-options.json').write_text('{"codex": false}')
            self.assertTrue(dev.codex_options(state)['codexDeviceDisabled'])


class DeviceAdmissionTests(unittest.TestCase):
    def test_cookie_and_bearer_are_never_validated_as_one_credential(self):
        owner, session, other_session = map(str, (uuid4(), uuid4(), uuid4()))

        def token(sid):
            payload = urlsafe_b64encode(json.dumps({'sub': owner, 'sid': sid}).encode()).decode().rstrip('=')
            return f'header.{payload}.signature'

        handler = SimpleNamespace(headers={'Cookie': f'__Host-ada_session={token(session)}',
                                           'Authorization': f'Bearer\t{token(other_session)}'})
        with patch.object(dev_codex_login, 'upstream', return_value=(200, json.dumps({'id': owner}))) as upstream:
            self.assertEqual(dev_codex_login.verified_session(handler), (200, (owner, session)))
            upstream.assert_called_with(handler, '/v1/me', {'Authorization': f'Bearer {token(session)}'})
            handler.headers['Authorization'] = f'Bearer {token(other_session)}'
            self.assertEqual(dev_codex_login.verified_session(handler), (200, (owner, other_session)))
            upstream.assert_called_with(handler, '/v1/me', {'Authorization': f'Bearer {token(other_session)}'})

    def test_originless_browser_reads_require_same_origin(self):
        path = dev_codex_login.PATH + '/' + str(uuid4())
        with patch.object(dev_codex_login, 'respond') as respond, patch.object(dev_codex_login, 'verified_session') as auth:
            for site in ('same-site', 'cross-site', 'none'):
                handler = SimpleNamespace(headers={'Sec-Fetch-Site': site}, path=path, command='GET')
                self.assertTrue(dev_codex_login.handle_login(handler, None, 'http://localhost:8080'))
                self.assertEqual(respond.call_args.args[1], 403)
            auth.assert_not_called()


if __name__ == '__main__':
    unittest.main()
