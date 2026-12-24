#!/usr/bin/env python3
"""Export the canonical Ada AI catalog as a Swift source pin for Ada Cloud."""

import argparse
import json
from pathlib import Path

CATALOG = Path(__file__).resolve().parents[1] / "Sources/AdaEditor/Assets/AdaAIToolContract.json"
EXTERNAL_CATALOG = CATALOG.with_name("AdaAIExternalToolContract.json")
PLUGIN_CATALOG = CATALOG.with_name("AdaAIStudioPluginContract.json")
STORE_CATALOG = CATALOG.with_name("AdaAIAssetStoreContract.json")
RANKED_STORE_CATALOG = CATALOG.with_name("AdaAIAssetStoreSearchContract.json")
PLAYGROUND_TEST_CATALOG = CATALOG.with_name("AdaAIPlaygroundTestContract.json")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--version", type=int, choices=(2, 3, 4, 5, 6, 7, 8), default=2)
    args = parser.parse_args()
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    if args.version in (7, 8):
        drafts = json.loads(CATALOG.with_name("AdaAIDraftContract.json").read_text(encoding="utf-8"))
        catalog["version"] = drafts["version"]
        for extension in drafts["families"]:
            family = next(item for item in catalog["families"] if item["name"] == extension["name"])
            family["actions"].extend(extension["actions"])
    elif args.version >= 3:
        addition = json.loads(EXTERNAL_CATALOG.read_text(encoding="utf-8"))
        catalog["version"] = addition["version"]
        catalog["families"] += addition["families"]
    if 4 <= args.version <= 6:
        addition = json.loads(PLUGIN_CATALOG.read_text(encoding="utf-8"))
        catalog["version"] = addition["version"]
        catalog["families"] += addition["families"]
    if 5 <= args.version <= 6:
        addition = json.loads((RANKED_STORE_CATALOG if args.version == 6 else STORE_CATALOG).read_text(encoding="utf-8"))
        catalog["version"] = addition["version"]
        catalog["families"] += addition["families"]
    if args.version == 8:
        testing = json.loads(PLAYGROUND_TEST_CATALOG.read_text(encoding="utf-8"))
        catalog["version"] = testing["version"]
        for extension in testing["families"]:
            family = next(item for item in catalog["families"] if item["name"] == extension["name"])
            actions = {action["name"]: action for action in extension["actions"]}
            family["actions"] = [actions.get(action["name"], action) for action in family["actions"]]
    raw = json.dumps(catalog, ensure_ascii=False, separators=(",", ":"))
    # Use an extended delimiter that cannot occur in valid JSON strings.
    swift = '// Generated from AdaEngine with Editor/scripts/export-ada-ai-tool-contract.py.\n'
    name = f"StudioToolCatalogDataV{args.version}" if args.version >= 3 else "StudioToolCatalogData"
    swift += f'enum {name} {{\n    static let json = ####"""\n'
    swift += raw + '\n"""####\n}\n'
    if args.check:
        if args.output.read_text(encoding="utf-8") != swift:
            parser.exit(1, "Ada Cloud tool catalog differs from the canonical Studio catalog\n")
    else:
        args.output.write_text(swift, encoding="utf-8")


if __name__ == "__main__":
    main()
