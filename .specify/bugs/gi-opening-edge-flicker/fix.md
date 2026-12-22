# Opening-edge flicker fix

When a receiver has only a borrowed fallback probe, the resolve blends that estimate into matching history with a weight of 0.06. It does not clamp the existing estimate to the single borrowed sample. The history surface texture records whether the old estimate came from an actual probe. When the current pixel uses a fallback, reprojected taps containing default sky are rejected in addition to the depth and normal tests.

Pixels with compatible probes continue through the existing blend and clamp. Thin receivers that continue to require a fallback can take longer to respond to a real lighting change. The new GPU fixture uses the reported fixed camera pose and checks both opening edges after a 60-frame warmup with ambient occlusion off.
