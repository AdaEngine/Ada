#!/usr/bin/env python3
"""Build the editor's offline guide snapshot from repository documentation."""
import argparse
import json
import re
from pathlib import Path

EDITOR = Path(__file__).resolve().parents[1]
ROOT = EDITOR.parent
OUTPUT = EDITOR / 'Sources/AdaEditor/Assets/Documentation/catalog.json'


def articles():
    sources = [(EDITOR / f'Documentation/{name}.md', 'Editor')
               for name in ['EditorGuide', 'StudioWeb', 'MobileAgentTools', 'AnimationAuthoring', 'CodeReferenceCounts', 'UIScenes', 'AgentInterface', 'AgentCatalog',
                            'AgentGameWorkflows', 'AgentGameUI', 'Agent3DWorkflow', 'AgentPixelArt', 'A2UI', 'AdaScriptGameplayRecipes',
                            'InspectorGroups', 'NumericFields', 'BuildExport', 'CLI', 'Terrain', 'CSG', 'StudioInteractionFlows', 'StudioTools', 'CloudAI', 'Tweaks']]
    for module, section in [('AdaEngine', 'AdaEngine'), ('AdaScripting', 'AdaScript')]:
        catalog = ROOT / f'Sources/{module}/{module}.docc'
        markdown_files = sorted(catalog.rglob('*.md'), key=lambda path: (path.as_posix().casefold(), path.as_posix()))
        sources += [(path, section) for path in markdown_files
                    if path.stem not in {'HowToBuildEngine', 'MakeTutorials'}]
    order = ['EditorGuide', 'AdaEngine', 'Building', 'AdaUIIdentity', 'VisionOSWindowed',
             'SPMDebug', 'Contributing', 'AdaScripting', 'GettingStartedWithAdaScript',
             'AdaScriptLanguage', 'AdaScriptECS', 'AdaScriptDiagnosticsAndPerformance']
    sources.sort(key=lambda entry: order.index(entry[0].stem) if entry[0].stem in order else len(order))
    editor_identifiers = {'Terrain': 'EditorTerrain', 'AnimationAuthoring': 'EditorAnimationAuthoring'}
    identifiers = {path.resolve(): (editor_identifiers.get(path.stem, path.stem) if section == 'Editor' else path.stem)
                   for path, section in sources}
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
                target = match[1]
                if target not in titles:
                    raise ValueError(f'Unresolved documentation link: {target} in {path}')
                links.append({'title': titles[target], 'destination': target})
                return titles[target]

            def web_link(match):
                links.append({'title': match[1], 'destination': match[2]})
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

            value = re.sub(r'<doc:([^>]+)>', doc_link, value)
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
    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_text(encoding='utf-8') != data:
            raise SystemExit('Offline documentation is stale. Run python3 scripts/update-offline-documentation.py')
    else:
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(data, encoding='utf-8')
    print(f'{len(json.loads(data))} offline guides verified' if args.check else f'Updated {OUTPUT}')


if __name__ == '__main__':
    main()
