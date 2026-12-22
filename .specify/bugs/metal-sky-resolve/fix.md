# Fix — screen-probe sky visibility on Metal

Use the single receiver-matched probe to constrain resolved sky history and
hold the reprojected sky across frames without an observation. Retain the slow
blend for borrowed probe light and the existing depth and normal rejection.

An isolated repeat still showed the lit band on the ball with both the old
resolve and the sky-only history change. The evaluation pass's own normals
confirmed that the band was on the lower surface of the ball. A trace starting
two voxels out can miss the near side of the floor. A half-voxel sample that
is sufficiently inside the field and still decreasing along the outgoing
normal identifies that nearer blocker. The decrease is required so a coarse
open receiver, whose field opens along the same direction, retains its sky.

A broader early check occluded the coarse open wall. The narrower check
passed the open-wall and thin-floor tests, and the unchanged original and
sparse-light acceptance tests passed together with the resolve correction.
