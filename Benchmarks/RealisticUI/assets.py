"""Prepare deterministic input from the pinned GPUI Realistic UI source (see README)."""

import argparse
import json
import re
import subprocess
from pathlib import Path

import resvg_py

REVISION = "e7aeb804605e8b220d0213e47617e23a5c258b3b"


class Random:
    def __init__(self, seed):
        self.value = seed

    def below(self, n):
        bits = (1 << 64) - 1
        self.value ^= (self.value << 13) & bits
        self.value ^= self.value >> 7
        self.value ^= (self.value << 17) & bits
        return self.value % n

    def pick(self, items):
        return items[self.below(len(items))]


def prepare(repo, output):
    def git(*args):
        return subprocess.check_output(["git", "-C", repo, *args], text=True).strip()

    if git("rev-parse", "HEAD") != REVISION or git(
        "status", "--porcelain", "--untracked-files=no"
    ):
        raise ValueError(f"Expected clean GPUI checkout at {REVISION}")
    source = (repo / "crates/gpui_platform/benches/realistic_ui.rs").read_text(
        encoding="utf-8"
    )

    def strings(name):
        block = source.split(f"const {name}:", 1)[1].split("];", 1)[0]
        return re.findall(r'"([^"]+)"', block)

    def pairs(name):
        values = iter(strings(name))
        return list(zip(values, values, strict=True))

    names, functions, types, words = map(
        strings, ("IDENTIFIERS", "FUNCTIONS", "TYPES", "WORDS")
    )
    colors = dict(re.findall(r"Token::(\w+) => (0x[\da-f]+)", source))

    def code(rng, indent):
        text = "    " * indent
        spans = []

        def push(value, kind="Punctuation"):
            nonlocal text
            if kind:
                spans.append([len(text), len(text) + len(value), int(colors[kind], 16)])
            text += value

        case = rng.below(10)
        if case == 0:
            push("// ", "Comment")
            push(" ".join(rng.pick(words) for _ in range(4 + rng.below(9))), "Comment")
        elif case == 1:
            push("pub", "Keyword")
            push(" ", None)
            push("fn", "Keyword")
            push(" ", None)
            push(rng.pick(functions), "Function")
            push("(&")
            push("self", "Keyword")
            push(", ")
            push(rng.pick(names), None)
            for separator in (": ", ") -> ", "<"):
                push(separator)
                push(rng.pick(types), "Type")
            push("> {")
        elif case == 2:
            push("}")
        else:
            push("let", "Keyword")
            push(" ", None)
            push(rng.pick(names), None)
            push(" = ")
            for call in range(1 + rng.below(4)):
                if call:
                    push(".")
                elif rng.below(2) == 0:
                    push("self", "Keyword")
                    push(".")
                    push(rng.pick(names), "Property")
                    push(".")
                push(rng.pick(functions), "Function")
                push("(")
                arg = rng.below(4)
                if arg == 0:
                    push(str(rng.below(4096)), "Number")
                elif arg == 1:
                    push('"editor::Cancel"', "String")
                else:
                    if arg == 2:
                        push("&")
                    push(rng.pick(names), None)
                push(")")
            push(";")
        return {"text": text, "spans": spans, "indent": indent}

    def file(seed):
        rng = Random(seed)
        indent = 0
        lines = []
        for _ in range(2000):
            line = code(rng, indent)
            lines.append(line)
            value = line["text"].strip()
            if value.endswith("{"):
                indent = min(indent + 1, 5)
            elif value == "}":
                indent = max(0, indent - 1)
            elif rng.below(8) == 0:
                indent = min(indent + 1, 5)
            elif rng.below(6) == 0:
                indent = max(0, indent - 1)
        return lines

    rng = Random(0x51ED270B)
    entries = []
    depth = 0
    for i in range(600):
        folder = i == 0 or rng.below(5) == 0
        name = f"{rng.pick(names)}_{i % 13 if folder else rng.pick(functions) + '.rs'}"
        entries.append(
            {
                "name": name,
                "depth": depth,
                "folder": folder,
                "status": rng.below(12),
                "error": rng.below(40) == 0,
            }
        )
        if folder:
            depth = min(6, depth + 1)
        elif rng.below(5) == 0:
            depth = max(0, depth - 1 - rng.below(2))

    rng = Random(0x2545F491)
    messages = []
    for i in range(24):
        user = i % 2 == 0
        paragraphs = []
        for _ in range(1 if user else 1 + rng.below(3)):
            body = [
                rng.pick(words) + ("," if rng.below(12) == 0 else "")
                for _ in range(12 + rng.below(50))
            ]
            paragraphs.append(" ".join(body) + ".")
        lines, tool = [], None
        if not user and rng.below(2) == 0:
            lines = [code(rng, j % 3) for j in range(4 + rng.below(8))]
        if not user and rng.below(2) == 0:
            tool = f"Read crates/{rng.pick(names)}/src/{rng.pick(functions)}.rs"
        messages.append(
            {"user": user, "paragraphs": paragraphs, "code": lines, "tool": tool}
        )

    output.mkdir(exist_ok=True, parents=True)
    icons = pairs("ICON_PATHS")
    for key, path in icons:
        svg = (
            f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16" width="16" height="16">'
            f'<path d="{path}" fill="none" stroke="white" stroke-width="1.5" '
            'stroke-linecap="round" stroke-linejoin="round"/></svg>'
        )
        (output / (key + ".png")).write_bytes(
            resvg_py.svg_to_bytes(svg_string=svg, width=28, height=28)
        )
    tabs = [
        [names[(j * 7 + i * 3) % len(names)] + ".rs" for j in range(7)]
        for i in range(2)
    ]
    fixture = {
        "files": [file(0x9E3779B9 + i) for i in range(2)],
        "tabs": tabs,
        "entries": entries,
        "messages": messages,
        "icons": [key for key, _ in icons],
        "words": words,
        "completions": pairs("COMPLETIONS"),
        "fonts": str((repo / "assets/fonts").resolve()),
    }
    (output / "fixture.json").write_text(json.dumps(fixture), encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("repo", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    prepare(args.repo, args.output)
