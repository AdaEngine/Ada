"""Static selection shared by the local edge and its route contract checks."""
from http.server import SimpleHTTPRequestHandler
from pathlib import Path
from urllib.parse import unquote, urlsplit

PUBLIC = ('/games', '/create', '/projects', '/account', '/publications', '/legal', '/cloud')


def redirect(path):
    clean = urlsplit(path).path
    return '/games' if clean in ('/', '/studio', '/studio/') else None


def target(path, website, ui):
    clean = urlsplit(path).path
    if clean == '/studio' or clean.startswith('/studio/'):
        root, relative = ui, unquote(clean.removeprefix('/studio/'))
    elif any(clean == prefix or clean.startswith(prefix + '/') for prefix in PUBLIC):
        return ui / 'index.html'
    else:
        root, relative = website, unquote(clean.lstrip('/'))
    result = (root / relative).resolve()
    if not result.is_relative_to(root.resolve()):
        return root / '__missing__'
    if root == website and not result.is_file() and not result.is_dir():
        return ui / 'index.html'
    return result


def accepts_gzip(header):
    wildcard = False
    for value in header.lower().split(','):
        name, *params = value.split(';')
        name = name.strip()
        if name not in ('gzip', '*'):
            continue
        enabled = True
        for param in params:
            key, _, quality = param.partition('=')
            if key.strip() == 'q':
                try:
                    enabled = 0 < float(quality) <= 1
                except ValueError:
                    enabled = False
        if name == 'gzip':
            return enabled
        wildcard = enabled
    return wildcard


class PlayerHandler(SimpleHTTPRequestHandler):
    """Serve the matching precompressed WASM with normal HTTP cache validation."""

    def send_head(self):
        self.gzip_wasm = False
        path = Path(self.translate_path(self.path))
        self.vary_encoding = path.suffix == '.wasm'
        if self.vary_encoding and accepts_gzip(self.headers.get('Accept-Encoding', '')):
            compressed = path.with_suffix('.wasm.gz')
            if compressed.is_file() and path.is_file() and compressed.stat().st_mtime_ns >= path.stat().st_mtime_ns:
                self.gzip_wasm = True
        return super().send_head()

    def translate_path(self, path):
        target = super().translate_path(path)
        return target + '.gz' if getattr(self, 'gzip_wasm', False) else target

    def guess_type(self, path):
        if self.vary_encoding:
            return 'application/wasm'
        return super().guess_type(path)

    def end_headers(self):
        if getattr(self, 'vary_encoding', False):
            self.send_header('Vary', 'Accept-Encoding')
        if getattr(self, 'gzip_wasm', False):
            self.send_header('Content-Encoding', 'gzip')
        super().end_headers()
