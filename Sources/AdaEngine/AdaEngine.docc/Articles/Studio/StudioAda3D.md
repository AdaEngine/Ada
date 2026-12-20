# Generate a static prop locally with Ada3D

Turn a single image into a GLB and inspect it in Ada Studio. This experimental command-line tool runs from an AdaEngine source checkout. The exported game only needs the asset.

## Prepare a reference

Use the supplied `Ada3D/benchmark/A001.png` chest or prepare a square PNG with the complete object visible against transparency. The image must be 64–2048 pixels wide and at most 16 MiB. A single image leaves the rear of the object uncertain.

Follow the Windows setup in `Ada3D/research/baseline.md` in your checkout. It requires Python 3.12, an NVIDIA GPU, CUDA-enabled PyTorch, TripoSR source and the pinned weights and image encoder configuration. The initial downloads require network access. The generation command uses local files. It does not rent GPU time.

## Generate a chest

Run in PowerShell from the repository root.

```powershell
$r = "$PWD/.build-tools/ada3d-047"
$env:PYTHONPATH = "$r/TripoSR"
& "$r/venv/Scripts/python.exe" Ada3D/ada3d.py generate --case A001 --image Ada3D/benchmark/A001.png --weights "$r/weights" --out Ada3D/local/first/A001
```

A001 requests 0.65 metres and a maximum of 12,000 triangles. Open the output folder and check `report.json`. A successful export writes `model.glb` and a separate source-space `raw.ply`. The report records actual dimensions, counts, timing and file identity. The GLB uses vertex colors with a nonmetallic default material. It has no rig, moving lid, texture atlas or collider.

If a checkpoint or GPU is unavailable, inspect the reported error. Complete setup or free GPU memory and retry with a new directory such as `Ada3D/local/retry/A001`. Existing run directories are protected.

## Inspect the result

1. Copy the GLB to `Downloads/Chest.glb` in a disposable 3D project. Use the import and validation steps in <doc:StudioAgent3DWorkflow> to import it into `Assets/Models`.
2. Assign the returned asset reference to a Model3DSource in the scene. Put the entity at the origin with unit scale on a floor at Y = 0.
3. Start Play and inspect a completed frame. Place a second instance beside the first and rotate it 180 degrees about Y to check the back. Look for an intact latch, an even lid seam, a plausible rear and contact with the floor.
4. Save the frames with the run report. File validation alone cannot confirm how the asset looks.

The editor does not run the generator automatically. Placement, visual review and choosing which result to ship remain explicit creator actions.
