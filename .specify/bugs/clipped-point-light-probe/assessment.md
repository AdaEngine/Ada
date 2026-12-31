# The moving-light check reads clipped pixels

- **Result**: in-contract

The surface cache contract requires the lit region to follow a moving point light within thirty frames (013, story 3). The Windows Vulkan validation run failed one check out of 539, at Render3DSurfaceCacheTests.movingPointLight. Four of ten separate runs also failed. All ten saved images had the maximum possible green value at every pixel of the brighter 9 by 9 sample, even in passing runs.

The room disables tone mapping. An 8-bit readback cannot measure changes above display white. Give this test a fixed exposure with enough headroom to distinguish the two probes. Verify that neither measurement clips in either image. Keep the existing point light, materials, bounce configuration, sample locations, frame limit and twofold change requirement. Only adjust the measurement inside this test.
