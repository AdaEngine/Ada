# Mesh replacement leaves the viewport transform out of sync

- **Source** [AdaEngine/Ada #255](https://github.com/AdaEngine/Ada/issues/255)
- **Baseline** `6bad1b476655dd7a74742723f4b88baed0aa2bd4`
- **Severity** Medium
- **Result**: in-contract

A live scene edit can replace a mesh source and update its transform together. When
replacement fails and the editor keeps the previous mesh group or collider, the
independent transform should still apply to that representation.

`EditorSceneLiveEdits.reconcile` keeps the previous entity, applies visibility
and hierarchy metadata, then records the entire requested entity as installed.
This leaves the viewport at the old transform and can make subsequent
reconciliation treat unapplied fields as current.

Exercise the hosted scene viewport with a real GLB mesh group. Change its source
to a missing file and its position to a new value in a single document revision.
Wait for the failure to be published and verify that the original mesh group
remains at the new position. Update live edit reconciliation to keep the
installed record consistent with the runtime entity and remember the failed
request so unrelated work does not repeat it.
