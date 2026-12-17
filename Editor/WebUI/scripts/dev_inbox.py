"""Local-only mailbox and shortcut for the Playground development launcher."""
import hashlib
import html
import json
import tempfile
import time
from http.server import BaseHTTPRequestHandler
from pathlib import Path
from threading import Lock

MARKER = b'<script type="module" src="/__dev/inbox.js"></script>'
CODE_LIFETIME_SECONDS = 600
INBOX_TEXT = {
    'en': (
        'Local development inbox',
        'No external email is sent. Codes expire after 10 minutes.',
        'Open Playground account',
        'Enter a test email and choose Send code in the browser you are signing in with. Then refresh this inbox.',
        'Code expired. Request a new one.',
        'No test emails yet. You can start with developer@example.test.',
    ),
    'ru': (
        'Локальная тестовая почта',
        'Письма наружу не отправляются. Коды действуют 10 минут.',
        'Открыть вход в Playground',
        'Введите тестовый адрес и нажмите «Отправить код» в том браузере, где хотите войти. Затем обновите эту страницу.',
        'Код истёк. Запросите новый.',
        'Тестовых писем пока нет. Можно начать с developer@example.test.',
    ),
}


def inject_html(data):
    if MARKER in data:
        return data
    return data.replace(b'</body>', MARKER + b'\n</body>', 1) if b'</body>' in data else data + MARKER


def script(ui):
    key = 'Open test inbox'
    catalogs = ui.parent / 'Sources/AdaEditor/Assets/Localization'
    labels = {lang: json.loads((catalogs / (lang + '.json')).read_text(encoding='utf-8'))[key] for lang in ('en', 'ru')}
    return ('const inboxLabels = ' + json.dumps(labels, ensure_ascii=False) + ';\n' +
            (ui / 'scripts/dev-inbox.js').read_text(encoding='utf-8')).encode()


def mailbox_handler(inbox, internal_secret, origin):
    inbox.mkdir(exist_ok=True)
    deliveries = Lock()

    class Mailbox(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            if self.headers.get('Authorization') != 'Bearer ' + internal_secret:
                self.send_error(401)
                return
            size = int(self.headers.get('Content-Length', '0'))
            if not 0 < size <= 4096:
                self.send_error(413)
                return
            value = json.loads(self.rfile.read(size))
            value['createdAt'] = time.time()
            filename = hashlib.sha256(value['to'].encode()).hexdigest() + '.json'
            with tempfile.TemporaryDirectory(dir=inbox) as pending:
                delivery = Path(pending) / filename
                delivery.write_text(json.dumps(value), encoding='utf-8')
                with deliveries:
                    delivery.replace(inbox / filename)
            self.send_response(204)
            self.end_headers()

        def send_inbox(self):
            preference = self.headers.get('Accept-Language', '').split(',', 1)[0].split(';', 1)[0].strip().lower()
            language = 'ru' if preference.split('-', 1)[0] == 'ru' else 'en'
            title, note, sign_in, instructions, expired, empty = INBOX_TEXT[language]
            with deliveries:
                records = [json.loads(path.read_text(encoding='utf-8')) for path in inbox.glob('*.json')]
            records.sort(key=lambda record: record['createdAt'], reverse=True)
            cutoff = time.time() - CODE_LIFETIME_SECONDS
            rows = []
            for record in records:
                description = expired
                if record['createdAt'] > cutoff:
                    description = f"<strong>{html.escape(record['code'])}</strong>"
                rows.append(f"<p>{html.escape(record['to'])}: {description}</p>")
            messages = ''.join(rows) if rows else f'<p>{empty}</p>'
            body = (f'<!doctype html><html lang="{language}"><meta charset="utf-8">'
                    f'<meta name="viewport" content="width=device-width, initial-scale=1">'
                    '<style>p { overflow-wrap: anywhere; }</style>'
                    f'<title>{title}</title><h1>{title}</h1><p>{note}</p>'
                    f'<p>{instructions} <a href="{html.escape(origin)}/account">{sign_in}</a></p>{messages}</html>').encode()
            self.send_response(200)
            self.send_header('Content-Type', 'text/html; charset=utf-8')
            self.send_header('Cache-Control', 'no-store')
            self.send_header('Content-Length', str(len(body)))
            self.end_headers()
            if self.command == 'GET':
                self.wfile.write(body)

        do_GET = do_HEAD = send_inbox

    return Mailbox
