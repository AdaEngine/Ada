"""Session-bound local ChatGPT plan routes for the development edge."""
import hashlib
import http.client
import json
import secrets
import os
import threading
import time
from urllib.parse import parse_qs, urlsplit

from dev_codex_login import respond, verified_session
from dev_agent_loop import run_loop, tool_result
from dev_plan_auth import Attempt, Loopback, PlanError, Storage, exchange, refresh, revoke
from dev_plan_responses import catalog, generate

PLAN_PATH = '/v1/ai/chatgpt-plan'


class LocalPlan:
    def __init__(self, state):
        self.store = Storage(state)
        self.lock = threading.RLock()
        self.attempts = {}
        self.catalogs = {}
        self.renewals = {}
        self.turns = set()
        self.runtime = os.environ.get('ADA_PLAYGROUND_AGENT')
        self.operations = {}
        self.callback = Loopback(self)

    def close(self):
        self.callback.shutdown()
        self.callback.server_close()
        with self.lock:
            self.attempts.clear()
            for turn in self.turns:
                turn.cancel()
            self.store.close()

    @staticmethod
    def key(session):
        return hashlib.sha256(session[0].encode()).hexdigest()

    def status(self, session):
        with self.lock:
            record = self.store.read(self.key(session))
            info = dict(accountID=session[0], status='disconnected', registered=bool(record.get('client')))
            registrations = record.get('registrations', {})
            accounts = {}
            for item in registrations.values():
                accounts.setdefault(item['account'], []).append(item['client'])

            def label(item):
                account = item['account']
                clients = accounts.get(account, [])
                if len(clients) > 1:
                    return f"{account} ({clients.index(item['client']) + 1})"
                return account

            info['alternatives'] = [dict(id=key, account=label(item)) for key, item in registrations.items()
                                    if item['client'] != record.get('client')]
            if record.get('access'):
                info.update(status='connected', account=label(record), connectionID=record['connectionID'])
            return info

    def start(self, session, new_account, registration=None):
        with self.lock:
            self.attempts.pop(session, None)
            if len(self.attempts) >= 32:
                raise PlanError('throttled', 429)
            record = self.store.read(self.key(session))
            previous = None if new_account or not record.get('client') else {
                'client': record['client'], 'sub': record['sub']}
            if registration is not None:
                previous = record.get('registrations', {}).get(registration)
                if new_account or not previous:
                    raise ValueError('Unknown registration')
            attempt = Attempt(self.store.host, previous, record.get('connectionID'), self.callback.address)
            self.attempts[session] = attempt
            return dict(id=attempt.id, accountID=session[0])

    def find(self, session, attempt_id):
        attempt = self.attempts.get(session)
        if not attempt or attempt.id != attempt_id or time.monotonic() >= attempt.expires:
            raise ValueError('Expired or superseded attempt')
        return attempt

    def launch(self, session, attempt_id):
        with self.lock:
            return self.find(session, attempt_id).launch()

    def poll(self, session, attempt_id):
        with self.lock:
            result = self.find(session, attempt_id).result
            status = 'pending' if result is None else 'authorized' if result else 'declined'
            return dict(accountID=session[0], status=status)

    def cancel(self, session, attempt_id):
        with self.lock:
            self.find(session, attempt_id)
            del self.attempts[session]
            return dict(status='cancelled')

    def commit(self, session, attempt_id, handler=None):
        with self.lock:
            attempt = self.find(session, attempt_id)
            if not attempt.result or attempt.committing:
                raise ValueError('Not authorized')
            attempt.committing = True
        grant = exchange(attempt)
        if handler is not None and verified_session(handler)[1] != session:
            self.cancel(session, attempt_id)
            raise PlanError('session', 401)
        with self.lock:
            self.find(session, attempt_id)
            key = self.key(session)
            prior = self.store.read(key)
            if prior.get('connectionID') != attempt.revision:
                raise ValueError('Superseded connection')
            first = not prior.get('welcomed')
            registrations = prior.get('registrations', {})
            saved = next((k for k, item in registrations.items() if item['client'] == grant['client']), None)
            if saved and registrations[saved]['sub'] != grant['sub']:
                raise ValueError('Account mismatch')
            registrations[saved or secrets.token_urlsafe(18)] = {
                field: grant[field] for field in ('client', 'sub', 'account')}
            self.store.write(key, dict(**grant, registrations=registrations, connectionID=secrets.token_urlsafe(24), welcomed=True))
            self.invalidate(session)
        if prior.get('refresh') and prior['client'] != grant['client']:
            threading.Thread(target=revoke, args=(prior,), daemon=True).start()
        return dict(accountID=session[0], status='complete', firstConnection=first)

    def invalidate(self, session):
        for turn in self.turns:
            if turn.session[0] == session[0]:
                turn.cancel()
        self.catalogs.pop(session[0], None)
        for owner in list(self.attempts):
            if owner[0] == session[0]:
                del self.attempts[owner]

    def erase(self, session, record):
        self.invalidate(session)
        registration = {field: record[field] for field in ('client', 'sub', 'welcomed')}
        registration['registrations'] = record.get('registrations', {})
        self.store.write(self.key(session), dict(**registration, connectionID=secrets.token_urlsafe(24)))

    def disconnect(self, session, connection):
        with self.renewal_lock(session):
            with self.lock:
                record = self.current(session, connection)
                self.erase(session, record)
            return dict(revoked=revoke(record))

    def current(self, session, connection):
        record = self.store.read(self.key(session))
        if not record.get('access') or record['connectionID'] != connection:
            raise PlanError('reauthorize', 403)
        return record

    def renewal_lock(self, session):
        with self.lock:
            return self.renewals.setdefault(session[0], threading.Lock())

    def token(self, session, connection, rejected=None):
        with self.renewal_lock(session):
            with self.lock:
                record = self.current(session, connection)
                if record['access'] != rejected and record['expires'] > time.time() + 90:
                    return record['access']
            try:
                renewed = refresh(record)
            except PlanError as error:
                if error.reason in ('reauthorize', 'declined'):
                    with self.lock:
                        self.erase(session, self.current(session, connection))
                raise
            with self.lock:
                self.current(session, connection)
                self.store.write(self.key(session), renewed)
                return renewed['access']

    def models(self, session, connection):
        token = self.token(session, connection)
        try:
            provider = catalog(token)
        except PlanError as error:
            if error.reason != 'reauthorize':
                raise
            provider = catalog(self.token(session, connection, rejected=token))
        with self.lock:
            self.current(session, connection)
            self.catalogs[session[0]] = provider
        return dict(provider, connectionID=connection)

    def dispatch(self, handler, session, origin, path, codex):
        method = handler.command
        owner = session[0]
        if method == 'GET' and path == PLAN_PATH + '/authorize':
            launch, = parse_qs(urlsplit(handler.path).query)['launch']
            location = self.launch(session, launch)
            handler.send_response(302)
            handler.send_header('Location', location)
            handler.send_header('Cache-Control', 'no-store')
            handler.send_header('Referrer-Policy', 'no-referrer')
            handler.end_headers()
            return
        if method == 'GET' and path in ('/v1/ai/providers', '/v1/ai/studio-config'):
            return cloud_config(handler, path, self.catalogs.get(owner), codex, bool(self.runtime))
        if method == 'GET' and path == PLAN_PATH:
            return respond(handler, 200, self.status(session))
        if method in ('POST', 'DELETE'):
            length = int(handler.headers.get('Content-Length', 0))
            if not 0 < length <= 2_097_152 or handler.headers.get_content_type() != 'application/json':
                raise ValueError('Invalid request body')
            body = json.loads(handler.rfile.read(length))
            if body['accountID'] != owner:
                raise ValueError('Unexpected account')
            if method == 'DELETE' and path == PLAN_PATH:
                return respond(handler, 200, self.disconnect(session, body['connectionID']))
            if method == 'POST' and path == PLAN_PATH + '/attempts':
                attempt = self.start(session, body.get('newAccount') is True, body.get('registration'))
                link = origin + PLAN_PATH + '/authorize?launch=' + attempt['id']
                return respond(handler, 200, dict(**attempt, authorizationURL=link))
            if method == 'POST' and path == PLAN_PATH + '/models':
                return respond(handler, 200, self.models(session, body['connectionID']))
            if method == 'POST' and path in (PLAN_PATH + '/tool-result', PLAN_PATH + '/tool-check'):
                tool_result(self, session, body, check_only=path.endswith('/tool-check'))
                return respond(handler, 200, {'accepted': True})
            if method == 'POST' and path == PLAN_PATH + '/generate':
                if self.runtime:
                    return run_loop(self, handler, session, body)
                if body.get('loop'):
                    raise PlanError('runtime', 503)
                return generate(self, handler, session, body)
        if path.startswith(PLAN_PATH + '/attempts/'):
            attempt_id = path.rsplit('/', 1)[1]
            if method == 'POST':
                return respond(handler, 200, self.commit(session, attempt_id, handler))
            action = {'GET': self.poll, 'DELETE': self.cancel}[method]
            return respond(handler, 200, action(session, attempt_id))
        respond(handler, 404, {})

    def handle(self, handler, origin, codex, codex_owner):
        path = urlsplit(handler.path).path
        config = handler.command == 'GET' and path in ('/v1/ai/studio-config', '/v1/ai/providers')
        if not config and path != PLAN_PATH and not path.startswith(PLAN_PATH + '/'):
            return False
        source = handler.headers.get('Origin')
        site = handler.headers.get('Sec-Fetch-Site')
        read = handler.command == 'GET' and not source and site == 'same-origin'
        if not config and (site not in (None, 'same-origin') or (source != origin and not read)):
            respond(handler, 403, {})
            return True
        try:
            status, session = verified_session(handler)
            if not session:
                respond(handler, status, {})
            else:
                self.dispatch(handler, session, origin, path, codex if codex_owner in (None, session[0]) else None)
        except PlanError as error:
            respond(handler, error.status, {'planError': error.reason})
        except (ValueError, KeyError, TypeError):
            respond(handler, 400, {'planError': 'invalid'})
        except Exception:
            # Authorization exceptions can contain the callback, a grant or upstream headers.
            respond(handler, 503, {'planError': 'unavailable'})
        return True


def cloud_config(handler, path, plan, codex, runtime=False):
    headers = {key: handler.headers[key] for key in ('Authorization', 'Cookie') if handler.headers.get(key)}
    connection = http.client.HTTPConnection('127.0.0.1', 28090, timeout=15)
    try:
        connection.request('GET', path, headers=headers)
        response = connection.getresponse()
        value = json.loads(response.read())
        if response.status == 200:
            if path.endswith('/studio-config'):
                value.update(chatGPTPlan=True, localChatGPTPlan=True)
                if runtime:
                    value['localAgentLoop'] = True
                    value['localAgentTeam'] = True
            else:
                value = [p for p in value if p.get('transport') != 'chatgpt-plan']
                if codex:
                    value.append(codex)
                if plan:
                    value.append(plan)
        respond(handler, response.status, value)
    finally:
        connection.close()
