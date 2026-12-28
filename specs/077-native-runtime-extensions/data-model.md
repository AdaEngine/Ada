# Data model

| Entity | Fields | Lifetime |
|---|---|---|
| Package | Schema version, ID, display name, version, ABI version, API file, Windows x64 entry DLL and private dependency list | Installed under `extensions/<id>/` |
| API | Numeric revision, exported namespace, methods, parameter names and types, result type, help | Checked by compiler and loaded alongside the exact binary inventory |
| Selection | ID, version, enabled flag and sorted relative file digests | Project-local `.ada/native-extensions.json` |
| Approval | Canonical project identity, package ID and selected inventory fingerprint | Local Studio preferences |
| Game session | Validated package snapshot, loaded entry tables, per-package context and call routes | One Windows child or exported player process |

Install creates a valid disabled selection. Enabling records local approval if needed. A valid active replacement needs approval of the replacement before the old package is swapped. Disable clears activation. Removal deletes only inventoried files. Export copies the enabled validated inventory and omits machine preferences. A running session never changes its loaded selection.
