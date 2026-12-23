"""OpenAI public-client authorization. All secrets stay in the local launcher."""
import base64
import hashlib
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import secrets
import tempfile
import threading
import time
from urllib.parse import parse_qs, urlencode, urlsplit
from uuid import uuid4

import requests

ISSUER = 'https://auth.openai.com'
RESOURCE = 'https://api.openai.com/v1'
TOKEN_URL = ISSUER + '/api/accounts/oauth/token'
SCOPE = 'chatgpt.tokens.use.direct'


class PlanError(Exception):
    def __init__(self, reason, status=502):
        super().__init__(reason)
        self.reason = reason
        self.status = status


def read_json(response):
    with response:
        raw = bytearray()
        for chunk in response.iter_content(16384):
            raw.extend(chunk)
            if len(raw) > 2_097_152:
                raise PlanError('invalid_response')
        return parse_response(response.status_code, raw)


def parse_response(status, raw):
    data = json.loads(raw) if raw else {}
    if not isinstance(data, dict):
        raise PlanError('invalid_response')
    if status != 200:
        error = data.get('error')
        code = (error.get('code') or error.get('type')) if isinstance(error, dict) else error or data.get('code')
        if code == 'invalid_grant' or status == 401:
            raise PlanError('reauthorize', 403)
        if status == 429:
            raise PlanError(rate_reason(code), 429)
        raise PlanError('unavailable')
    return data


def rate_reason(code):
    if code in ('subscription_sharing_usage_limit_exceeded', 'usage_limit_reached', 'insufficient_quota', 'usage_limit_exceeded'):
        return 'limited'
    return 'throttled'


def request_json(url, *, form=None, access=None):
    headers = {'Authorization': 'Bearer ' + access} if access else {}
    return read_json(requests.request('POST' if form else 'GET', url, data=form, headers=headers,
                                      stream=True, timeout=(5, 15), allow_redirects=False))


def endpoint(field):
    doc = request_json(ISSUER + '/.well-known/openid-configuration')
    url = doc[field]
    if doc['issuer'] != ISSUER or not url.startswith(ISSUER + '/'):
        raise ValueError('Invalid discovery document')
    return url


def verify_identity(token, client, nonce):
    import jwt
    header = jwt.get_unverified_header(token)
    keys = request_json(endpoint('jwks_uri'))['keys']
    matches = [k for k in keys if k.get('kid') == header['kid'] and k['kty'] == 'RSA'
               and k.get('use', 'sig') == 'sig' and k.get('alg', 'RS256') == 'RS256']
    if not header['kid'] or len(matches) != 1:
        raise ValueError('Invalid signing key')
    claims = jwt.decode(token, jwt.PyJWK.from_dict(matches[0]).key, algorithms=['RS256'],
                        audience=client, issuer=ISSUER, options={'require': ['exp', 'iat', 'sub', 'nonce']})
    if not claims['sub'] or claims.get('azp', client) != client or not secrets.compare_digest(claims['nonce'], nonce):
        raise ValueError('Invalid identity')
    return claims


def credentials(data, previous=None):
    scope = data.get('scope', previous['scope'] if previous else '')
    if SCOPE not in scope.split():
        raise PlanError('declined', 403)
    access = data['access_token']
    refresh_token = data.get('refresh_token') or (previous and previous['refresh'])
    if not all(isinstance(s, str) and s.strip() for s in (access, refresh_token)):
        raise ValueError('Invalid grant')
    return dict(access=access, refresh=refresh_token, scope=scope, expires=time.time() + int(data['expires_in']))


def exchange(attempt):
    issued, code = attempt.result
    data = request_json(TOKEN_URL, form=dict(grant_type='authorization_code', client_id=issued,
                        code=code, code_verifier=attempt.verifier, redirect_uri=attempt.redirect, resource=RESOURCE))
    claims = verify_identity(data['id_token'], issued, attempt.nonce)
    if attempt.previous and claims['sub'] != attempt.previous['sub']:
        raise ValueError('Unexpected account')
    return dict(client=issued, sub=claims['sub'], account=claims.get('email') or 'ChatGPT',
                id_token=data['id_token'], **credentials(data))


def refresh(record):
    data = request_json(TOKEN_URL, form=dict(grant_type='refresh_token', client_id=record['client'],
                        refresh_token=record['refresh'], resource=RESOURCE))
    return {**record, **credentials(data, record)}


def revoke(record):
    for delay in (0, .3):
        if delay:
            time.sleep(delay)
        try:
            request_json(endpoint('revocation_endpoint'), form=dict(token=record['refresh'],
                         token_type_hint='refresh_token', client_id=record['client']))
            return True
        except (PlanError, ValueError, KeyError, requests.RequestException):
            continue
    return False


class Attempt:
    """The callback only deposits a code. The initiating Ada session commits it."""
    def __init__(self, host, previous, revision, address):
        self.previous = previous
        self.revision = revision
        self.id = secrets.token_urlsafe(32)
        self.state = secrets.token_urlsafe(32)
        self.nonce = secrets.token_urlsafe(32)
        self.verifier = secrets.token_urlsafe(48)
        self.expires = time.monotonic() + 300
        self.result = None
        self.launched = False
        self.committing = False
        self.host = host
        self.redirect = 'http://' + address + '/auth/callback'

    def launch(self):
        if self.launched:
            raise ValueError('Consumed launch')
        self.launched = True
        challenge = base64.urlsafe_b64encode(hashlib.sha256(self.verifier.encode()).digest()).decode().rstrip('=')
        client = (dict(client_id=self.previous['client']) if self.previous else
                  dict(client_id='dynamic_agent_client', agent_name_hint='Ada Playground'))
        return ISSUER + '/api/accounts/authorize?' + urlencode(dict(
            **client, ext_agent_host_id=self.host, redirect_uri=self.redirect, resource=RESOURCE,
            response_type='code', scope='openid profile email offline_access resource.invoke ' + SCOPE,
            state=self.state, nonce=self.nonce, code_challenge_method='S256', code_challenge=challenge))

    def receive(self, params):
        if not self.launched or self.result is not None or time.monotonic() >= self.expires:
            raise ValueError('Invalid callback')
        if 'error' in params:
            self.result = False
            return
        expected = self.previous['client'] if self.previous else None
        issued, = params.get('client_id', [expected])
        code, = params['code']
        if (not issued or issued == 'dynamic_agent_client' or not re.fullmatch(r'[\w-]{1,256}', issued)
                or (expected and issued != expected) or not code or len(code) > 4096
                or params.get('iss', [ISSUER]) != [ISSUER]):
            raise ValueError('Unexpected registration')
        self.result = issued, code


class Loopback(ThreadingHTTPServer):
    """Reserve a free port at startup so WSL can forward it before the first sign-in."""
    def __init__(self, plan):
        super().__init__(('127.0.0.1', 0), Callback)
        self.plan = plan
        self.address = f'127.0.0.1:{self.server_port}'
        threading.Thread(target=self.serve_forever, args=(.2,), daemon=True).start()

    def service_actions(self):
        with self.plan.lock:
            for key, attempt in list(self.plan.attempts.items()):
                if attempt.expires <= time.monotonic():
                    del self.plan.attempts[key]


class Callback(BaseHTTPRequestHandler):
    timeout = 5

    def log_message(self, *_):
        pass  # The query contains credentials.

    def do_GET(self):
        try:
            path = urlsplit(self.path)
            if self.headers.get('Host') != self.server.address or path.path != '/auth/callback' or path.netloc:
                raise ValueError('Invalid callback')
            params = parse_qs(path.query, max_num_fields=16, keep_blank_values=True)
            state, = params['state']
            plan = self.server.plan
            with plan.lock:
                for attempt in plan.attempts.values():
                    if secrets.compare_digest(state, attempt.state):
                        attempt.receive(params)
                        break
                else:
                    raise ValueError('Unknown attempt')
        except (ValueError, KeyError):
            self.send_error(400)
            return
        self.send_response(200)
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Referrer-Policy', 'no-referrer')
        self.send_header('Content-Security-Policy', "default-src 'none'")
        self.send_header('Content-Type', 'text/plain; charset=utf-8')
        self.end_headers()
        self.wfile.write(b'Return to Ada Playground to finish signing in.')


class Storage:
    """A private directory per launcher state. Only the launcher writes it."""
    def __init__(self, root):
        self.path = Path(root) / 'chatgpt-plan'
        self.path.mkdir(mode=0o700, exist_ok=True)
        if self.path.is_symlink():
            raise OSError('Unsafe plan storage')
        if os.name == 'posix':
            import fcntl
            info = self.path.stat()
            if info.st_uid != os.getuid() or info.st_mode & 0o077:
                raise OSError('Private plan storage required')
            self.guard = os.open(self.path, os.O_RDONLY)
            try:
                fcntl.flock(self.guard, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                os.close(self.guard)
                raise
        if not (self.path / 'host').exists():
            self.write('host', {'id': uuid4().urn})
        self.host = self.read('host')['id']

    def close(self):
        if hasattr(self, 'guard'):
            os.close(self.guard)
            del self.guard

    def read(self, key):
        path = self.path / key
        if path.is_symlink():
            raise OSError('Unsafe credential file')
        if not path.exists():
            return {}
        if os.name == 'posix' and (path.stat().st_mode & 0o077 or path.stat().st_uid != os.getuid()):
            raise OSError('Unsafe credential permissions')
        raw = path.read_bytes()
        if os.name == 'nt':
            import win32crypt
            raw = win32crypt.CryptUnprotectData(raw, None, None, None, 0)[1]
        return json.loads(raw)

    def write(self, key, value):
        raw = json.dumps(value).encode()
        if os.name == 'nt':
            import win32crypt
            raw = win32crypt.CryptProtectData(raw, None, None, None, None, 0)
        with tempfile.NamedTemporaryFile(dir=self.path, delete=False) as file:
            try:
                file.write(raw)
                file.flush()
                os.fsync(file.fileno())
                file.close()
                os.replace(file.name, self.path / key)
            finally:
                Path(file.name).unlink(missing_ok=True)
