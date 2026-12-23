"""Translate the existing browser editor protocol to OpenAI Responses."""
from contextlib import closing
import http.client
import json
import re
import select
import socket
import threading
import time
from uuid import UUID

from dev_plan_auth import PlanError, RESOURCE, parse_response, rate_reason, request_json

PROVIDER = 'local-chatgpt-plan'
NAMESPACE = 'ada'
MAX_STREAM = 16 * 1024 * 1024


def catalog(token):
    rows = request_json(RESOURCE + '/models', access=token)['models']
    models = {}
    for row in rows:
        slug = row.get('slug')
        if (row.get('visibility') != 'list' or not isinstance(slug, str) or not slug
                or len(slug) > 256 or slug in models or row.get('supports_tools') is False):
            continue
        name = row.get('display_name')
        models[slug] = dict(id=slug, title=name if isinstance(name, str) and name else slug,
                            tools=True, vision='image' in (row.get('input_modalities') or []))
    if not models:
        raise PlanError('empty')
    return dict(id=PROVIDER, title='ChatGPT', transport='chatgpt-plan', hosted=True, models=list(models.values()))


def history(messages, vision):
    items = []
    for message in messages:
        role = message['role']
        content = message.get('content') or ''
        if role == 'tool':
            items.append(dict(type='function_call_output', call_id=message['toolCallID'], output=content))
            continue
        if role not in ('user', 'assistant') or not isinstance(content, str):
            raise ValueError('Unsupported history')
        if message.get('images'):
            if not vision or role != 'user':
                raise PlanError('vision', 400)
            content = [dict(type='input_text', text=content)]
            for image in message['images']:
                if not re.fullmatch(r'data:image/(?:jpeg|png|webp);base64,[A-Za-z0-9+/]+=*', image):
                    raise ValueError('Invalid image')
                content.append(dict(type='input_image', image_url=image))
        if content:
            items.append(dict(role=role, content=content))
        for call in message.get('toolCalls') or []:
            function = call['function']
            items.append(dict(type='function_call', namespace=NAMESPACE, name=function['name'],
                              call_id=call['id'], arguments=function['arguments']))
    return items


def payload(body, vision):
    items = history(body['messages'], vision)
    functions = []
    for tool in body['tools']:
        fn = tool['function']
        if tool['type'] != 'function' or not re.fullmatch(r'editor_[a-zA-Z0-9_]{1,57}', fn['name']):
            raise ValueError('Invalid editor tool')
        functions.append(dict(type='function', name=fn['name'], description=fn['description'],
                              parameters=fn['parameters'], strict=False))
    if not items or len(functions) > 128:
        raise ValueError('Invalid conversation')
    tools = [dict(type='namespace', name=NAMESPACE, description='Ada Playground editor', tools=functions)] if functions else []
    return dict(model=body['model'], stream=True, store=False, input=items, tools=tools)


def completed(response, names):
    ids = set()
    for item in response['output']:
        if item.get('type') != 'function_call':
            continue
        name, arguments, call_id = item['name'], item['arguments'], item['call_id']
        if (name not in names or item.get('namespace', NAMESPACE) != NAMESPACE
                or not isinstance(call_id, str) or not call_id or call_id in ids or len(ids) >= 40
                or not isinstance(arguments, str) or not isinstance(json.loads(arguments), dict)):
            raise PlanError('invalid_response')
        ids.add(call_id)
        yield dict(type='tool', call=dict(type='function', id=call_id, function=dict(name=name, arguments=arguments)))
    usage = response.get('usage') or {}
    if usage:
        yield dict(type='usage', inputTokens=usage.get('input_tokens', 0), outputTokens=usage.get('output_tokens', 0))
    yield dict(type='complete')


def events(lines, names):
    size = 0
    chunks = []
    deadline = time.monotonic() + 180
    for line in lines:
        size += len(line)
        if size > MAX_STREAM or time.monotonic() > deadline:
            raise PlanError('interrupted')
        if not line.startswith(b'data:'):
            continue
        event = json.loads(line[5:])
        kind = event['type']
        if kind in ('response.output_text.delta', 'response.refusal.delta'):
            chunks.append(event['delta'])
            yield dict(type='text', text=event['delta'])
        elif kind == 'response.completed':
            snapshot = ''.join(
                part['text'] if part['type'] == 'output_text' else part['refusal']
                for item in event['response']['output'] if item.get('type') == 'message'
                for part in item.get('content', []) if part.get('type') in ('output_text', 'refusal')
            )
            streamed = ''.join(chunks)
            if snapshot and not snapshot.startswith(streamed):
                raise PlanError('invalid_response')
            if len(snapshot) > len(streamed):
                yield dict(type='text', text=snapshot[len(streamed):])
            yield from completed(event['response'], names)
            return
        elif kind in ('response.failed', 'response.incomplete', 'error'):
            error = event.get('response', {}).get('error') or event.get('error') or event
            code = error.get('code') or error.get('type')
            reason = rate_reason(code)
            raise PlanError(reason if reason == 'limited' or code == 'rate_limit_exceeded' else 'interrupted')
    raise PlanError('interrupted')


class ActiveTurn:
    """Interrupt even a silent provider when the browser stops or the owner switches."""
    def __init__(self, plan, session, connection, browser):
        self.plan = plan
        self.session = session
        self.connection = connection
        self.browser = browser
        self.done = threading.Event()
        self.upstream = None
        self.timeout = 180
        self.before_retry = None

    def __enter__(self):
        with self.plan.lock:
            self.plan.current(self.session, self.connection)
            self.plan.turns.add(self)
        threading.Thread(target=self.watch, daemon=True).start()
        return self

    def __exit__(self, *_):
        with self.plan.lock:
            self.done.set()
            self.plan.turns.discard(self)

    def watch(self):
        deadline = time.monotonic() + self.timeout
        while not self.done.wait(.1):
            try:
                readable, _, _ = select.select([self.browser], [], [], 0)
                if not readable and time.monotonic() < deadline:
                    continue
            except (OSError, ValueError):
                pass
            self.cancel()
            return

    def cancel(self):
        with self.plan.lock:
            if self.done.is_set():
                return
            self.done.set()
            if self.upstream:
                try:
                    self.upstream.shutdown(socket.SHUT_RDWR)
                except OSError:
                    pass

    def attach(self, upstream):
        with self.plan.lock:
            if self.done.is_set():
                raise PlanError('interrupted')
            self.plan.current(self.session, self.connection)
            self.upstream = upstream


def generate(plan, handler, session, body):
    connection = body['connectionID']
    UUID(body['operationID'])
    if (body['providerID'] != PROVIDER or body['billingMode'] != 'chatgpt-plan'
            or body['mode'] not in ('build', 'plan') or body.get('apiKey')):
        raise ValueError('Invalid provider')
    with plan.lock:
        plan.current(session, connection)
        models = plan.catalogs.get(session[0], {}).get('models', [])
        model = next((row for row in models if row['id'] == body['model']), None)
    if not model:
        raise PlanError('model', 400)
    data = payload(body, model['vision'])
    names = {tool['function']['name'] for tool in body['tools']}
    with ActiveTurn(plan, session, connection, handler.connection) as turn:
        return request_model(turn, data, lambda response: forward(handler, turn, response, names))


def request_model(turn, data, consume):
    plan, session, connection = turn.plan, turn.session, turn.connection
    rejected = None
    for _ in range(2):
        token = plan.token(session, connection, rejected=rejected)
        with closing(http.client.HTTPSConnection('api.openai.com', timeout=5)) as client:
            client.connect()
            client.sock.settimeout(60)
            turn.attach(client.sock)
            client.request('POST', '/v1/responses', json.dumps(data, ensure_ascii=False, separators=(',', ':')).encode(), headers={
                'Authorization': 'Bearer ' + token, 'Content-Type': 'application/json', 'Accept': 'text/event-stream'})
            with client.getresponse() as response:
                if response.status == 401 and rejected is None:
                    if turn.before_retry:
                        turn.before_retry()
                    rejected = token
                    continue
                if response.status != 200:
                    parse_response(response.status, response.read(2_097_152))
                return consume(response)


def event_sender(handler):
    handler.send_response(200)
    handler.send_header('Content-Type', 'text/event-stream')
    handler.send_header('Cache-Control', 'no-store')
    handler.send_header('Connection', 'close')
    handler.end_headers()
    handler.close_connection = True

    def send(value):
        handler.wfile.write(('data: ' + json.dumps(value) + '\n\n').encode())
        handler.wfile.flush()

    return send


def forward(handler, turn, response, names):
    send = event_sender(handler)
    try:
        lines = iter(lambda: response.readline(MAX_STREAM + 1), b'')
        for event in events(lines, names):
            if turn.done.is_set():
                raise PlanError('interrupted')
            send(event)
    except (BrokenPipeError, ConnectionResetError):
        return
    except Exception as error:
        send(dict(type='error', planError=error.reason if isinstance(error, PlanError) else 'interrupted'))
