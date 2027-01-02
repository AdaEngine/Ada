"""Exercise the actual Gravity CLI, host archive builder and native ABI."""

import json
import platform
import runpy
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
GRAVITY = ROOT / "Sources/gravity-lang"
SRC = GRAVITY / "src"
FIXTURE = """
func damage(attack: Int, armor: Int) { return attack - armor; }
func adjusted(base: Int, multiplier: Int, shield: Int) { return (base * multiplier + 7) - (shield + base); }
func countDown(n: Int) { while (n > 0) { n = n - 1; } return n; }
func renamed(x: Int, y: Int) { return x - y; }
func repeated(x: Int) { return x + x; }
func literal(x: Int) { return 7; }
func identity(x: Int) { return x; }
func dynamic(x, y) { return x + y; }
func divide(x: Int) { return x / 2; }
func indirect(x: Int) { return renamed(x, 1); }
class Example { func method(n: Int) { return n * 2; } }
"""
SELECTED = {
    "countDown",
    "indirect",
    "damage",
    "adjusted",
    "renamed",
    "repeated",
    "literal",
    "identity",
}


@unittest.skipUnless(
    sys.platform == "win32" and platform.machine().lower() in {"amd64", "x86_64"},
    "Windows x64 experiment",
)
class TypedBuild(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(temp.cleanup)
        cls.root = Path(temp.name)
        cls.exe = cls.root / "gravity.exe"
        dirs = ["compiler", "runtime", "shared", "utils", "optionals"]
        subprocess.run(
            [
                "clang",
                "-O0",
                "-std=gnu99",
                "-D_CRT_SECURE_NO_WARNINGS",
                *(f"-I{SRC / d}" for d in dirs),
                *sorted(SRC.glob("*/*.c")),
                "-lShlwapi",
                "-o",
                cls.exe,
            ],
            cwd=cls.root,
            check=True,
        )

    def build(
        self,
        mode,
        text=FIXTURE,
        flags=(),
        success=True,
        diagnostic=None,
        module="fixture",
    ):
        folder = self.root / mode
        folder.mkdir(exist_ok=True)
        src = folder / "fixture.gravity"
        src.write_text(text, encoding="utf-8")
        args = [] if mode == "default" else ["--backend", mode]
        output = folder / ("fixture.c" if not args else "fixture.a")
        proc = subprocess.run(
            [
                sys.executable,
                GRAVITY / "tools/aot_build.py",
                src,
                "--gravity",
                self.exe,
                "--module",
                module,
                "--output",
                output,
                *args,
                *flags,
            ],
            check=False,
            capture_output=True,
            text=True,
            cwd=folder,
        )
        if diagnostic:
            self.assertIn(
                diagnostic,
                proc.stderr,
                "Typed diagnostics must preserve location and text",
            )
        if not success:
            self.assertNotEqual(proc.returncode, 0)
            self.assertTrue(proc.stderr.strip())
            return folder
        self.assertEqual(proc.returncode, 0, f"Native build must support {mode}: {proc.stderr}")
        self.assertTrue(output.is_file())
        return folder

    def execute(self, mode):
        return self.check_host(self.build(mode), mode, "boundaries.c", "10064 tuples verified")

    def check_host(self, folder, mode, harness, message):
        target = folder / ("fixture.c" if mode == "default" else "fixture.a")
        host = folder / "verify.exe"
        subprocess.run(
            [
                "clang",
                "-O2",
                "-std=c11",
                "-Wall",
                "-Wextra",
                "-Werror",
                "-I",
                folder,
                HERE / harness,
                target,
                "-o",
                host,
            ],
            check=True,
            cwd=folder,
        )
        trace = subprocess.check_output([host], text=True)
        self.assertIn(message, trace)
        return trace

    def test_scalar_values(self):
        # The benchmark passes the same rules through native source preparation.
        source = (HERE / "scalar_workload.ada").read_text().split("@frame class")[0]
        source = source.replace(" -> Int", "").replace(" -> Bool", "").replace(" -> Float", "")
        source += """
func updateValue(x: Float, y: Float) {
    var previous = x * y;
    previous = previous - 0.25;
    return -previous;
}
func wrapped(n: Int, y: Float) { return (n + 1) + y; }
func toggle(a: Bool, b: Bool) { return !a || b; }
func equal(a: Bool, b: Bool) { return a == b; }
func change(a: Int) { var x = a; x = 1.5; return x; }
func mismatch(a: Int) { var x: Float = a; return x; }
func mixed(x: Int, y: Float) { return x < y; }
func flag(a: Bool) { return a != false; }
func selfLess(a: Int) { return a < a; }
func sameFlag(a: Bool) { var alias = a; return a == alias; }
func unordered(x: Float) { var alias = x; return alias != x; }
func opposite(a: Int) { return -(+a); }
"""
        ops = dict(lt="<", le="<=", gt=">", ge=">=", eq="==", ne="!=")
        for name, op in ops.items():
            source += f"func {name}(x: Float, y: Float) {{ return x {op} y; }}\n"
        expected = {
            "damage",
            "adjusted",
            "advance",
            "canHit",
            "wrapped",
            "toggle",
            "equal",
            "updateValue",
            "flag",
            "selfLess",
            "sameFlag",
            "unordered",
            "opposite",
            "mixed",
            *ops,
        }
        for mode in ("default", "typed-c", "typed-llvm"):
            with self.subTest(mode=mode):
                folder = self.build(mode, source)
                self.check_host(folder, mode, "scalar_checks.c", "10121 scalar tuples verified")
                if mode == "default":
                    continue
                functions = json.loads((folder / "fixture.selection.json").read_bytes())["functions"]
                selected = {f["name"]: f for f in functions if f["selected"]}
                self.assertEqual(set(selected), expected, "Expected typed scalar coverage")
                advance = selected["advance"]
                self.assertEqual(advance["params"], ["Float", "Float", "Int"])
                self.assertEqual(advance["result"], "Float")
                self.assertEqual(selected["canHit"]["result"], "Bool")
                self.assertIn("sitofp", [op[0] for op in advance["ops"]])
                self.assertIn("bind", [op[0] for op in advance["ops"]])
                if mode == "typed-llvm":
                    ir = (folder / "fixture.scalar.ll").read_text()
                    for opcode in (
                        "sitofp i64",
                        "fmul double",
                        "fadd double",
                        "fcmp une",
                        "icmp sgt",
                        "zext i1",
                    ):
                        self.assertIn(opcode, ir)
                    self.assertNotRegex(ir, r"\b(fast|contract|nsw|nuw|nnan|nsz)\b")
                    self.assertNotIn("gravity_aot_", ir)

    def test_incomplete_selection_is_rejected(self):
        compiler = runpy.run_path(str(GRAVITY / "tools/aot_build.py"))
        args = SimpleNamespace(backend="typed-llvm", module="incomplete")
        for selected in (False, True):
            record = dict(index=0, selected=selected, ops=[], arity=1)
            if selected:
                record.update(
                    params=["Int"],
                    result="Int",
                    ops=[["arg", "Int", 0], ["return", "Int", 0]],
                )
            with (
                self.subTest(selected=selected),
                self.assertRaisesRegex(ValueError, "Invalid"),
            ):
                compiler["scalar_companion"](args, self.root, [record], "x86_64-pc-windows-msvc")

    def test_invalid_scalar_definitions(self):
        emit = runpy.run_path(str(GRAVITY / "tools/aot_build.py"))["scalar_body"]
        for bad in (["neg", "Float", 0], ["add", "Int", 0, 1], ["not", "Bool", 0]):
            record = dict(
                index=0,
                arity=1,
                params=["Int"],
                result=bad[1],
                ops=[["arg", "Int", 0], bad, ["return", bad[1], 1]],
            )
            for llvm in (False, True):
                with self.assertRaisesRegex(ValueError, "Invalid"):
                    emit(record, "fixture", llvm)

    def test_native_flow(self):
        rules = (HERE / "flow_workload.ada").read_text().split("@frame class")[0]
        rules = rules[rules.index("func stepValue") :].replace(" -> Int", "")
        source = (
            """
func marked(a: Int,b: Int) { return advanceTicks/*$ada:markedCall*/(a,b); }
func noFrame(a: Int) { return __adaLifetimeRuntime.__adaLifetimeList/*$ada:markedList*/(1,a); }
func chain(a: Int, b: Int) { return twice(advanceTicks(a,b)); }
func twice(x: Int) { return x+x; }
func half(a: Int, b: Int) {
    var total=0;
    for (var k in a..<b) { total=total+k; }
    return total;
}
func nested(a: Int, b: Int) {
    var t=a;
    var n=0;
    while (n<b) {
        n=n+1;
        var k=0;
        while (true) {
            k=k+1;
            if (k==2) { continue; }
            if (k>3) { break; }
            t=t+1;
        }
    }
    return t;
}
func decide(x: Float, y: Bool) {
    var result=x;
    if (!y) { var a=1; result=result*a; }
    else if (x) { var b=2.0; result=x*b; }
    if (x==0.0) { return 1.0; }
    return result;
}
func spin(x: Int, y: Int) { while (x>y) { continue; } return x; }
func recurse(a: Int) { if (a>0) { return recurse(a-1); } return 0; }
func unproved(a: Int) { if (a>0) { return 1; } return false; }
func mismatch(a: Int) { return decide(a, true); }
"""
            + rules
        )
        expected = {
            "chain",
            "twice",
            "half",
            "nested",
            "decide",
            "spin",
            "advanceTicks",
            "sumUntil",
            "stepValue",
        }
        trace = self.check_host(
            self.build("default", source),
            "default",
            "flow_checks.c",
            "10000 flow cases",
        )
        for mode in ("typed-llvm", "typed-c"):
            for inline in ("auto", "off"):
                with self.subTest(mode=mode, inline=inline):
                    folder = self.build(mode, source, () if inline == "auto" else ("--inline", inline))
                    report = json.loads((folder / "fixture.selection.json").read_bytes())
                    selected = {f["name"]: f for f in report["functions"] if f["selected"]}
                    self.assertEqual(set(selected), expected, "Expected typed control flow")
                    self.assertEqual(report["inline"], inline)
                    self.assertEqual(
                        selected["advanceTicks"]["calls"][0]["inlined"],
                        inline == "auto",
                    )
                    self.assertFalse(selected["chain"]["calls"][0]["inlined"])
                    self.assertEqual(
                        trace,
                        self.check_host(folder, mode, "flow_checks.c", "10000 flow cases"),
                    )

    def test_flow_module_namespace(self):
        rules = (HERE / "flow_workload.ada").read_text().split("@frame class")[0]
        step, loop = rules[rules.index("func stepValue") :].split("func advanceTicks")
        source = ("func advanceTicks" + loop + step).replace("stepValue", "gain").replace(" -> Int", "")
        source += "func outer(x: Int) { return big(x); }\nfunc big(x: Int) { return x" + "+1" * 20 + "; }"
        for mode in ("typed-llvm", "typed-c"):
            with self.subTest(mode=mode):
                folder = self.build(mode, source, module="gravity_aot")
                report = json.loads((folder / "gravity_aot.selection.json").read_bytes())
                functions = {f["name"]: f for f in report["functions"]}
                site = functions["advanceTicks"]["calls"][0]
                self.assertEqual((site["name"], site["inlined"]), ("gain", True))
                self.assertEqual(functions["outer"]["calls"][0]["reason"], "growth limit")

    def test_flow_records_reject_invalid_edges(self):
        path = self.root / "bad-flow.gravity"
        path.write_text(FIXTURE)
        data = subprocess.check_output([self.exe, "--emit-typed", path, "--module", "bad"])
        functions = [json.loads(row) for row in data.split(b"\0")[0].splitlines()]
        loop = next(f for f in functions if f["name"] == "countDown")
        self.assertTrue(loop["selected"], "Expected typed control flow")
        verify = runpy.run_path(str(GRAVITY / "tools/aot_flow.py"))["verify_flow"]
        verify(loop, functions)
        edits = [
            loop["ops"][:-1],
            [*loop["ops"][:-1], ["break", "Unknown", 0], loop["ops"][-1]],
            [*loop["ops"][:-1], ["read", "Int", 8000], loop["ops"][-1]],
        ]
        for ops in edits:
            with self.assertRaises(ValueError):
                verify(dict(loop, ops=ops), functions)

    def test_native_selection_and_parity(self):
        reference = self.execute("default")
        previous = None
        for mode, suffix in (("typed-c", "c"), ("typed-llvm", "ll")):
            with self.subTest(mode=mode):
                self.assertEqual(self.execute(mode), reference)
                folder = self.root / mode
                report = json.loads((folder / "fixture.selection.json").read_bytes())
                self.assertEqual(
                    (report["requested"], report["effective"], report["module"]),
                    (mode, mode, "fixture"),
                )
                functions = report["functions"]
                self.assertEqual({fn["name"] for fn in functions if fn["selected"]}, SELECTED)
                self.assertTrue(all(fn["reason"] for fn in functions))
                if previous is not None:
                    self.assertEqual(previous, functions)
                previous = functions
                body = (folder / f"fixture.scalar.{suffix}").read_text()
                self.assertNotIn("gravity_aot_", body)
                if suffix == "ll":
                    for op in ("add", "sub", "mul"):
                        self.assertIn(op + " i64", body)
                    self.assertNotRegex(body, r"\b(nsw|nuw)\b")
                else:
                    self.assertIn("uint64_t", body)

    def test_typed_stream_preserves_inputs_and_existing_output(self):
        folder = self.root / "stream"
        folder.mkdir()
        source = folder / "module.gravity"
        output = folder / "module.c"
        prior = folder / "previous.jsonl"
        for path in (
            r".\module.gravity",
            "MODULE.GRAVITY",
            r".\module.c",
            "previous.jsonl",
        ):
            with self.subTest(path=path):
                source.write_text(FIXTURE, encoding="utf-8")
                output.write_bytes(b"old C")
                prior.write_bytes(b"old IR")
                before = [f.read_bytes() for f in (source, output, prior)]
                dest = "missing/module.c" if path == prior.name else output.name
                command = [
                    self.exe,
                    "--emit-c",
                    source.name,
                    "-o",
                    dest,
                    "--typed-ir",
                    path,
                ]
                run = subprocess.run(command, cwd=folder, capture_output=True, check=False)
                self.assertEqual(
                    before,
                    [f.read_bytes() for f in (source, output, prior)],
                    "Experimental emission must preserve existing files",
                )
                self.assertNotEqual(run.returncode, 0)
        command = [self.exe, "--emit-typed", source.name, "--module", "fixture"]
        data = subprocess.check_output(command, cwd=folder)
        records, body = data.split(b"\0")
        self.assertIn(b"fixture_scalar_", body)
        self.assertIn(b"fixture_get_module", body)
        self.assertEqual(
            {f["name"] for f in map(json.loads, records.splitlines()) if f["selected"]},
            SELECTED,
        )
        run = subprocess.run([*command, "-o", source.name], cwd=folder, capture_output=True, check=False)
        self.assertNotEqual(run.returncode, 0)
        self.assertEqual(source.read_text(encoding="utf-8"), FIXTURE)

    def test_typed_diagnostics(self):
        for mode in ("typed-c", "typed-llvm"):
            with self.subTest(mode=mode, case="syntax"):
                self.build(
                    mode,
                    "func bad(x: Int) { return x + ; }",
                    success=False,
                    diagnostic="SYNTAX ERROR on 0 (1,30): Expected expression",
                )
            with self.subTest(mode=mode, case="warning"):
                folder = self.build(
                    mode,
                    "#unrecognized\nfunc rule(x: Int) { return x+1; }",
                    diagnostic="WARNING ERROR on 0 (1,1): Unknown macro token",
                )
                report = json.loads((folder / "fixture.selection.json").read_bytes())
                self.assertEqual(report["effective"], mode)
                self.assertEqual(report["functions"][0]["name"], "rule")

    def test_empty_selection_and_failed_builds(self):
        mode = "typed-llvm"
        folder = self.build(mode, "func plain(x) { return x; }")
        report = json.loads((folder / "fixture.selection.json").read_bytes())
        self.assertEqual(report["effective"], "generic")
        self.assertFalse(any(fn["selected"] for fn in report["functions"]))
        archive = folder / "fixture.a"
        old = archive.read_bytes()
        for flags in (
            ["--target", "wasm32-unknown-unknown"],
            ["--cc", "missing-compiler-for-test"],
        ):
            self.build(mode, flags=flags, success=False)
            self.assertEqual(archive.read_bytes(), old)
        self.build(mode, "func bad(x: Int) { return x + ; }", success=False)
        self.assertEqual(archive.read_bytes(), old)
