# Data Model · Studio Project Canvas

| Entity | Durable data and owner |
|---|---|
| Canvas document | Format version, stable card IDs, whiteboard coordinates, typed card contents and ordered inputs. Stored in the named project `.canvas` file. Tabs resolve the file via workbench document identity. |
| Scene, document and asset reference | Project-relative resource identifier, resolved against the current project. Assets and scenes own authoritative contents. A missing resource is an explicit unresolved reference. |
| Context node | Ordered references to member cards on the same board. Validate dangling references and prevent cycles along generation edges. Resolve the linked input snapshot by identity for each run. |
| Generation run | Target board and card identity, prompt, resolved inputs, provider route, active request identity, status and result. Keep active runtime state separate from persisted board state. Persist the last valid result reference and associated authoring data. |
| Scene draft | Validated authored document candidate with linked project resources. Preview requires no mutation of an open authoritative scene. Publication creates one normal `.ascn` file only when saved. |
| Capability | Discovered provider, current authorization/readiness and compatible operations and inputs. Provider settings own credentials. |

On reopen, validate version and references before binding the document as editable. Save one board atomically through the workbench and report conflicts using its normal document behavior. Async results attach only to the requesting board/card and current run. When a board moves inside a project, its project-relative resource references retain the same resolution.
