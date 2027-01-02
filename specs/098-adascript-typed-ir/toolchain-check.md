# Clang toolchain check for AdaScript AOT

On 2027-01-01, Clang 21.1.6 on Windows x86-64 compiled three existing Gravity C modules two ways. The first compilation went straight to an object. The second wrote textual LLVM IR before the optimization passes and compiled that file at the same optimization level. The IR carried the target `x86_64-unknown-windows-msvc19.52.37032`.

**Finding.** For each module the two objects had identical `.text` contents and relocations. The two gameplay modules also matched the corresponding archived object code. Object containers can differ. This establishes that our toolchain accepts textual IR for the current game. It says nothing about the speed of a future direct AdaScript generator.

| Existing module | Code bytes per build | Executed checks in each build |
| --- | ---: | --- |
| Studio export `ada_game.c` | 55,169 | Three frames with `score = 10` and `bonus = 15`, total 75, ABI 4, contracts 1, zero retained bytes |
| `frame.c` | 20,503 | 120 actors, 1,120 world updates, final score 8,635,200 and change tick sum 134,520 |
| `chunks.c` | 20,503 | 512 actors, 1,120 world updates, final score 149,237,760 and change tick sum 573,952 |

The [existing world driver](../../Benchmarks/AdaScriptLifetime/ecs.swift) ran 120 warm-up and 1,000 measured updates per configuration. The [existing validator](../../Benchmarks/AdaScriptLifetime/run.py) accepted all 4,480 rows against its independent game calculation. Matching workloads agreed on every non-timing column. All four runs ended with zero live bytes, reserved bytes and roots in the region counters. These are CPU updates without rendering. The single run per configuration checks behavior only.

## Reproduction details

The inputs came from the local 097 archive `.build-tools/lifetime097-ABC-3/C/aot/` and the 097 Studio export `Lifetime-14C16B7E-2E4D-455E-860E-2041B9AE61CD`. Outputs are local under `.build-tools/typed-ir098-probe/`. The archive and the engine sources were untouched.

For the exported module use `-std=c11`. For the archived game use its existing `-std=gnu99 -D_CRT_SECURE_NO_WARNINGS -fms-runtime-lib=dll` settings and keep `-fms-runtime-lib=dll` on the IR compile. The following commands show the export case from a scratch folder containing the source and headers.

```sh
clang -std=c11 -O2 -c ada_game.c -o direct.obj
clang -std=c11 -O2 -Xclang -disable-llvm-passes -S -emit-llvm ada_game.c -o game.ll
clang -O2 -c game.ll -o through-ir.obj
llvm-objdump --section=.text -s -r direct.obj
llvm-objdump --section=.text -s -r through-ir.obj
```

Compare the dumps after excluding the object filename banner. Link each export object separately with the same `export-proof.c` driver. For the game reuse the recorded Swift link invocation and a copy of `C/link.rsp` replacing only the frame and chunks objects. Run each executable with `aot frame 120 1000 <frame.ada>` and `aot chunks 120 1000 <chunks.ada>`. Validate the output CSVs including warm-ups.

| Input | SHA-256 |
| --- | --- |
| `ada_game.c` | `0545e2cb41d855603e4dc5002385d24ef0b6be1c83bd929cc4120043d984175c` |
| `export-proof.c` | `349fbee4ebe9d7970acb2570f29863a4eb78bd241806f23fa3e40753e2783914` |
| `frame.c` | `2effd6f2ff731e0a025d9cb837c67bda12e7719148a85846eddb8b17d9201511` |
| `chunks.c` | `db6b5385baec5394b2170b11ce82d433c80990218672bd496660a6660114931c` |
