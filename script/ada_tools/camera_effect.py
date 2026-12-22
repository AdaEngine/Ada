"""Build a native WESL or imported screen effect with the same camera bindings."""

import json
import math
import re
import tempfile
from pathlib import Path

TYPES = {
    "float": "f32",
    "int": "i32",
    "bool": "bool",
    "vec2": "vec2f",
    "vec3": "vec3f",
    "vec4": "vec4f",
}


def scan_comments(source):
    """Mask nested WESL comments and keep only standalone line directives."""
    depth = 0
    offset = 0
    cleaned = list(source)
    directives = []
    for line, text in enumerate(source.split("\n"), 1):
        if not depth and re.match(r"\s*//\s*@param\b", text):
            directives.append((line, text))
        index = 0
        while index < len(text):
            pair = text[index : index + 2]
            if not depth and pair == "//":
                cleaned[offset + index : offset + len(text)] = " " * (len(text) - index)
                break
            if pair == "/*" or (depth and pair == "*/"):
                depth += 1 if pair == "/*" else -1
                cleaned[offset + index : offset + index + 2] = "  "
                index += 2
            else:
                if depth:
                    cleaned[offset + index] = " "
                index += 1
        offset += len(text) + 1
    return "".join(cleaned), directives


def native(path, *, target=None):
    with path.open("rb") as stream:
        data = stream.read(65537)
    if len(data) > 65536:
        raise ValueError(f"{path}:1:1: source exceeds 64 KiB")
    source = data.decode("utf-8-sig").replace("\r\n", "\n").replace("\r", "\n")
    cleaned, directives = scan_comments(source)
    restricted = re.search(
        r"@\s*(?:binding|group|vertex|fragment|compute)\b|\bvar\s*<\s*storage\b",
        cleaned,
    )
    if restricted:
        prefix = cleaned[: restricted.start()]
        line = prefix.count("\n") + 1
        column = len(prefix.rsplit("\n", 1)[-1]) + 1
        raise ValueError(
            f"{path}:{line}:{column}: resources and stages are engine-owned"
        )
    if target:
        roots = list(re.finditer(r"\bfn\s+(sprite|effect)\s*\(", cleaned))
        if len(roots) != 1 or roots[0][1] != target:
            bad = next((match for match in roots if match[1] != target), None)
            offset = bad.start() if bad else 0
            line = cleaned.count("\n", 0, offset) + 1
            column = offset - cleaned.rfind("\n", 0, offset)
            raise ValueError(f"{path}:{line}:{column}: expected only a {target} entry")
    uniforms = []
    for line, text in directives:
        match = re.fullmatch(r"\s*//\s*@param\s+([a-zA-Z_]\w*)\s+(\w+)\s+(.+)", text)
        if not match or match[2] not in TYPES:
            raise ValueError(f"{path}:{line}:1: expected // @param name type defaults")
        name, kind, defaults = match.groups()
        try:
            values = [float(x) for x in defaults.split()]
        except ValueError as exc:
            raise ValueError(
                f"{path}:{line}:1: numeric defaults required for {name}"
            ) from exc
        count = int(kind[-1]) if kind.startswith("vec") else 1
        if (
            len(uniforms) >= 32
            or any(u["name"] == name for u in uniforms)
            or len(values) != count
            or not all(math.isfinite(x) for x in values)
            or (kind == "bool" and values[0] not in (0, 1))
            or (
                kind == "int"
                and (not values[0].is_integer() or abs(values[0]) > 16_777_216)
            )
        ):
            raise ValueError(f"{path}:{line}:1: invalid parameter {name}")
        uniforms.append(
            {
                "name": name,
                "kind": kind,
                "hint": "",
                "labels": [],
                "bounds": [],
                "values": values,
            }
        )
    return {
        "version": 1,
        "file": path.name,
        "uniforms": uniforms,
        "source": source,
        "usesTime": True,
    }


def parameter_getters(document, first_slot):
    getters = []
    for index, uniform in enumerate(document["uniforms"], first_slot):
        kind = uniform["kind"]
        field = "xyzw"[: len(uniform["values"])]
        expr = f"ada_params.values[{index}].{field}"
        if kind == "bool":
            expr += " != 0.0"
        elif kind == "int":
            expr = f"i32({expr})"
        getters.append(f"fn {uniform['name']}() -> {TYPES[kind]} {{ return {expr}; }}")
    return getters


def wrap(document):
    getters = parameter_getters(document, 1)
    # Keep imports first and preserve original source line numbers.
    return (
        document["source"]
        + f"""
struct AdaCameraData {{ values: array<vec4f, {len(getters) + 1}>, }}
@group(0) @binding(0) var ada_image: texture_2d<f32>;
@group(0) @binding(1) var ada_sampler: sampler;
@group(0) @binding(2) var<uniform> ada_params: AdaCameraData;
fn screen_size() -> vec2f {{ return ada_params.values[0].xy; }}
fn pixel_size_uv() -> vec2f {{ return vec2f(1.0) / screen_size(); }}
fn elapsed() -> f32 {{ return ada_params.values[0].z; }}
fn scene(uv: vec2f) -> vec4f {{
    let sample_color = textureSampleLevel(ada_image, ada_sampler, uv, 0.0);
    if (sample_color.a == 0.0) {{ return vec4f(0.0); }}
    return vec4f(sample_color.rgb / sample_color.a, sample_color.a);
}}
"""
        + "\n".join(getters)
        + """
@fragment fn ada_camera_fragment(@location(0) uv: vec2f) -> @location(0) vec4f {
    if (screen_size().x <= 0.0) { return scene(uv); }
    let result = effect(uv);
    return vec4f(result.rgb * result.a, result.a);
}
"""
    )


def run(ctx, args):
    source = args.source
    if args.output.suffix != ".cameraeffect":
        raise ValueError("expected .cameraeffect output")
    if source.suffix == ".wesl":
        document = native(source, target="effect")
    elif source.suffix == ".gdshader":
        from .canvas import translate_camera

        document = translate_camera(source)
    else:
        raise ValueError("expected .wesl or .gdshader input")
    document["source"] = wrap(document)
    if ctx.dry:
        return
    with tempfile.TemporaryDirectory(dir=args.output.parent) as directory:
        request = Path(directory) / "request.json"
        request.write_text(json.dumps(document, allow_nan=False), encoding="utf-8")
        result = Path(directory) / "result"
        command = (
            [args.baker.resolve()]
            if args.baker
            else [ctx.swift, "run", "-j", ctx.jobs, "AdaShaderGraphBaker"]
        )
        ctx.run(
            command
            + [
                "--camera-effect",
                request.resolve(),
                source.resolve().parent,
                result.resolve(),
            ]
        )
        result.replace(args.output)
