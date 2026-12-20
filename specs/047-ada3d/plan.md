# Implementation Plan — Ada3D

## Summary

Deliver a local command-line baseline under [Ada3D](../../Ada3D/README.md) with no Swift, packaging or editor changes. Record the approved [spec](spec.md) and evaluate with the original 100 briefs. Use the existing GLB path and an isolated Python environment.

## Technical context and structure

Python 3.12 on Windows NVIDIA, local TripoSR files and preloaded image encoder configuration. Keep heavy imports inside inference. Use a standard-library audit and comparison path and a constrained static mesh exporter. Preserve an unprocessed mesh. Store all local trials outside source control. No external API or runtime service. [Research](research.md), [records](data-model.md), [commands](contracts/cli.md) and [example](quickstart.md) define the boundaries.

## Constitution check

The reviewed design is recorded. Keep the 046 work item separate. Use actual disk and importer paths, fail closed for absent rights or models, and isolate the research dependencies. No changes to accepted engine behavior or Studio styling. The design still meets these constraints after planning.

## AdaEngine validation

Exact owned paths are enumerated in [tasks](tasks.md) and the runner scope. Use the repository common, documentation and Python checks as selected by the runner. Record Red, Green and Refactor using `python -m unittest discover -s Ada3D -p test_ada3d.py`. Check malformed inputs, cancellation, budget and pairing failures, rights and family overlap. Measure GPU inference separately. Run Khronos validation, native Studio inspection, Play, and the guide example on the host where available. Build DocC, verify source navigation, then converge, run the review profile, hand off to independent review and record blocked evidence.
