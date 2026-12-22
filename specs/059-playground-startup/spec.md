# Playground startup and the miniature world

**Work item** `059-playground-startup` · **Status** Draft for approval · **Base** `f902c17b8`

[Interactive proposal, revision 1](preview.html). The user selected **01 · World**. Only the island, startup status and recovery state belong in the viewport. The comparison tabs, demo clock and test controls are exclusive to this proposal.

## User Scenarios & Testing

### 1. Open a project and keep editing (P1)

Open **Create → 3D Starter** with an empty browser cache. While the scene starts, violet tiles rise into an isometric island with a stream, trees and a cabin. The user can enter a prompt or browse files. The first usable scene replaces the island immediately, even midway through the animation.

### 2. Understand a longer wait (P1)

On a slow connection, see which step is active, such as downloading the engine, preparing graphics, loading resources or drawing the first frame. Show a byte percentage only when the total matches the bytes counted. Show completed resources out of the actual total when known. With no reliable total, show activity and a stage label. A fast repeat launch can go straight to the scene.

### 3. Recover from an interruption (P1)

Interrupt a resource request. The animation stops, the existing localized failure and retry action appear, and the draft stays intact. After retry, late messages from the old attempt cannot change the new status. A failed update to an already visible scene retains its previous frame.

### Edge Cases

Cover missing length, compressed transfers, unsupported WebGPU, cancellation, project switch, an older Player without progress events and an instant first frame. A user requesting reduced motion sees a still island and changing status. Narrow and touch layouts retain readable text and an accessible retry button.

## Requirements

### Functional Requirements

- **FR-01** Render the approved island inside the existing scene area only, using the current theme and local assets. No extra download, second renderer, sound or minimum viewing time. Keep a completed island visible during extended waits with subtle ambient movement.
- **FR-02** Keep startup status accurate in English and Russian. Announce phase changes to screen readers without announcing every byte. Never infer time remaining or claim readiness from a timer.
- **FR-03** Preserve the existing first-frame, error, retry and warm scene replacement behavior. Stop visual work on completion, failure or teardown. Ignore stale and foreign progress.
- **FR-04** Reduce waiting by overlapping independent resource downloads and compiling the engine while it arrives where supported. Serve the existing compressed engine when accepted by the local client. Preserve uncompressed and buffered fallback, resource contents, deterministic mounting and error handling.
- **FR-05** Measure first and repeat launches. No speculative engine download on unrelated pages, persistent storage changes, hosting migration or native editor changes.

### Key Entities

A launch attempt belongs to one preview and scene revision. A progress update describes a stage and optional completed and total quantities for that stage. Only the active attempt can publish updates.

## Success Criteria

### Measurable Outcomes

- **SC-01** In the 3D Starter, a draft typed during startup survives until the first frame. Switching between editor and Play retains the previous frame during a warm reload. No loading screen covers a ready scene.
- **SC-02** Exercise slow, unknown-length, failed, retried and cancelled loads. Verify each stage, keyboard retry, reduced motion and legibility in both languages on narrow and desktop viewports.
- **SC-03** Compare at least five cold and five repeat runs per build on the same machine and local server with the same project. Report median project-open to first usable frame and phase times. Target at least 20% lower cold median and no repeat median regression above 5%. Report missed targets explicitly.
- **SC-04** Verify the same scene renders, runs and stops with compression on and off. Verify all requested files are present and identical after decoding. The existing 314-file transfer probe is diagnostic only.

## Assumptions

The fixed Player and WebUI can be exported together. Localhost is the initial measurement environment. Remote delivery depends on the hosting server. Browser caching and network latency vary.

## AdaEngine Design

The WebUI workspace owns the island and accessible status. The isolated AdaWebPlayer remains the only scene renderer. Its startup reporting extends the existing preview channel with optional, origin-, source- and revision-checked progress. Existing load completion remains authoritative. The web export owns loading and the local Playground server owns transfer encoding. Keep generic exports compatible. Bounded parallel reads avoid sending hundreds of requests at once. Streaming compilation can overlap graphics setup. A synthetic percentage, unconditional background prefetch and a new persistent cache would add misleading information or costs outside the selected flow.

Update [Ada Studio Web](../../Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioWeb.md), already linked from AdaEngine DocC, with a 3D Starter walkthrough covering startup, editing and retry. Exercise the walkthrough, check localization, run affected WebUI, export and server tests, verify DocC guide links and the offline catalog, and retain browser captures and timing evidence for independent review.
