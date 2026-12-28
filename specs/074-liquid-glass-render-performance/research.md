# Liquid Glass implementation research

The current shader samples a 9 × 9 product Gaussian kernel. For physical radii at or above four pixels, the ratio of distance between samples to Gaussian width is constant. Below that limit the shader uses one-pixel spacing and the weights still depend on the effective radius. Evaluating normalized symmetric weights outside the inner loop can reduce arithmetic while preserving sample coordinates and clamping. The edge gradient can also be omitted wherever refraction, dispersion and the directional border cannot contribute. Verify the effect of each change on rendered pixels and GPU time. Fractional refraction and arbitrary sample spacing can change the result of downsampling, prefiltering or folding adjacent samples into a single lookup.

The UI already uses reusable scratch textures and a padded region copy. Capture reuse must preserve preceding contributions to the background. Command-buffer timestamps can omit copies before the first timestamped command. Keep those copies inside the timed interval when comparing the full glass workload.

There are no new persistent entities or public interfaces. The existing per-draw parameters and same-frame capture dependencies are the behavioral contracts.
