# Feature Specification — Ada3D local image-to-3D baseline

**Work item** `047-ada3d` · **Draft for approval** · 2026-12-19

An AdaEngine creator should be able to turn one isolated reference image into a static game prop and find out whether it actually works in a scene. The first release is a separate local research tool. It establishes a baseline for our own 3D model and a handoff to Ada Studio.

## User Scenarios & Testing

### User story 1 — Try one object (P1)

Given a licensed, square, precomposed image of a closed chest, the creator chooses a local model and an empty output location. On success they receive one self-contained GLB and a report identifying the input, configuration, model, time, size and triangle count. They can inspect the chest from the back in Studio. They can repeat the run without losing the previous result.

**Independent test.** Run the documented example with a locally installed checkpoint. Import the file into a disposable project, place it on a floor and capture a completed Play frame. Confirm orientation, scale, silhouette and appearance. A missing checkpoint produces an actionable local error with no upload.

### User story 2 — Compare quality (P2)

Given a fixed set of 100 briefs, the researcher pairs each with a single frozen reference image. They compare providers on identical image bytes and can identify slow, broken or visually unusable results. A brief alone is insufficient to run an image model.

**Independent test.** Compare two reports with one missing input, one failed export and one mismatched reference. Preserve all case IDs, exclude mismatched pairs from quality comparisons, and show each reason. Report a missing provider as unavailable.

### User story 3 — Prepare a training collection (P3)

Given a catalog of source models, the curator can distinguish eligible training objects from duplicates, evaluation objects and items with missing rights. The proposed pilot has 500 unique training objects, separate from evaluation. Extra views never count as additional objects.

**Independent test.** Give the curator two derivatives of one asset, an evaluation relative and one asset without rights evidence. Neither family crosses partitions and the unverified item is quarantined.

### Edge cases

Reject empty images, invalid geometry, external dependencies and over-budget output. Preserve prior files on cancellation, invalid input, GPU exhaustion and interrupted writes. Keep the failed attempt visible. Treat missing material or visual evidence as unknown.

## Requirements

### Functional requirements

- **FR-01** Keep research tools, examples and experiment materials under `Ada3D/`. Use an isolated environment. No training data, weights, credentials or user runs in version control.
- **FR-02** Support one local image-to-mesh baseline. Require an explicit input, local weights and a new run destination. Never download weights implicitly, upload data, rent compute or switch providers automatically.
- **FR-03** Retain raw output separately. Produce a portable static GLB in metres with Y up, floor contact, specified height, embedded resources and a declared appearance mode. Report actual triangles and file size against the case limits. Reject invalid output before handoff.
- **FR-04** Record provider and weight revision, input and output digests, environment, parameters, seed where supported, cold or warm status, timing, peak memory where available and independent generation, import and visual outcomes.
- **FR-05** Compare the same 100 unique cases by exact input identity. Report attempts, success counts, missing cases, median and p95 of successful runs, sample sizes and failure reasons per device and provider. Keep preparation, inference and postprocessing times separate.
- **FR-06** Record source, author, license evidence, permitted uses, family, digest, partition and disposition for each candidate. Require explicit permission for training. Keep held-out families and all benchmark references out of training. Preserve exclusions with reasons.
- **FR-07** A creator must be able to follow a documented local example through import and Play without installing ML dependencies into the engine or game.

### Key entities

A **case** defines a brief, dimensions and budget. A **reference** fixes one image for a case. An **attempt** links one reference to one provider run and its evidence. A **source family** groups originals and derivatives for rights review and partitioning.

## Success Criteria

### Measurable outcomes

- **SC-01** One real local inference produces a self-contained chest of the requested height within 2%, within the case budget, accepted by native import and visible in Play. Report the back view and any defects. A synthetic fixture alone cannot pass.
- **SC-02** The comparison accounts for all 100 briefs exactly once per provider, including unavailable cases. Only matched inputs contribute to paired quality results. No comparative claim until both have run.
- **SC-03** All negative fixtures produce the expected reason, zero overwritten results and zero network requests during offline execution.
- **SC-04** The catalog audit detects every deliberately inserted rights gap, duplicate and cross-partition family in the fixtures. Report actual eligible counts separately from the 500-object goal.
- **SC-05** A second contributor can reproduce the example from the guide and locate the resulting report, import evidence and frame.

## Assumptions

The first target is a Windows NVIDIA desktop with 12 GiB VRAM, using a local Linux environment if needed. Other platforms retain the existing asset path. The baseline may only recover shape or vertex color. It makes no promise of automatic rigging, PBR quality, text generation or a latency target. Remote execution, training runs, model distribution, editor UI, new agent tools and changes to Playground are separate decisions. The long-term goal is a fine-tuned model evaluated against the frozen baseline.

## AdaEngine Design

[ADR-0026](../../Documentation/ArchitectureDecisions/0026-scripted-asset-generation-and-autonomous-studio.md) retains procedural authoring. Ada3D owns offline experiments. The proposed [generation boundary](../../Documentation/ArchitectureDecisions/0034-ada3d-generation-boundary.md) keeps Python and CUDA out of SwiftPM and uses TripoSR as a local candidate. TRELLIS.2 is a comparison candidate on compatible hardware. An in-process model would impose runtime dependencies on every host. The [data decision](../../Documentation/ArchitectureDecisions/0035-ada3d-training-evidence.md) favors a measured baseline before fine-tuning or training from scratch.

AdaAssets owns native import, Studio owns inspection and validation, and AdaScene places the result via Model3DSource. Use existing tools in a disposable project. CPU acceptance cannot establish visual quality. No engine API, renderer, package or Studio UI changes are needed.

**User documentation.** Maintain the [research guide](../../Ada3D/README.md). With implementation, add `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioAda3D.md` beside StudioAgent3DWorkflow in `Sources/AdaEngine/AdaEngine.docc/AdaEngine.md`. Cover local setup, offline limits, the chest walkthrough, failure recovery and appearance limitations. Run the example, check the actual frame, build DocC and verify navigation and links.
