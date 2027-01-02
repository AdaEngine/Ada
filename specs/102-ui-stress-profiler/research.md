# Decisions

- The reference at e7aeb804605e8b220d0213e47617e23a5c258b3b builds on Windows.
  All nine smoke cases pass. The base scene contains 5,396 monochrome sprites and
  204 quads. A replacement GPUI implementation would introduce unnecessary differences.
- Use the offscreen production path exemplified by
  `Editor/Tests/AdaEditorTests/EditorUISnapshotRenderer.swift`. Reuse the world, queue
  and target for a stable viewport. Reading the texture each iteration would serialize
  the GPU, unlike the upstream D3D11 renderer.
- The GPUI harness times actions without display pacing. Preserve sample counts and
  normalize each sample by its own iterations. Compare growth-sensitive cases only
  with sufficient workload evidence. A display FPS counter cannot make this comparison.
