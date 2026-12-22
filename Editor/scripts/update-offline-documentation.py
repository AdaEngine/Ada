#!/usr/bin/env python3
"""Build the editor's offline guide snapshot from repository documentation."""
import argparse
import json
import re
from pathlib import Path

EDITOR = Path(__file__).resolve().parents[1]
ROOT = EDITOR.parent
OUTPUT = EDITOR / 'Sources/AdaEditor/Assets/Documentation/catalog.json'
CATALOG = ROOT / 'Sources/AdaEngine/AdaEngine.docc'
GUIDES = ROOT / 'Documentation/DocCTheme/guides.json'
RECIPES = EDITOR / 'Web/Sources/AdaEditorWeb/Resources/AdaScriptRecipes.md'


def articles():
    records = json.loads(GUIDES.read_text(encoding='utf-8')).values()
    editor_identifiers = {r['topic']: r['offline'] for r in records if 'offline' in r}
    sources = [(CATALOG / f'Articles/Studio/{name}.md', 'Editor') for name in editor_identifiers]
    online = {p.stem: p for folder in ('Studio', 'Guides') for p in (CATALOG / 'Articles' / folder).glob('*.md')}
    for module, section in [('AdaEngine', 'AdaEngine'), ('AdaScripting', 'AdaScript')]:
        catalog = ROOT / f'Sources/{module}/{module}.docc'
        markdown_files = sorted(catalog.rglob('*.md'), key=lambda path: (path.as_posix().casefold(), path.as_posix()))
        sources += [(path, section) for path in markdown_files
                    if path.stem not in {'HowToBuildEngine', 'MakeTutorials'} and path not in online.values()]
    order = ['EditorGuide', 'AdaEngine', 'Building', 'AdaUIIdentity', 'VisionOSWindowed',
             'SPMDebug', 'Contributing', 'AdaScripting', 'GettingStartedWithAdaScript',
             'AdaScriptLanguage', 'AdaScriptECS', 'AdaScriptDiagnosticsAndPerformance']
    # The guide and the MovieMaker class have distinct DocC URLs but Studio retains its original ID.
    legacy_ids = {**editor_identifiers, 'MovieMakerGuide': 'MovieMaker'}
    identifiers = {path.resolve(): legacy_ids.get(path.stem, path.stem) for path, _ in sources}
    ranks = {item: index for index, item in enumerate(order)}
    sources.sort(key=lambda entry: ranks.get(identifiers[entry[0].resolve()], len(order)))
    if len(set(identifiers.values())) != len(sources):
        raise ValueError('Offline documentation article IDs must be unique')
    titles = {identifiers[path.resolve()]: re.sub(r'`', '', path.read_text(encoding='utf-8').splitlines()[0].removeprefix('# '))
              .replace('Ada Script', 'AdaScript') for path, _ in sources}
    titles['AdaScripting'] = 'AdaScript'
    result = []
    for path, section in sources:
        text = path.read_text(encoding='utf-8')
        blocks, pending, code, language = [], [], None, ''

        def flush(pending=pending, path=path, blocks=blocks):
            if not pending:
                return
            value = '\n'.join(pending).replace('Ada Script', 'AdaScript')
            pending.clear()
            links = []

            def doc_link(match):
                topic, _, anchor = (match['topic'] or match['ref']).partition('#')
                target = legacy_ids.get(topic, topic)
                if target in titles:
                    title = match['label'] or titles[target]
                elif topic in online:
                    title = match['label'] or online[topic].read_text(encoding='utf-8').splitlines()[0].removeprefix('# ')
                    target = f'https://docs.adaengine.org/adaengine/{topic.lower()}/' + (f'#{anchor}' if anchor else '')
                else:
                    raise ValueError(f'Unresolved documentation link: {topic} in {path}')
                links.append({'title': title, 'destination': target})
                return title

            def web_link(match):
                destination = match[2]
                if destination.startswith('https://docs.adaengine.org/adascripting/'):
                    slug = destination.split('#')[0].rstrip('/').split('/')[-1]
                    destination = next((name for name in titles if name.lower() == slug), destination)
                links.append({'title': match[1], 'destination': destination})
                return match[1]

            def local_link(match):
                destination = match[2].strip().strip('<>').split('#', 1)[0]
                if not destination or re.match(r'[a-zA-Z][a-zA-Z0-9+.-]*:', destination):
                    return match[0]
                identifier = identifiers.get((path.parent / destination).resolve())
                if identifier is None:
                    return match[0]
                links.append({'title': match[1], 'destination': identifier})
                return match[1]

            value = re.sub(r'<doc:(?P<ref>[^>]+)>|\[(?P<label>[^\]]+)\]\(doc:(?P<topic>[^)]+)\)', doc_link, value)
            value = re.sub(r'\[([^\]]+)\]\((https?://[^)]+)\)', web_link, value)
            value = re.sub(r'<(https?://[^>]+)>', lambda m: web_link(['', m[1], m[1]]), value)
            value = re.sub(r'\[([^\]]+)\]\(([^)\n]+)\)', local_link, value)
            value = re.sub(r'``([^`]+)``', r'`\1`', value)
            value = re.sub(r'(?m)^- ', '• ', value)
            value = re.sub(r'(?m)^(\d+)\. ', r'\1\\. ', value)
            heading = re.match(r'^(#{1,6}) (.*)$', value)
            blocks.append({'kind': 'heading' if heading else 'text',
                           'text': heading[2] if heading else value,
                           'level': len(heading[1]) if heading else 0, 'links': links})

        # DocC metadata is presentation configuration, not article text.
        text = re.sub(r'(?m)^@Metadata \{\n.*?^\}\n', '', text, flags=re.DOTALL)
        text = re.sub(r'<!--.*?-->', '', text, flags=re.DOTALL)
        for line in text.splitlines()[1:]:
            if line.startswith('```'):
                if code is None:
                    flush()
                    code, language = [], line[3:].strip()
                else:
                    blocks.append({'kind': 'code', 'text': '\n'.join(code), 'language': language, 'links': []})
                    code = None
            elif code is not None:
                code.append(line)
            elif not line.strip():
                flush()
            elif line.startswith('#'):
                flush()
                pending.append(line)
                flush()
            else:
                pending.append(line)
        if code is not None:
            raise ValueError(f'Unclosed code fence: {path}')
        flush()
        identifier = identifiers[path.resolve()]
        result.append({'id': identifier, 'title': titles[identifier], 'section': section,
                       'source': path.relative_to(ROOT).as_posix(), 'blocks': blocks})
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Fail when bundled guides need regeneration')
    args = parser.parse_args()
    data = json.dumps(articles(), ensure_ascii=False, indent=2) + '\n'
    recipes = CATALOG / 'Articles/Studio/StudioAdaScriptGameplayRecipes.md'
    for path, text in [(OUTPUT, data), (RECIPES, recipes.read_text(encoding='utf-8'))]:
        if args.check:
            if not path.exists() or path.read_text(encoding='utf-8') != text:
                raise SystemExit(f'{path.name} is stale. Run python3 Editor/scripts/update-offline-documentation.py')
        else:
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8')
    print(f'{len(json.loads(data))} offline guides verified' if args.check else f'Updated {OUTPUT}')


if __name__ == '__main__':
    main()
