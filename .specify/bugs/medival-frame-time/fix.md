# Reduce Metal frame stalls during product Play

The SAGA bridge was waiting for GPU completion of the SceneView render
target and then each window presentation before accepting further work.
On macOS, use the existing ordered retirement path for render targets
that allow it. Ordinary completion handlers, empty fences, GPU timing
and debug validation retain their ordering. The original single window
backbuffer stays unavailable until its own presentation ticket retires.
Wait at the next acquisition of that window so simulation can proceed.
The native device still decides when GPU submissions execute.

The Play inspector also used to sort all live names after a single spawn
or removal. Retain the sorted survivors and insert small additions by
binary search. Larger changes use a full sort. Neither the controls nor
their refresh frequency change.

In the companion Medival project the pose calculations reuse unchanged
scales and identity rotations and normalize quaternions without scratch
arrays. No scene assets, presentation resolution or simulation steps change.
