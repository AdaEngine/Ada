# Liquid Glass horizontal prefilter proposal

**Status** Approved by the user in the task conversation

The [approved design](spec.md) sets a 20% GPU-time reduction on Windows Vulkan. The equivalent arithmetic rewrite saved less than 2% in the native large-surface and multi-control workloads. A diagnostic localized most of the remaining cost to the background samples. In a separate Windows Vulkan prototype, a half-pixel horizontal prefilter and the original vertical sample positions reduced median GPU time by 30% for the large surface and 36% for the four controls. Prototype pixels differed by at most one RGB level with identical alpha. The native AdaEngine production path still needs implementation and measurement.

## Proposed design

For regular glass whose physical blur radius is 14 pixels, render a horizontal blur into a temporary texture with twice the horizontal sample density. A 14-pixel blur places samples at multiples of 3.5 pixels. The shifted bilinear samples are linear between half-pixel grid points, so the final shader can recover the same horizontal filter value for the original fractional sample coordinates. It then applies the nine original vertical samples. This replaces repeated horizontal filtering while keeping the Gaussian footprint and preserving animated refraction.

Use the direct shader when the radius or alignment is unsuitable, when sampling may encounter the background's horizontal clamp, or when the prefilter would cost more than the direct path. Keep the existing current-frame capture and composition order. The prefilter uses one reusable RGBA16Float target per render world with a 64 MiB retained-memory cap. Its full-target size is about 32 MiB at 1920 × 1080. Skip the prefilter if the allocation or backend format capabilities are unsuitable. Reuse resources only with safe GPU lifetimes, and cover alternating windows and resize in validation.

Enable the fast path first on native Windows Vulkan and keep the direct shader available on every backend. Existing styling APIs and visual settings apply. This is an internal implementation change with the same documentation scope as the approved design.

## Acceptance

Measure matching Release SAGA Vulkan runs with all copies and passes included. Retain the approved 20% goal for the two glass workloads. Compare pixels against the unchanged renderer at full resolution and check exact alpha and outside-glass pixels. Exercise production draw order, edges, clip, camera viewport offsets, animated glass, scale changes, resize and simultaneous windows. Run shader compilation and the serialized GPU regressions before independent review.
