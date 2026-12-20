# Local interface

Run `python Ada3D/ada3d.py` with `generate`, `audit` or `compare`. Use explicit file paths. Generation takes a local image, model directory, case ID and fresh output directory. Reports are JSON. A failed generation returns nonzero and never replaces an existing run. Audit and comparison report exclusions and missing cases as data. Paths are local and the tool has no download mode.
