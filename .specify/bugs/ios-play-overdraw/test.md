# Studio Play on iPhone

- **Slug** — ios-play-overdraw
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: partial

## Known crash during AdaScript teardown

Keep this change in draft. A local macOS test with a running AdaScript
system that stores its world handle and logs from `deinit()` terminated
with `Fatal error: Missing Gravity virtual machine` at
`GravityVirtualMachine+Bridge.swift:39`. The bridge failed to find the
machine while the runtime was releasing the script. This remains open.

To reproduce, load the system, run two updates, then release the world
and module in an isolated test process.

```ada
@system(id: "probe.hold")
class Probe {
    var held;
    func update(context) { held = context.world; }
    func deinit() { System.print("Released held context"); }
}
```

## Checks performed

The device runs used Jetwake on a physical iPhone 16 Pro, a separate signed
Release host, engine input events and Metal presentation timestamps.
They cover successive candidates. The finalizer failure occurred in a
separate test after the ownership changes.

| Check | Observation |
| --- | --- |
| Fullscreen Play, seconds 5–55 | The main control averaged 35.16 FPS. The 603 × 1128 candidate initially held about 60 FPS with a native Studio window. |
| Continuous Play | The first five-minute run averaged 46.1 FPS. Once iOS reported serious thermal pressure, pacing dropped to 30 FPS. |
| Active flight | The 24-touch run averaged 59.94 displayed FPS with p99 of 16.67 ms. Pause, resume, restart and close worked. |
| Nine restarts and close | Matched builds differing only in world access invalidation retained 10 game worlds and 10 camera textures before, zero of each after. The process settled at 742.1 and 540.6 MiB respectively. |
| Host regression tests | Swift Testing reported 2,017 tests in 364 suites passed. |
| Graphics | The serialized SAGA Metal suite reported 535 tests in 94 suites passed on the preceding candidate. |

The 3D CPU benchmark for 100,000 distant GI sources exceeded its 0.50 ms
budget on both the clean main control and the candidate. Keep the
thermal and teardown findings separate from that benchmark.
