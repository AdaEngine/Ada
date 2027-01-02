# Retain the previous mesh and apply the transform

The live editor applies a valid in-place transform to the retained
representation when mesh replacement fails. It keeps the failed request
separate from the installed record and suppresses repeated loads only while
both snapshots still match. If the editor returns to the installed source,
it restores that representation's diagnostics and asset references.

The existing in-place edit constraint for authored keyframe clips also applies
to the fallback because the loader bakes their base transform.
