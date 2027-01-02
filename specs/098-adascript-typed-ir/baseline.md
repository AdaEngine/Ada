# Original Gravity baseline

Captured on 2027-01-01 before changing Gravity, using the [frozen driver](../../Benchmarks/AdaScriptTypedIR/run.py) and [input](../../Benchmarks/AdaScriptTypedIR/workload.ada). Local evidence lives in `.build-tools/typed-ir098/A` and `.build-tools/typed-ir098/baseline`. The working tree includes earlier changes at HEAD `29a83cfb95660fbefee68a4143fb4b58c6dabcf3`. Use the source snapshot in the manifest to identify this compiler.

Windows x86-64, Clang 21.1.6, C11 at O2, DLL runtime, no LTO. The old build tool's archive mode hardcodes a PIC flag rejected by Windows Clang. A uses its standard C output compiled separately and archived with llvm-ar. All three builds use the release Swift world driver from `lifetime097-ABC-3`. The ordinary module contains 22,983 bytes of text. Median prepared-source to archive time over three builds was 0.818 s.

| Work per sample | Processes | Warm-up + measured per process | Median ms | Median process p95 ms | Last checksum |
| --- | ---: | ---: | ---: | ---: | ---: |
| 100,000 calls | 12 | 12 + 100 | 1.176125 | 1.32800 | 15,050,311 |
| 120 actors | 12 | 120 + 1,000 | 0.262675 | 0.46485 | 8,635,200 |
| 512 actors | 12 | 120 + 1,000 | 1.072600 | 1.70975 | 149,237,760 |

All 36 processes passed. One non-timing trace digest per case across all 12 processes. The final estimate will use paired replays of these same binaries to reduce timing drift.

| Local artifact | SHA-256 |
| --- | --- |
| `A/manifest.json` | `71884194d1927a22771a4bf6fe512c4ea13d35bf3f860fb1e88e3eab759f4d09` |
| `A/gravity.exe` | `1696d224b59b3ef95d1bb2bea52a3ca554f3d7e790c72001d8dbbfe7373bb40f` |
| `A/game.exe` | `1116e1ee52cc5282129495d32d9c059e37b857ae962865a0f3b9d92bf93293c3` |
| `A/calls.exe` | `2fd73af2abfef9d6378e333a29656edbac6afa6ccdce205eb8dc4dbded15fe04` |
| `A/run.py` | `7690dd7ba1df0801be1a16f4732ba5ef4ee5118dc29ed2029ac574f25c37a53b` |
| `baseline/blocks.json` | `bfdc80711375634613be154ed9bb998b52fb2f21a33bcb4f3bf0cc501f3d0fb3` |
