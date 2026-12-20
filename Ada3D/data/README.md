# Curating the first 500 training objects

The [catalog](catalog.csv) starts empty. It is an import format, not a rights clearance. Make a private copy under `Ada3D/local/`. Keep the original file, license text, acquisition date and any signed authorization available to the reviewer. Never commit personal information or credentials.

| Field | Accepted meaning |
| --- | --- |
| id | Unique catalog identifier |
| family | Stable canonical identifier shared by all derivatives, meshes and views of one source. Use the case ID for a benchmark family |
| sha256 | Lowercase digest of the original asset bytes, computed before conversion |
| source, author | Source URL or internal acquisition record, and creator |
| license, evidence | Specific terms and a retrievable rights record |
| training_permission | Exactly `yes` after a human has verified the intended training use |
| split | One of `train`, `validation`, `test` or `quarantine` |

Run `python Ada3D/ada3d.py audit Ada3D/data/catalog.csv` from the repository root. Expect an empty eligible list until records exist. Audit checks declarations and cannot authenticate documents or infer near duplicates. Identify related sources before assigning splits. Preserve excluded rows. Conflicting digest metadata and mixed family splits exclude candidates. Model distribution, attribution and permission to publish examples require their own review.

## Pilot protocol

1. Collect distinct props across the ten [benchmark categories](../benchmark/cases.csv). Reserve separate development families. Exclude all benchmark sources, including the A001 chest and its derivatives. Review visually for copies across different authors.
2. Keep the original mesh immutable. Normalize a working copy to metres, repair invalid triangles and check UVs and material maps. Inspect underside and rear. Mark defective records for quarantine.
3. For each of 500 eligible training objects, render 16 consistent object-centred views. Keep camera poses, renderer revision, alpha, lighting preset and image digest. Group all 8,000 prospective images by original family.
4. For a TRELLIS.2 experiment use the [upstream data toolkit](https://github.com/microsoft/TRELLIS.2/tree/main/data_toolkit) for voxelization and shape, sparse structure and PBR latents. Keep versioned metadata with the original digest. Do not mix incompatible encoder revisions.
5. Freeze a baseline and identify a recurring error. For example, count lost handle openings on development images. Compare a geometry-only fine-tune with unchanged material processing on the same inputs and GPU. Record memory and seconds per step before estimating a budget. Keep a final unseen set for the selected checkpoint.

No training process starts from the audit. Public collections such as [Objaverse](https://objaverse.allenai.org/), [Kenney](https://kenney.nl/assets) and [Poly Haven](https://polyhaven.com/) are leads for individual review.
