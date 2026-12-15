"""Host-only Godot canvas subset. Never feed unparsed source to the renderer."""

import json
import re
import tempfile
from pathlib import Path

TOKEN = re.compile(
    r'//[^\n]*|\s+|[A-Za-z_]\w*|\d+(?:\.\d+)?|"[^"\n]*"|&&|\|\||==|!=|<=|>=|\+\+|.',
    re.ASCII,
)
TYPES = {
    "int": "i32",
    "float": "f32",
    "bool": "bool",
    "vec2": "vec2f",
    "vec3": "vec3f",
    "vec4": "vec4f",
}
OPS = {
    "||": 1,
    "&&": 2,
    "==": 3,
    "!=": 3,
    "<": 4,
    ">": 4,
    "<=": 4,
    ">=": 4,
    "+": 5,
    "-": 5,
    "*": 6,
    "/": 6,
}
BUILTINS = {"abs", "all", "min", "max", "floor", "mix", "sin", "cos", "clamp"}


class Parser:
    camera = False

    def __init__(self, path, source):
        self.path, self.source = path, source
        self.tokens = [
            (m[0], m.start())
            for m in TOKEN.finditer(source)
            if not m[0].isspace() and not m[0].startswith("//")
        ]
        self.tokens.append(("<end>", len(source)))
        self.pos = 0
        self.uniforms, self.functions, self.globals, self.locals = [], set(), {}, {}
        self.varying = None
        self.fragment = False
        self.loops = 0
        self.time = False

    @property
    def token(self):
        return self.tokens[self.pos][0]

    def error(self, reason, pos=None):
        value, offset = self.tokens[self.pos if pos is None else pos]
        line = self.source.count("\n", 0, offset) + 1
        col = offset - self.source.rfind("\n", 0, offset)
        raise ValueError(f"{self.path}:{line}:{col}: {value}: {reason}")

    def take(self, expected=None):
        t = self.token
        if t == "<end>" or (expected and t != expected):
            self.error(f"expected {expected or 'token'}")
        self.pos += 1
        return t

    def accept(self, token):
        if self.token == token:
            self.take()
            return True
        return False

    def name(self):
        if (
            not re.fullmatch("[a-zA-Z][a-zA-Z0-9_]*", self.token)
            or self.token in TYPES
            or self.token
            in {"COLOR", "TIME", "TEXTURE", "TEXTURE_PIXEL_SIZE", "REGION_RECT", "UV"}
        ):
            self.error("expected identifier")
        if (
            self.token in self.globals
            or self.token in self.locals
            or self.token in self.functions
        ):
            self.error("duplicate declaration")
        return self.take()

    def type_name(self):
        if self.token not in TYPES:
            self.error("unsupported type or stage")
        return self.take()

    def number(self):
        sign = -1 if self.accept("-") else 1
        if not self.token[0].isdigit():
            self.error("expected numeric literal")
        number = float(self.token)
        if number > 3.4028234e38:
            self.error("number outside Float range")
        self.take()
        return sign * number

    def uniform(self):
        if (
            self.token == "sampler2D"
            and self.pos + 3 < len(self.tokens)
            and self.tokens[self.pos + 3][0] == "hint_screen_texture"
        ):
            self.error("screen reads require a camera effect target", self.pos + 3)
        kind, name = self.type_name(), self.name()
        size = int(kind[-1]) if kind.startswith("vec") else 1
        hint, bounds, labels = "", [], []
        if self.accept(":"):
            hint_pos = self.pos
            if self.accept("hint_range") and kind in ("int", "float"):
                hint = "hint_range"
                self.take("(")
                bounds.append(self.number())
                self.take(",")
                bounds.append(self.number())
                self.take(")")
                if bounds[0] > bounds[1]:
                    self.error("reversed range")
            elif self.accept("hint_enum") and kind == "int":
                hint = "hint_enum"
                self.take("(")
                while True:
                    if not self.token.startswith('"'):
                        self.error("expected enum label")
                    labels.append(self.take()[1:-1])
                    if not self.accept(","):
                        break
                self.take(")")
                bounds = [0, len(labels) - 1]
            elif self.accept("source_color") and kind == "vec4":
                hint = "source_color"
            else:
                self.error("unsupported uniform hint", hint_pos)
        self.take("=")
        if size > 1:
            self.take(kind)
            self.take("(")
            values = [self.number()]
            while self.accept(","):
                values.append(self.number())
            self.take(")")
            if len(values) == 1:
                values *= size
        elif kind == "bool":
            values = [1 if self.accept("true") else 0]
            if not values[0]:
                self.take("false")
        else:
            values = [self.number()]
        if (
            len(values) != size
            or (bounds and not bounds[0] <= values[0] <= bounds[1])
            or (
                kind == "int"
                and any(int(x) != x or abs(x) > 16777216 for x in bounds + values)
            )
        ):
            self.error("invalid uniform default")
        self.take(";")
        slot = len(self.uniforms) + 2
        if slot >= 34:
            self.error("too many uniforms")
        self.uniforms.append(
            {
                "name": name,
                "kind": kind,
                "hint": hint,
                "bounds": bounds,
                "labels": labels,
                "values": values,
            }
        )
        raw = f"canvas_data.values[{slot}]." + "xyzw"[:size]
        if kind == "int":
            raw = f"i32({raw})"
        elif kind == "bool":
            raw = f"({raw} != 0.0)"
        self.globals[name] = raw

    def swizzle(self):
        if self.accept("."):
            if not re.fullmatch("[xyzw]{1,4}|[rgba]{1,4}", self.token):
                self.error("invalid swizzle")
            return "." + self.take()
        return ""

    def sample(self, fn):
        self.take("TEXTURE")
        self.take(",")
        uv = self.expression()
        if fn == "textureLod":
            self.take(",")
            self.take("0.0")
        return f"textureSampleLevel(u_Texture, u_Sampler, {uv}, 0.0)"

    def expression(self, precedence=0):
        start = self.pos
        t = self.take()
        if t in ("!", "-"):
            left = f"({t}{self.expression(7)})"
        elif t == "(":
            left = "(" + self.expression() + ")"
            self.take(")")
        elif t[0].isdigit() or t in ("true", "false"):
            left = t
        elif self.accept("("):
            if t in ("textureLod", "texture"):
                left = self.sample(t)
            else:
                args = []
                if self.token != ")":
                    args.append(self.expression())
                    while self.accept(","):
                        args.append(self.expression())
                if t in ("greaterThanEqual", "lessThanEqual") and len(args) == 2:
                    left = (
                        "("
                        + args[0]
                        + (" >= " if t == "greaterThanEqual" else " <= ")
                        + args[1]
                        + ")"
                    )
                elif self.camera and t == "clamp" and args[1:] == ["0.0", "1.0"]:
                    # Godot broadcasts scalar bounds across a vector.
                    left = f"saturate({args[0]})"
                elif t in TYPES or t in BUILTINS or t in self.functions:
                    fn = "gd_" + t if t in self.functions else TYPES.get(t, t)
                    left = fn + "(" + ", ".join(args) + ")"
                else:
                    self.error("unsupported function", start)
            self.take(")")
        elif self.camera and t in self.arrays:
            left = self.index_array(t)
        elif self.camera and t == "FRAGCOORD" and self.fragment:
            self.take(".")
            self.take("xy")
            left = "(floor(uv * screen_size()) + vec2f(0.5))"
        elif t in self.locals or t in self.globals:
            left = self.locals.get(t, self.globals.get(t))
            self.time |= t == "TIME"
        else:
            self.error("unsupported built-in or undeclared name", self.pos - 1)
        left += self.swizzle()
        while OPS.get(self.token, 0) > precedence:
            op = self.take()
            left = f"({left} {op} {self.expression(OPS[op])})"
        return left

    def loop(self):
        start = self.pos - 1
        self.take("(")
        self.take("int")
        var = self.name()
        self.take("=")
        if not self.accept("-") or self.loops >= 2:
            self.error("for requires a bounded symmetric range", start)
        width = self.take()
        param = next((p for p in self.uniforms if p["name"] == width), None)
        if not (
            param
            and param["kind"] == "int"
            and param["bounds"]
            and 0 <= param["bounds"][0] <= param["bounds"][1] <= 8
        ):
            self.error("for needs a width bounded to 0..8", start)
        self.take(";")
        self.take(var)
        self.take("<=")
        self.take(width)
        self.locals[var] = "gd_" + var
        # A top-level disjunction would bypass the width bound in the original loop.
        condition = " && " + self.expression(OPS["||"]) if self.accept("&&") else ""
        self.take(";")
        self.take(var)
        self.take("++")
        self.take(")")
        self.loops += 1
        body = self.block()
        self.loops -= 1
        del self.locals[var]
        limit = f"clamp({self.globals[width]}, 0, 8)"
        return f"for (var gd_{var}: i32 = -{limit}; gd_{var} <= {limit}{condition}; gd_{var}++) {body}"

    def marker(self, position):
        offset = self.tokens[position][1]
        row = self.source.count("\n", 0, offset) + 1
        column = offset - self.source.rfind("\n", 0, offset)
        return f"// gd {row} {column}"

    def block(self):
        self.take("{")
        saved = self.locals.copy()
        writable = set()
        lines = ["{"]
        while not self.accept("}"):
            lines.append(self.marker(self.pos))
            if self.accept("if"):
                self.take("(")
                test = self.expression()
                self.take(")")
                lines.append(f"if ({test}) " + self.block())
                if self.accept("else"):
                    lines.append("else " + self.block())
                continue
            if self.accept("for"):
                lines.append(self.loop())
                continue
            if self.camera and self.accept("ivec2"):
                line = self.index_cell()
            elif self.token in TYPES:
                kind, name = self.type_name(), self.name()
                self.take("=")
                line = f"var gd_{name}: {TYPES[kind]} = " + self.expression()
                self.locals[name] = "gd_" + name
                self.mutable.add(name)
                writable.add(name)
            elif self.accept("return"):
                line = "return " + self.expression()
            elif self.token in ("continue", "break") and self.loops:
                line = self.take()
            elif self.token in self.mutable:
                target = self.locals[self.take()]
                sw = self.swizzle()
                self.take("=")
                value = self.expression()
                if sw == ".rgb" and target == "canvas_color":
                    line = f"{target} = vec4f({value}, {target}.a)"
                elif len(sw) <= 2:
                    line = target + sw + " = " + value
                else:
                    self.error("unsupported partial write")
            else:
                self.error("unsupported statement or immutable target")
            self.take(";")
            lines.append(line + ";")
        self.locals = saved
        self.mutable -= writable
        return "\n".join(lines + ["}"])

    def parse(self):
        self.take("shader_type")
        self.take("canvas_item")
        self.take(";")
        if self.accept("render_mode"):
            self.take("unshaded")
            self.take(";")
        code = []
        vertex = False
        while self.token != "<end>":
            self.locals, self.mutable = {}, set()
            if self.accept("uniform"):
                self.uniform()
            elif self.accept("const"):
                code.append(self.marker(self.pos - 1))
                kind, name = self.type_name(), self.name()
                if self.camera and self.accept("["):
                    code.append(self.constant_array(name, kind))
                    continue
                self.take("=")
                code.append(f"const gd_{name}: {TYPES[kind]} = {self.expression()};")
                self.globals[name] = "gd_" + name
                self.take(";")
            elif not self.camera and self.accept("varying") and not self.varying:
                self.take("vec4")
                self.varying = self.name()
                self.take(";")
            elif self.accept("void"):
                if self.varying and not vertex and self.accept("vertex"):
                    for part in ["(", ")", "{", self.varying, "=", "COLOR", ";", "}"]:
                        self.take(part)
                    vertex = True
                    continue
                if self.fragment or self.token != "fragment":
                    self.error("unsupported stage")
                self.take("fragment")
                self.take("(")
                self.take(")")
                self.fragment = True
                if self.camera:
                    code.append(self.camera_fragment())
                    continue
                self.locals = {
                    "COLOR": "canvas_color",
                    "UV": "canvas_uv",
                    "REGION_RECT": "canvas_data.values[1]",
                    "TIME": "canvas_data.values[0].x",
                    "TEXTURE_PIXEL_SIZE": "(vec2f(1.0) / vec2f(textureDimensions(u_Texture)))",
                }
                if vertex:
                    self.locals[self.varying] = "canvas_tint"
                self.mutable.add("COLOR")
                code.append(
                    "fn canvas_eval(canvas_uv: vec2f, canvas_tint: vec4f) -> vec4f {\n"
                    "if (any(canvas_data.values[1].zw <= vec2f(0.0))) { return vec4f(0.0); }\n"
                    "var canvas_color = textureSample(u_Texture, u_Sampler, canvas_uv) * canvas_tint;\n"
                    + self.block()[1:-1]
                    + "return canvas_color;\n}"
                )
            else:
                kind, name = self.type_name(), self.name()
                self.take("(")
                args = []
                while self.token != ")":
                    typ, arg = self.type_name(), self.name()
                    args.append(f"gd_{arg}: {TYPES[typ]}")
                    self.locals[arg] = "gd_" + arg
                    if not self.accept(","):
                        break
                self.take(")")
                code.append(
                    f"fn gd_{name}({', '.join(args)}) -> {TYPES[kind]} " + self.block()
                )
                self.functions.add(name)
        if not self.fragment:
            self.error("missing fragment")
        header = (
            f"struct CanvasData {{ values: array<vec4f, {2 + len(self.uniforms)}>, }}\n"
            "@group(1) @binding(24) var<uniform> canvas_data: CanvasData;\n"
        )
        source = ("" if self.camera else header) + "\n".join(code)
        if len(source.encode()) > 131072:
            self.error("generated source exceeds 128 KiB")
        return {
            "version": 1,
            "file": self.path.name,
            "source": source,
            "uniforms": self.uniforms,
            "usesTime": self.time,
        }


class CameraParser(Parser):
    """Translate the screen-reading subset into the native camera contract."""

    camera = True

    def __init__(self, path, source):
        super().__init__(path, source)
        self.screen = None
        self.arrays = {}
        self.cells = {}

    def name(self):
        if self.token in {"FRAGCOORD", "SCREEN_UV", "SCREEN_PIXEL_SIZE", self.screen}:
            self.error("reserved camera identifier")
        return super().name()

    def uniform(self):
        if self.accept("sampler2D"):
            if self.screen:
                self.error("one screen texture per camera")
            self.screen = self.name()
            for token in [
                ":",
                "hint_screen_texture",
                ",",
                "filter_nearest",
                ",",
                "repeat_disable",
                ";",
            ]:
                self.take(token)
            return
        super().uniform()
        name = self.uniforms[-1]["name"]
        if name in {
            "effect",
            "scene",
            "elapsed",
            "screen_size",
            "uv",
        } or name.startswith("gd_"):
            self.error("reserved camera parameter", self.pos - 1)
        self.globals[name] = name + "()"

    def sample(self, fn):
        if not self.screen or fn != "textureLod":
            self.error(
                "camera sampling requires textureLod with a screen texture",
                self.pos - 2,
            )
        self.take(self.screen)
        self.take(",")
        uv = self.expression()
        self.take(",")
        self.take("0.0")
        return f"scene({uv})"

    def constant_array(self, name, kind):
        if kind != "float" or not self.token.isdigit() or len(self.token) > 2:
            self.error("expected a constant float array of 1 to 64 elements")
        count = int(self.take())
        if not 1 <= count <= 64:
            self.error("constant array must have 1 to 64 elements", self.pos - 1)
        for token in ["]", "=", "float", "[", str(count), "]", "("]:
            self.take(token)
        values = [str(self.number())]
        for _ in range(1, count):
            self.take(",")
            values.append(str(self.number()))
        self.take(")")
        self.take(";")
        self.arrays[name] = count
        self.globals[name] = "gd_" + name
        return f"const gd_{name} = array<f32, {count}>({', '.join(values)});"

    def block(self):
        saved = self.cells.copy()
        result = super().block()
        self.cells = saved
        return result

    def index_cell(self):
        # Only immutable modulo-derived coordinates can prove a dynamic index.
        name = self.name()
        for token in ["=", "ivec2", "(", "mod", "("]:
            self.take(token)
        value = self.expression()
        self.take(",")
        if not re.fullmatch(r"[1-8](?:\.0)?", self.token):
            self.error("expected an integral cell width in 1 to 8")
        width = int(float(self.take()))
        self.take(")")
        self.take(")")
        self.cells[name] = width
        self.locals[name] = "gd_" + name
        base = f"gd_cellInput_{name}"
        return (
            f"let {base}: vec2f = {value};\n"
            f"let gd_{name} = clamp(vec2i({base} - floor({base} / {width}.0) * {width}.0), "
            f"vec2i(0), vec2i({width - 1}))"
        )

    def index_array(self, name):
        self.take("[")
        count = self.arrays[name]
        if self.token.isdigit() and len(self.token) <= 2 and int(self.token) < count:
            index = self.take()
        elif self.token in self.cells and self.cells[self.token] ** 2 <= count:
            cell = self.take()
            width = self.cells[cell]
            for token in [".", "y", "*", str(width), "+", cell, ".", "x"]:
                self.take(token)
            index = f"gd_{cell}.y * {width} + gd_{cell}.x"
        else:
            self.error("unproven constant array index")
        self.take("]")
        return f"gd_{name}[{index}]"

    def camera_fragment(self):
        self.locals = {
            "COLOR": "canvas_color",
            "SCREEN_UV": "uv",
            "SCREEN_PIXEL_SIZE": "(vec2f(1.0) / screen_size())",
            "TIME": "elapsed()",
        }
        self.mutable.add("COLOR")
        return (
            "fn effect(uv: vec2f) -> vec4f {\n"
            "var canvas_color = vec4f(1.0);\n"
            + self.block()[1:-1]
            + "return canvas_color;\n}"
        )


def translate_camera(path):
    return _translate(path, CameraParser)


def translate(path):
    return _translate(path, Parser)


def _translate(path, parser_type):
    if path.suffix != ".gdshader" or not path.is_file():
        raise ValueError("expected local .gdshader file")
    with path.open("rb") as stream:
        data = stream.read(65537)
    if len(data) > 65536:
        raise ValueError(f"{path}:1:1: source exceeds 64 KiB")
    parser = parser_type(path, data.decode("utf-8-sig"))
    try:
        return parser.parse()
    except RecursionError:
        parser.error("expression too deeply nested")


def native_sprite(path):
    from .camera_effect import native, parameter_getters

    document = native(path, target="sprite")
    getters = parameter_getters(document, 2)
    document["source"] += f"""
struct AdaSpriteData {{ values: array<vec4f, {2 + len(getters)}>, }}
@group(1) @binding(24) var<uniform> ada_params: AdaSpriteData;
fn elapsed() -> f32 {{ return ada_params.values[0].x; }}
fn region_rect() -> vec4f {{ return ada_params.values[1]; }}
fn texture_pixel_size() -> vec2f {{ return vec2f(1.0) / vec2f(textureDimensions(u_Texture)); }}
fn sample_sprite(uv: vec2f) -> vec4f {{
    let region = region_rect();
    let end_uv = region.xy + region.zw;
    if (any(uv < region.xy) || any(uv >= end_uv)) {{ return vec4f(0.0); }}
    let inset = texture_pixel_size() * 0.5;
    let coord = clamp(uv, region.xy + inset, end_uv - inset);
    return textureSampleLevel(u_Texture, u_Sampler, coord, 0.0);
}}
fn canvas_eval(uv: vec2f, tint: vec4f) -> vec4f {{
    if (any(region_rect().zw <= vec2f(0.0))) {{ return sample_sprite(uv); }}
    return sprite(uv, tint);
}}
""" + "\n".join(getters)
    return document


def run(ctx, args):
    wesl = args.source.suffix == ".wesl"
    document = native_sprite(args.source) if wesl else translate(args.source)
    if args.output.suffix != ".canvasmaterial":
        raise ValueError("expected .canvasmaterial output")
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
        roots = [args.source.resolve().parent] if wesl else []
        ctx.run(command + ["--canvas", request.resolve(), *roots, result.resolve()])
        result.replace(args.output)
