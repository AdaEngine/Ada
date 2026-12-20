# Ada3D

Local research workspace for generating static props for AdaEngine. The [approved baseline](../specs/047-ada3d/spec.md) runs one image at a time with separately installed TripoSR weights. No checkpoint, paid service or model runtime ships here.

Start with a closed wooden chest. Use a single transparent three-quarter view as the input. Check the lid seam, latch and unseen rear in the resulting scene. A plausible front view alone is insufficient.

See [the first two measurements and a Play frame](research/A001.md). They establish an import baseline for a single prop.

The measured PyTorch version has outstanding [advisory findings](research/baseline.md). This setup is for isolated experiments with the verified weights.

## Decisions

- [0034 — Local generation and GLB handoff](../Documentation/ArchitectureDecisions/0034-ada3d-generation-boundary.md)
- [0035 — Training data and evaluation](../Documentation/ArchitectureDecisions/0035-ada3d-training-evidence.md)

## Where to start

Use [the briefs](benchmark/cases.csv) and [scoring guide](benchmark/README.md) for evaluation. Read [the catalog guide](data/README.md) before selecting any models for training. The pilot target is 500 independent training objects. The benchmark is reserved for evaluation.

Follow [environment setup](research/baseline.md) once. Run the following in PowerShell from the repository root. Choose a new output directory for each attempt.

```powershell
$r = "$PWD/.build-tools/ada3d-047"
$env:PYTHONPATH = "$r/TripoSR"
& "$r/venv/Scripts/python.exe" Ada3D/ada3d.py generate --case A001 --image Ada3D/benchmark/A001.png --weights "$r/weights" --out Ada3D/local/first/A001
python Ada3D/ada3d.py compare Ada3D/local/first Ada3D/local/second
python Ada3D/ada3d.py audit Ada3D/data/catalog.csv
python -m unittest discover -s Ada3D -p test_ada3d.py
```

Inspect `report.json`. On success, the directory also contains `raw.ply` and `model.glb`. Keep local inputs, intermediate meshes and reports under the ignored `local/` directory. Never commit private projects or model weights. A missing second run produces an unavailable comparison, with no paired claims.

The existing [AdaEngine GLB tools](../Tools/3DAssets/README.md) can validate a file today. Generating a mesh, validating its container, importing it and checking a frame are separate results.
