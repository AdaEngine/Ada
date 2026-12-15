"""Verify the guide inventory, public links and optionally the generated DocC archive."""

import argparse
import json
import re
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]
CATALOG = ROOT / "Sources/AdaEngine/AdaEngine.docc"
INVENTORY = ROOT / "Documentation/DocCTheme/guides.json"


def read(path):
    return path.read_text(encoding="utf-8")


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"{INVENTORY}: duplicate key {key}")
        result[key] = value
    return result


def check(archive):
    records = json.loads(read(INVENTORY), object_pairs_hook=unique)
    navigation = read(CATALOG / "AdaEngine.md")
    errors = []
    topics = {}
    offline = set()
    for folder, pattern in (("Documentation", "*.md"), ("Editor/Documentation", "*.md"),
                            ("Documentation/Examples", "**/*.md")):
        for path in (ROOT / folder).glob(pattern):
            if path.relative_to(ROOT).as_posix() not in records:
                errors.append(f"{path}: missing guide classification in {INVENTORY}")
    for source, item in records.items():
        path = ROOT / source
        if not path.is_file():
            errors.append(f"{source}: missing original path")
            continue
        if item.get("internal"):
            continue
        name = item["topic"]
        slug = name.lower()
        module = item.get("module", "AdaEngine")
        route = f"{module.lower()}/{slug}"
        if module != "AdaEngine":
            catalog = ROOT / f"Sources/{module}/{module}.docc"
            if not (catalog / f"{name}.md").is_file() or f"<doc:{name}>" not in read(catalog / f"{module}.md"):
                errors.append(f"{name}: missing article or {module} Topics entry")
            if f"https://docs.adaengine.org/{route}/" not in read(path):
                errors.append(f"{source}: missing pointer to {name}")
            if archive and not (archive / "documentation" / route / "index.html").is_file():
                errors.append(f"{source}: missing generated {route}")
            continue
        if slug in topics:
            errors.append(f"{source}: duplicate topic {name}")
        topics[slug] = name
        if path.is_relative_to(CATALOG):
            if name != path.stem:
                errors.append(f"{source}: source must match topic {name}")
        elif f"https://docs.adaengine.org/adaengine/{slug}/" not in read(path):
            errors.append(f"{source}: missing pointer to {name}")
        if "offline" in item:
            if item["offline"] in offline:
                errors.append(f"{source}: duplicate offline ID {item['offline']}")
            offline.add(item["offline"])

    sources = {p.stem: p for p in CATALOG.rglob("*.md")}
    topics["moviemakerguide"] = "MovieMakerGuide"
    guides = [p for p in sources.values() if p.parent.name in ("Studio", "Guides")]
    for path in guides:
        if path.stem.lower() not in topics and path.stem != "DocumentationVersions":
            errors.append(f"{path}: missing guide inventory entry")
        topics[path.stem.lower()] = path.stem
    for slug, name in topics.items():
        if name not in sources or f"<doc:{name}>" not in navigation:
            errors.append(f"{name}: missing article or AdaEngine Topics entry")
        if archive:
            for file in (f"documentation/adaengine/{slug}/index.html", f"data/documentation/adaengine/{slug}.json"):
                if not (archive / file).is_file():
                    errors.append(f"{name}: missing generated {file}")
                elif file.endswith(".json") and json.loads(read(archive / file)).get("kind") != "article":
                    errors.append(f"{name}: expected an article at {file}, check for a symbol collision")

    public = [ROOT / file for file in ("README.md", "Editor/README.md", "CHANGELOG.md", "Editor/CHANGELOG.md")]
    for path in [*sources.values(), *public]:
        if not path.is_file():
            continue
        text = re.sub(r"^```.*?^```", "", read(path), flags=re.MULTILINE | re.DOTALL)
        for link in re.findall(r"https://(?:github.com/AdaEngine/(?:Ada|AdaEngine)/blob/[^ )>]+\.md|docs.adaengine.org/documentation/[^ )>]*)", text, re.I):
            if "license" not in link.lower():
                errors.append(f"{path}: replace reader link {link}")
        if path not in guides and path not in public and path.name != "AdaEngine.md":
            continue
        if path in guides:
            for link in re.findall(r"\]\((?!https?://|doc:)([^)]+\.md(?:#[^)]*)?)\)", text):
                errors.append(f"{path}: use a DocC reference for {link}")
        for name, anchor in re.findall(r"(?:<|\()doc:([\w-]+)(?:#([^)>]+))?[)>]", text):
            if name not in sources:
                errors.append(f"{path}: unknown target {name}")
            elif anchor:
                headings = re.findall(r"^#{1,6} (.+)$", read(sources[name]), re.MULTILINE)
                if unquote(anchor) not in [h.replace(" ", "-").replace("`", "") for h in headings]:
                    errors.append(f"{path}: missing section {name}#{anchor}")
        if archive:
            for slug in re.findall(r"https://docs.adaengine.org/([a-z0-9/-]+)/[)#>]", text):
                if slug.startswith(("branches/", "versions/")):
                    continue
                prefix = "" if slug.startswith("tutorials/") else "documentation/"
                if not (archive / prefix / slug / "index.html").is_file():
                    errors.append(f"{path}: missing generated target {slug}")
    if errors:
        raise SystemExit("\n".join(errors))
    print(f"Verified {len(records)} guide classifications, {len(topics)} topics and {len(offline)} Studio IDs")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", nargs="?", type=Path)
    check(parser.parse_args().archive)
