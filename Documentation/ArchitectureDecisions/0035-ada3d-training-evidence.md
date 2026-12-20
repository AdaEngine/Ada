# ADR-0035 — Establish a held-out baseline before training Ada3D

- Status: Proposed
- Implementation: Planned
- Date: 2026-12-19
- Scope: [Ada3D local baseline](../../specs/047-ada3d/spec.md)

## Context

A model can reproduce a training mesh from another angle and still fail on a new object. Different source images, processing budgets or excluded failures can also make two providers appear to differ in quality.

## Decision

Freeze 100 briefs and then one approved reference per brief. Record the exact bytes by digest. Evaluate the same inputs and budgets across providers, retain raw and processed results, and count missing and failed runs. Compare visual scores on matched outputs and publish coverage separately. Keep the final test set out of model selection. Use an independent development set for tuning.

Track the original source family before rendering views or applying variations. Assign a whole family to one partition. Quarantine uncertain rights, conflicting records and duplicates. Preserve provenance for each derived image and latent representation. A public download, a repository checkout or a license to use a model in a game alone provides insufficient evidence for training.

The pilot target is 500 distinct eligible training objects plus separate validation and evaluation families. Sixteen views yield 8,000 images for that training set. Start by measuring existing weights. Only propose fine-tuning if a recurring defect is demonstrable after checking export, lighting and mesh processing, with a specific metric, dataset revision and compute budget. Weight distribution requires a separate license review.

## Alternatives and consequences

Training from scratch could give more architectural control but lacks a measured cost and sufficient curated data. Random splitting by view inflates apparent generalization. Deferring training leaves the first release dependent on existing weights. In exchange, the same evidence can test whether later training improves usable assets per attempt.

Revisit if the generator changes input modality or the held-out set becomes exposed during tuning. Version the evaluation and reserve new families before drawing conclusions.
