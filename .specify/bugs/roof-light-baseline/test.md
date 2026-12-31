# Establish a closed room before measuring sunlight verification

- **Slug** — roof-light-baseline
- **Tested** — 2026-12-31
- **Assessment** — [Reproduction and scope](assessment.md)
- **Fix** — [Implementation](fix.md)
- **Result**: verified

## Local reproduction

The full Vulkan suite measured 0.344 closed and 0.781 open. In two of sixteen isolated processes the initial image was already too bright to triple. With light present during geometry arrival, white walls can retain light from the partly built room. Varying the immediate scheduler from one to six slots changed the closed baseline. All twelve controlled trials passed the original ratio, so that experiment alone did not reproduce the intermittent failure.

## Checks performed

Windows x86_64, Swift 6.3.1, Release build. Run from a shell configured for SAGA GPU validation.

~~~sh
ADAENGINE_SWIFT_CONFIGURATION=release bash script/validate_gpu.sh
~~~

On the normal asynchronous scheduler all sixteen independent runs passed with the new setup. The light intensity, bounce settings and 30-frame response deadline are unchanged. Only the test fixture changes.
