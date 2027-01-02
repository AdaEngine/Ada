#!/usr/bin/env python3
"""Build a Gravity AOT library using the host compiler and target SDK."""

import argparse
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path


SCALARS = ("Int", "Float", "Bool")
NUMERIC = ("Int", "Float")
MATH = {"add": "+", "sub": "-", "mul": "*"}
COMPARE = {"lt": "<", "le": "<=", "gt": ">", "ge": ">=", "eq": "==", "ne": "!="}
LOGICAL = {"and": "&", "or": "|"}


def verify_scalar(function):
    """Validate definition order and types before formatting either language."""
    params = function.get("params")
    ops = function.get("ops")
    if (
        type(function.get("index")) is not int
        or function["index"] < 0
        or type(function.get("arity")) is not int
        or not isinstance(params, list)
        or not params
        or len(params) != function["arity"]
        or any(t not in SCALARS for t in params)
        or not isinstance(ops, list)
        or len(ops) <= len(params)
    ):
        raise ValueError("Invalid scalar signature. Rebuild the Gravity compiler.")
    types = []
    locals_by_slot = {}
    for i, record in enumerate(ops):
        error = ValueError(f"Invalid scalar instruction {i} in function {function['index']}")
        if not isinstance(record, list) or len(record) not in (3, 4):
            raise error
        op, kind, *args = record
        if not isinstance(op, str) or kind not in SCALARS or any(type(a) is not int or a < 0 for a in args):
            raise error
        a = args[0]
        if i < len(params):
            valid = record == ["arg", params[i], i]
        elif i == len(ops) - 1:
            valid = op == "return" and len(args) == 1 and a < i and types[a] == kind == function.get("result")
        elif op == "const":
            valid = len(args) == 1 and a < (2 if kind == "Bool" else 1 << 64)
            if kind == "Float" and (a >> 52) & 0x7FF == 0x7FF:
                valid = False
        elif a >= i:
            raise error
        elif op == "bind" and len(args) == 2:
            slot = args[1]
            valid = slot > len(params) and types[a] == kind == locals_by_slot.setdefault(slot, kind)
        elif len(args) == 1:
            valid = (
                (op == "sitofp" and types[a] == "Int" and kind == "Float")
                or (op == "not" and types[a] == kind == "Bool")
                or (op == "neg" and types[a] == kind and kind in NUMERIC)
            )
        else:
            b = args[1]
            if b >= i or types[a] != types[b]:
                raise error
            operand = types[a]
            valid = (
                (op in MATH and operand == kind and kind in NUMERIC)
                or (op in COMPARE and kind == "Bool" and (operand in NUMERIC or op in ("eq", "ne")))
                or (op in LOGICAL and operand == kind == "Bool")
            )
        if not valid:
            raise error
        types.append(kind)


def llvm_expression(op, operand, args):
    a = args[0]
    floating = operand == "Float"
    ty = {"Int": "i64", "Float": "double", "Bool": "i1"}[operand]
    if op == "sitofp":
        return f"sitofp i64 {a} to double"
    if op == "not":
        return f"xor i1 {a}, true"
    if op == "neg":
        return f"fneg double {a}" if floating else f"sub i64 0, {a}"
    if op in COMPARE:
        if floating:
            op = "fcmp " + ("une" if op == "ne" else "o" + op)
        else:
            op = "icmp " + (op if op in ("eq", "ne") else "s" + op)
    elif floating:
        op = "f" + op
    return f"{op} {ty} {a}, {args[1]}"


def c_expression(op, operand, args):
    a = args[0]
    if op == "sitofp":
        return f"(double){a}"
    if op == "not":
        return f"!{a}"
    if op == "neg":
        return f"(int64_t)(UINT64_C(0) - (uint64_t){a})" if operand == "Int" else f"-({a})"
    b = args[1]
    # Aliased locals can share a C temporary. Float self-comparisons still
    # depend on whether the value is NaN.
    if op in COMPARE and operand != "Float" and a == b:
        return "1" if op in ("eq", "le", "ge") else "0"
    if op in MATH and operand == "Int":
        return f"(int64_t)((uint64_t){a} {MATH[op]} (uint64_t){b})"
    symbol = MATH.get(op) or COMPARE.get(op) or LOGICAL[op]
    return f"{a} {symbol} {b}"


def constant(kind, bits, llvm):
    if kind == "Float":
        if llvm:
            return f"0x{bits:016X}"
        return struct.unpack(">d", bits.to_bytes(8, "big"))[0].hex()
    if llvm:
        return str(bits)
    return f"((int64_t)UINT64_C({bits}))"


def scalar_body(function, module, llvm):
    """Emit the same verified definitions with a common external scalar ABI."""
    verify_scalar(function)
    name = f"{module}_scalar_{function['index']}"
    integer, floating = ("i64", "double") if llvm else ("int64_t", "double")
    prefix = "%" if llvm else ""
    params = [f"{prefix}p{i}" for i in range(function["arity"])]
    result = function["result"]
    ret = floating if result == "Float" else integer
    args = ", ".join(f"{floating if k == 'Float' else integer} {p}" for k, p in zip(function["params"], params))
    signature = f"define {ret} @{name}" if llvm else f"{ret} {name}"
    lines = [f"{signature}({args}) {{"]
    ops = function["ops"]
    values = []
    for i, (op, kind, a, *rest) in enumerate(ops):
        target = f"{prefix}t{i}"
        if op == "arg":
            target = params[a]
            if llvm and kind == "Bool":
                target = f"%t{i}"
                lines.append(f"    {target} = trunc i64 {params[a]} to i1")
            elif not llvm:
                lines.append(f"    (void){target};")
        elif op == "const":
            target = constant(kind, a, llvm)
        elif op == "bind":
            target = values[a]
        elif op == "return":
            value = values[a]
            if llvm and kind == "Bool":
                lines.append(f"    %result = zext i1 {value} to i64")
                value = "%result"
            lines.append(f"    ret {ret} {value}" if llvm else f"    return {value};")
        else:
            inputs = [values[j] for j in (a, *rest)]
            operand = ops[a][1]
            if llvm:
                lines.append(f"    {target} = {llvm_expression(op, operand, inputs)}")
            else:
                ty = floating if kind == "Float" else integer
                lines.append(f"    {ty} {target} = {c_expression(op, operand, inputs)};")
                lines.append(f"    (void){target};")
        values.append(target)
    return "\n".join([*lines, "}", ""])


def verify_selection(functions):
    """Check the wire format even for functions delegated to the generic body."""
    for index, function in enumerate(functions):
        if (
            not isinstance(function, dict)
            or type(function.get("index")) is not int
            or function.get("index") != index
            or type(function.get("arity")) is not int
            or type(function.get("line")) is not int
            or function["line"] < 0
            or not isinstance(function.get("name"), str)
            or not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", function["name"])
            or not isinstance(function.get("reason"), str)
            or not function["reason"].strip()
            or not isinstance(function.get("params"), list)
            or len(function["params"]) != function["arity"]
            or any(t not in (*SCALARS, "Unknown") for t in function["params"])
            or type(function.get("flow")) is not bool
            or type(function.get("selected")) is not bool
            or (
                not function["selected"]
                and (function["flow"] or function.get("ops") != [] or function.get("result") != "Unknown")
            )
        ):
            raise ValueError(f"Invalid scalar selection at index {index}. Rebuild the Gravity compiler.")


def scalar_companion(args, stage, functions, triple):
    llvm = args.backend == "typed-llvm"
    suffix = "ll" if llvm else "c"
    module = args.module
    verify_selection(functions)
    from aot_flow import companions

    bodies = companions(
        module,
        functions,
        args.inline,
        llvm,
        scalar_body,
        constant,
        llvm_expression if llvm else c_expression,
    )
    header = f'target triple = "{triple}"\n' if llvm else "#include <stdint.h>\n"
    scalar = stage / f"{module}.scalar.{suffix}"
    scalar.write_text("\n".join([header, *bodies]), encoding="utf-8")
    report = stage / f"{module}.selection.json"
    selection = {
        "module": module,
        "requested": args.backend,
        "inline": args.inline,
        "effective": args.backend if bodies else "generic",
        "target": triple,
        "functions": functions,
    }
    report.write_text(json.dumps(selection, indent=2) + "\n", encoding="utf-8")
    return scalar, report, bool(bodies)


def main():
    root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, nargs="+", help="Ordered sources compiled as one module")
    parser.add_argument("--module", required=True)
    parser.add_argument(
        "--output",
        required=True,
        type=Path,
        help="Output archive (.a), standalone WASM (.wasm), or generated C (.c)",
    )
    parser.add_argument("--gravity", type=Path, default=root / "gravity", help="Host Gravity compiler")
    parser.add_argument("--cc", default=os.environ.get("CC", "clang"))
    parser.add_argument(
        "--ar",
        default=os.environ.get("AR", "llvm-ar" if shutil.which("llvm-ar") else "ar"),
    )
    parser.add_argument("--target", help="Clang target triple")
    parser.add_argument(
        "--backend",
        choices=("typed-c", "typed-llvm"),
        help="Experimental Windows x64 scalar archive generator",
    )
    parser.add_argument("--sysroot", type=Path, help="Target SDK/sysroot")
    parser.add_argument(
        "--cflag",
        action="append",
        default=[],
        help="Additional compiler flag; use --cflag=-flag",
    )
    parser.add_argument("--inline", choices=("auto", "off"), help="Typed helper inlining policy")
    args = parser.parse_args()
    if args.inline and not args.backend:
        parser.error("--inline requires a typed backend")
    args.inline = args.inline or "auto"
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", args.module):
        parser.error("module must be an ASCII identifier starting with a letter")
    runtime_headers = (
        "gravity_aot_runtime",
        "gravity_aot_objects",
        "gravity_aot_tasks",
        "gravity_lifetime",
        "gravity_aot_lifetime",
    )
    if args.module.lower() in runtime_headers:
        parser.error("module name conflicts with the standalone runtime header")
    sources = [path.resolve(strict=True) for path in args.source]
    output = args.output.resolve()
    if output in sources or output.suffix not in [".a", ".wasm", ".c"]:
        parser.error("output must be .a, .wasm or .c and different from the sources")
    if output.suffix == ".c" and output.name != f"{args.module}.c":
        parser.error("C output name must match the module name")
    target = args.target or ("wasm32-unknown-unknown" if output.suffix == ".wasm" else None)
    target_flags = ["--target=" + target] if target else []
    if args.backend:
        if output.suffix != ".a" or sys.platform != "win32" or args.sysroot:
            parser.error("Experimental backends require a Windows x64 host archive (.a) and host SDK")
        triple = subprocess.check_output(
            [args.cc, *target_flags, *args.cflag, "-print-effective-triple"], text=True
        ).strip()
        if not re.fullmatch(r"x86_64-(?:pc|unknown)-windows-msvc[0-9.]*", triple):
            parser.error(f"Experimental backends require Windows x64 MSVC, got {triple}")
    output.parent.mkdir(parents=True, exist_ok=True)
    # No published artifacts change until all compiler/linker steps succeed.
    with tempfile.TemporaryDirectory(prefix=".gravity-aot-", dir=output.parent) as staging:
        stage = Path(staging)
        c_file = stage / f"{args.module}.c"
        header = stage / f"{args.module}.h"
        obj = stage / f"{args.module}.o"
        archive = stage / output.name
        headers = [stage / f"{name}.h" for name in runtime_headers]
        for path in headers:
            shutil.copyfile(root / "src/shared" / path.name, path)
        source = sources[0]
        source_map = []
        if len(sources) > 1:
            source = stage / "module.ada"
            combined = ""
            for path in sources:
                content = path.read_text(encoding="utf-8") + "\n"
                source_map.append(
                    {
                        "path": str(path),
                        "firstLine": combined.count("\n") + 1,
                        "lineCount": content.count("\n"),
                    }
                )
                combined += content
            source.write_text(combined, encoding="utf-8")
        else:
            source_map = [
                {
                    "path": str(source),
                    "firstLine": 1,
                    "lineCount": source.read_text(encoding="utf-8").count("\n") + 1,
                }
            ]
        manifest = stage / f"{args.module}.sources.json"
        manifest.write_text(json.dumps(source_map, indent=2) + "\n", encoding="utf-8")
        compiler = str(args.gravity.resolve())
        inputs = [str(source), "--module", args.module]
        if args.backend:
            data = subprocess.check_output([compiler, "--emit-typed", *inputs])
            records, separator, body = data.partition(b"\0")
            if not separator or not body or b"\0" in body:
                raise ValueError("Invalid typed module stream. Rebuild the Gravity compiler.")
            functions = [json.loads(line) for line in records.splitlines()]
            c_file.write_bytes(body.replace(b"\r\n", b"\n"))
        else:
            subprocess.run([compiler, "--emit-c", *inputs, "-o", str(c_file)], check=True)
        pic = [] if args.backend else ["-fPIC"]
        compile_args = [
            args.cc,
            "-std=c11",
            "-O2",
            *pic,
            "-Wall",
            "-Wextra",
            "-Werror",
            "-I",
            str(stage),
        ]
        generated = []
        compile_args += target_flags
        if args.sysroot:
            compile_args += ["--sysroot=" + str(args.sysroot.resolve(strict=True))]
        if output.suffix == ".wasm":
            allowed = stage / "math-imports.txt"
            allowed.write_text("remainder\n")
            subprocess.run(
                compile_args
                + args.cflag
                + [
                    "-nostdlib",
                    "-fno-builtin",
                    str(c_file),
                    "-Wl,--no-entry",
                    f"-Wl,--export={args.module}_get_module",
                    "-Wl,--export-memory",
                    "-Wl,--export-table",
                    "-Wl,--allow-undefined-file=" + str(allowed),
                    "-o",
                    str(archive),
                ],
                check=True,
            )
        elif output.suffix == ".a":
            subprocess.run(
                compile_args + args.cflag + ["-c", str(c_file), "-o", str(obj)],
                check=True,
            )
            objects = [str(obj)]
            if args.backend:
                scalar, report, selected = scalar_companion(args, stage, functions, triple)
                generated.extend([scalar, report])
                if selected:
                    flags = compile_args if scalar.suffix == ".c" else [args.cc, "-O2", "-Werror", *target_flags]
                    scalar_object = stage / f"{args.module}.scalar.o"
                    subprocess.run(
                        [
                            *flags,
                            *args.cflag,
                            "-fno-fast-math",
                            "-ffp-contract=off",
                            "-c",
                            scalar,
                            "-o",
                            scalar_object,
                        ],
                        check=True,
                    )
                    objects.append(str(scalar_object))
            subprocess.run([args.ar, "rcs", str(archive), *objects], check=True)
        header.write_text(f"""/* Generated Gravity AOT module accessor. */
#ifndef GRAVITY_AOT_MODULE_{args.module.upper()}_H
#define GRAVITY_AOT_MODULE_{args.module.upper()}_H
#include "gravity_aot_runtime.h"
#ifdef __cplusplus
extern "C" {{
#endif
const gravity_aot_module *{args.module}_get_module(void);
#ifdef __cplusplus
}}
#endif
#endif
""")
        artifacts = [c_file, header, *headers, manifest, *generated]
        if output.suffix != ".c":
            artifacts.append(archive)
        if any(output.parent / artifact.name in sources for artifact in artifacts):
            parser.error("A generated artifact would overwrite a source file")
        for artifact in artifacts:
            os.replace(artifact, output.parent / artifact.name)
    print(output)


if __name__ == "__main__":
    # Studio consumes UTF-8 output through pipes, including portable project
    # paths that the Windows console's legacy code page cannot represent.
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        print(f"AOT build failed: {error}", file=sys.stderr)
        sys.exit(1)
