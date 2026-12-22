"""Device authorization for the loopback Studio development edge."""
from __future__ import annotations

import base64
from dataclasses import dataclass, field
from http.cookies import CookieError, SimpleCookie
import json
import logging
import re
import threading
import time
from urllib.parse import urlsplit
from uuid import UUID

from dev_codex import Client, CodexError, upstream

PATH = '/v1/ai/local-codex/login'
VERIFICATION_URL = 'https://auth.openai.com/codex/device'


@dataclass
class Attempt:
    id: str
    owner: str
    session: str
    status: str = 'starting'
    code: str | None = None
    stop: threading.Event = field(default_factory=threading.Event)
    finished: threading.Event = field(default_factory=threading.Event)


class DeviceLogin:
    def __init__(self, bridge, provider, owner, remember, *, client_factory=Client, lifetime=900):
        self.bridge = bridge
        self.provider = provider
        self.owner = owner
        self.remember = remember
        self.client_factory = client_factory
        self.lifetime = lifetime
        self.lock = threading.Lock()
        self.attempt = None

    def connection(self):
        with self.lock:
            return self.provider, self.owner

    def start(self, id, owner, session):
        with self.lock:
            if self.bridge is None:
                return 503, {'status': 'unavailable'}
            if self.provider or (self.owner and self.owner != owner):
                return 409, {'status': 'linked'}
            if self.attempt and not self.attempt.finished.is_set():
                return 409, {'status': 'busy'}
            attempt = self.attempt = Attempt(id, owner, session)
            threading.Thread(target=self.run, args=(attempt,), daemon=True).start()
            return 202, {'status': 'starting'}

    def find(self, id, owner, session):
        attempt = self.attempt
        if attempt and (attempt.id, attempt.owner, attempt.session) == (id, owner, session):
            return attempt
        return None

    def status(self, id, owner, session):
        with self.lock:
            attempt = self.find(id, owner, session)
            if attempt is None:
                return 404, {'status': 'missing'}
            if attempt.code:
                return 200, {'status': 'pending', 'userCode': attempt.code,
                             'verificationUrl': VERIFICATION_URL}
            return 200, {'status': attempt.status}

    def cancel(self, id, owner, session):
        with self.lock:
            attempt = self.find(id, owner, session)
            if attempt is None:
                return 404, {'status': 'missing'}
            self.stop_attempt(attempt)
            status = attempt.status
        if status == 'cancelled':
            attempt.finished.wait(1)
        return 200, {'status': status}

    @staticmethod
    def stop_attempt(attempt):
        if attempt.status in ('starting', 'pending', 'verifying'):
            attempt.status, attempt.code = 'cancelled', None
            attempt.stop.set()

    def close(self):
        with self.lock:
            attempt = self.attempt
            if attempt:
                self.stop_attempt(attempt)
        if attempt:
            attempt.finished.wait(2)

    def run(self, attempt):
        try:
            with self.client_factory(self.bridge.executable, self.bridge.directory, attempt.stop) as client:
                if attempt.stop.is_set():
                    return
                try:
                    result = client.rpc('account/login/start', {'type': 'chatgptDeviceCode'})
                except CodexError as error:
                    if error.code not in (-32601, -32602):
                        raise
                    with self.lock:
                        if not attempt.stop.is_set():
                            attempt.status = 'unsupported'
                    return
                login_id = result['loginId']
                code = result.get('userCode')
                if (result.get('type') != 'chatgptDeviceCode'
                        or result.get('verificationUrl') != VERIFICATION_URL
                        or not isinstance(code, str) or not re.fullmatch(r'[A-Z0-9-]{4,24}', code)):
                    raise CodexError('Invalid device authorization response')
                with self.lock:
                    if not attempt.stop.is_set():
                        attempt.status, attempt.code = 'pending', code
                completed = self.wait(client, login_id, attempt)
                if completed is None:
                    with self.lock:
                        if not attempt.stop.is_set():
                            attempt.status, attempt.code = 'expired', None
                    try:
                        client.rpc('account/login/cancel', {'loginId': login_id})
                    except (CodexError, TimeoutError, OSError):
                        pass  # The attempt-owned process closes even if cancellation has no reply.
                    return
                with self.lock:
                    if attempt.stop.is_set():
                        return
                    attempt.code = None
                    if completed.get('success') is not True:
                        error = str(completed.get('error', '')).lower()
                        attempt.status = 'expired' if 'expired' in error else 'failed'
                        return
                    attempt.status = 'verifying'
                provider = self.bridge.catalog(client)
                if not provider['models']:
                    raise CodexError('Codex returned an empty model catalog')
                with self.lock:
                    if not attempt.stop.is_set():
                        self.remember(attempt.owner)
                        self.provider, self.owner = provider, attempt.owner
                        attempt.status = 'connected'
        except InterruptedError:
            pass
        except Exception:
            # OAuth diagnostics can contain private fields. Return a localized status only.
            logging.warning('Local Codex device authorization could not complete')
            with self.lock:
                if attempt.status in ('starting', 'pending', 'verifying'):
                    attempt.status, attempt.code = 'failed', None
        finally:
            attempt.finished.set()

    def wait(self, client, login_id, attempt):
        deadline = time.monotonic() + self.lifetime
        while not attempt.stop.is_set() and (remaining := deadline - time.monotonic()) > 0:
            try:
                event = client.events.popleft() if client.events else client.read(timeout=min(.25, remaining))
            except TimeoutError:
                continue
            if event.get('method') == 'account/login/completed' and event['params'].get('loginId') == login_id:
                return event['params']
        return None


def verified_session(handler):
    try:
        bearer = re.fullmatch(r'Bearer +([A-Za-z0-9._-]+)', handler.headers.get('Authorization', ''), re.IGNORECASE)
        if bearer:
            token = bearer[1]
        else:
            cookie = SimpleCookie(handler.headers.get('Cookie', ''))
            token = cookie['__Host-ada_session'].value
    except (KeyError, CookieError):
        return 401, None
    # Forward one credential so the session claim is always drawn from the exact
    # token Identity verified. The session remains stable when access tokens rotate.
    if not re.fullmatch(r'[A-Za-z0-9._-]+', token):
        return 401, None
    status, data = upstream(handler, '/v1/me', {'Authorization': f'Bearer {token}'})
    if status != 200:
        return status, None
    try:
        owner = json.loads(data)['id']
        payload = token.split('.')[1]
        claims = json.loads(base64.urlsafe_b64decode(payload + '=' * (-len(payload) % 4)))
        session = claims['sid']
        UUID(owner)
        UUID(session)
        if claims['sub'] == owner:
            return 200, (owner, session)
    except (ValueError, KeyError, TypeError, IndexError, AttributeError):
        pass
    return 401, None


def respond(handler, status, value):
    data = json.dumps(value).encode()
    handler.send_response(status)
    handler.send_header('Content-Type', 'application/json')
    handler.send_header('Cache-Control', 'no-store')
    handler.send_header('X-Content-Type-Options', 'nosniff')
    handler.send_header('Content-Length', str(len(data)))
    handler.end_headers()
    if handler.command != 'HEAD':
        handler.wfile.write(data)


def handle_login(handler, login, origin):
    path = urlsplit(handler.path).path
    if path != PATH and not path.startswith(PATH + '/'):
        return False
    id = path.removeprefix(PATH + '/')
    method = handler.command
    request_origin = handler.headers.get('Origin')
    fetch_site = handler.headers.get('Sec-Fetch-Site')
    local_read = method == 'GET' and request_origin is None and fetch_site == 'same-origin'
    if fetch_site not in (None, 'same-origin') or (request_origin != origin and not local_read):
        respond(handler, 403, {'status': 'forbidden'})
        return True
    try:
        valid = str(UUID(id)) == id
    except ValueError:
        valid = False
    if not valid:
        respond(handler, 404, {'status': 'missing'})
        return True
    actions = {'POST': login.start, 'GET': login.status, 'DELETE': login.cancel}
    if method not in actions:
        respond(handler, 405, {'status': 'unsupported'})
        return True
    try:
        status, identity = verified_session(handler)
    except (OSError, TimeoutError):
        status, identity = 503, None
    if identity is None:
        respond(handler, status if status < 500 else 503, {'status': 'unavailable'})
    else:
        respond(handler, *actions[method](id, *identity))
    return True
