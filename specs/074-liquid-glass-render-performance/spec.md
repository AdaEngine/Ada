# Feature Specification: Liquid Glass render performance

**Created** 2026-12-28 · **Status** Draft for human approval

## User Scenarios & Testing

### User Story 1 - Work in Studio with Liquid Glass (Priority P1)

A Studio user wants the interface to respond smoothly when glass controls appear over a changing background. In a Release build, open the editor with the glass search and agent controls visible. Repeat the same interaction and viewport movement before and after the change. Measure the GPU cost of drawing the glass and the intervals between displayed frames.

1. **Given** a single large glass surface over a moving, high-contrast background, **when** the view animates at native resolution, **then** the effect follows the current background and costs less GPU time.
2. **Given** several glass controls visible together, **when** the user scrolls or changes which control is highlighted, **then** each control keeps its appearance and layering and the glass workload costs less GPU time.

### User Story 2 - Preserve authored glass in Play (Priority P1)

A game author expects existing glass styles to look the same in Play. Run a small scene containing regular, clear, interactive, custom dispersive, and zero-blur glass over a moving checkerboard. Compare matched frames against the existing renderer at the same physical size.

1. **Given** overlapping glass and ordinary UI drawn between the glass elements, **when** underlying content changes, **then** each element picks up the content already drawn behind it in the current frame.
2. **Given** two windows with different backgrounds and scales, **when** the user resizes or switches between them, **then** each renders glass from its own current background without flashing or stale pixels.

### Edge Cases

- Check zero blur, non-default radii, strong refraction and dispersion, translucent borders, and interaction stretch at 1× and 2× scale.
- Check clipped and rotated glass, render target edges, a camera viewport offset from the target origin, and UI over a pixel-perfect camera.
- Check unchanged ordinary UI, the identity style, and textures reused between windows or across resizes.

## Requirements

### Functional Requirements

- **FR-001** Reduce the GPU cost of active glass in the native AdaUI camera and window overlay paths. Existing controls and authored styles must receive the improvement automatically.
- **FR-002** Preserve native-resolution output, authored blur and optical settings, shape, clipping, tint, opacity, interaction, and draw order. Each glass draw must see the current frame's background and every preceding draw that affects the pixels it samples.
- **FR-003** Preserve window, camera, scale, and render target isolation. Keep temporary texture memory bounded during animation and resize. When a shortcut cannot preserve the expected output, use the conservative rendering path.
- **FR-004** Preserve public styling APIs, preset values, and project data. UI without active glass must incur no glass captures or glass shader work.

## Success Criteria

### Measurable Outcomes

- **SC-001** On Windows Vulkan in Release, reduce median GPU time for each of two glass-heavy cases by at least 20% against the current renderer. Use one large surface and multiple controls, both with changing backgrounds. Compare three interleaved pairs after warm-up, on the same GPU, driver, drawable size, scale, scene and presentation settings. Measure the full glass workload, including any added GPU passes or copies. Record median and p95 GPU time, and capture-copy counts and pixel area. Run a no-glass control through the same fixture.
- **SC-002** In a matching native Studio Release scenario, capture displayed frame intervals by window and report median and p95 alongside GPU busy time. The glass improvement must not introduce a repeatable frame-time regression. Report Studio and Play independently when both windows are visible. A measured speedup in the fixture does not establish a display FPS gain.
- **SC-003** Compare matched output on the same backend against the current renderer. On the deterministic 8-bit test target, pixel differences must stay within two RGB levels per channel with identical alpha. Ordinary UI outside the glass coverage and the no-glass control must match exactly. Exercise the layering, resizing, scaling and moving-background cases and verify that no stale background, halo or flicker appears across consecutive frames.
- **SC-004** Run focused AdaUI behavior tests, real GPU image comparisons and the required serialized SAGA shader and golden suites. Validate native Vulkan and Metal rendering and exercise shared shader compilation and glass rendering on WebGPU. Record unavailable backend checks and timing separately from executed results.

## Assumptions

- The reported slowdown is treated as an AdaUI renderer improvement. Native Studio on Windows is the primary application scenario and Play exercises the shared runtime. The user has not identified a particular window, device or project.
- The 20% target applies to the measured glass workload on the reference machine. Window refresh rate and unrelated work affect displayed frame times.

## AdaEngine Design

AdaUI flushes the draw batch around each glass command. The UI render node ends the active pass, copies a padded region of the target into a reusable background texture, then resumes drawing in order. The shader takes 81 background samples for a blurred fragment, or up to 243 where dispersion separates the channels, with Gaussian weights evaluated in the sample loops. The existing capture crop and two-size texture reuse already reduce copy area and allocations. A [historical Windows comparison](../../.specify/bugs/atrio-gi-frame-time/test.md#adaui-window-textures) showed a difference with glass enabled, with shader and copy costs combined. The current build needs a matched baseline.

AdaCorePipelines owns shader work. Start with equivalent arithmetic and avoid optical work where it cannot affect output. Preserve the existing filter footprint, sample positions, texture edge behavior and current-frame background. Fractional sample positions matter for refracted glass, so a preblurred or downsampled replacement can alter its appearance. AdaUI owns capture ordering. If profiling shows that copies and pass boundaries remain material, a capture may be shared only when earlier draws cannot affect any texel the next glass draw samples and the captured region covers those samples. Keep individual captures for overlapping, uncertain, or incompatible cases.

Use the existing [Metal glass fixture](../../Tests/AdaUITests/GlassMetalRenderingTests.swift) as a starting point for same-size reference comparisons. Its current optional timed comparison changes both the copy and the shader. Extend the evidence to cover Windows Vulkan and the production UI path with matched inputs. Include copy costs explicitly since a blit ahead of the first timed render pass can sit outside command-buffer GPU timestamps. On Windows, use the existing [Studio performance guide](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWindowsPerformance.md) for per-window presentation measurements.

**Documentation scope** This is an internal renderer improvement. Existing styling APIs, settings, presets, usage examples, visual design and supported UI paths apply as before. No new user article, navigation entry or example is needed. The independent reviewer verifies this scope against the delivered change.

## Approved horizontal prefilter extension

The [horizontal prefilter proposal](prefilter-proposal.md) is part of this design. It adds a native Windows Vulkan fast path for eligible glass at a 14-pixel physical blur radius. The direct path remains the fallback. The intermediate target is capped at 64 MiB, and the original frame order, Gaussian footprint and acceptance criteria continue to apply.
