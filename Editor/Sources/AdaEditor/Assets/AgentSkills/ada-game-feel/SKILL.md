---
name: ada-game-feel
description: "Responsiveness, jumps, impact, camera"
---

# Diagnose game feel

Start with one moment the player can repeat. What should they notice or decide, and what must stay unchanged? Preserve deliberate weight, suspense, accessibility choices and genre. For a review, respond in chat. Change the project only when asked.

## Locate the delay

Trace the input the game accepted, the rule or movement change, the first visible and audible cues, the outcome and the next accepted action. Mark unknowns. Separate acknowledgement from success. A wind-up can acknowledge input immediately while delaying commitment. In a puzzle, preview the selected cell on input and confirm placement only after the rule accepts it.

- Use the same clock for intervals. Keep simulation ticks, rendered frames and real time separate. Convert a frame count to milliseconds only with a known stable rate for that sequence. Preserve uncertainty when captures are sparse.
- For example, movement at 16 ms and a pose change at 96 ms on the same timeline leave an 80 ms gap. Test a more distinct first pose with the same trajectory. The movement may already be visible. These observations cannot establish physical button-to-display latency.
- One screenshot can show a hidden landing spot. To judge timing, ask for a timed sequence or collect one with available tools. Scheduled inputs and occasional snapshots establish event order or bounds. They cannot establish exact display latency.

## Pick one experiment

- **Late or floaty jump.** Compare acceptance, takeoff, apex, descent and landing. Check short and held input if supported. Separate animation blending from motion and camera follow. Keep a world landmark in view. If only the pose lags, leave the trajectory, collision and reachable ledges alone.
- **Unclear impact.** Compare anticipation, contact and recovery at play scale. Is the contact pose readable? Is the response tied to the actual event? Try one clearer silhouette, local cue or earlier sound onset. Recheck repeated events. Preserve the next decision and keep decoration out of collision geometry.
- **Disorienting camera.** Trace the player's next target through a turn, rise and landing. Compare one framing change such as gentler vertical tracking or looking ahead. Check visibility behind the player after reversal and near boundaries. Respect requests for a stable view.
- **Slow retry.** Separate failure recognition, forced waits, reset and the first meaningful input. Keep useful information and intentional pacing. Compare repeat attempts with one avoidable wait shortened.

For quiet placement, a solid outline replacing a dotted preview can be enough. Try a rejected placement too. Keep the next cell visible and input available. Respect reduced motion, avoid flashes and make important cues distinguishable with sound muted and without relying on color alone.

Treat hit stop as an optional timing experiment. Define the triggering event, affected actors, duration with units, and which timers, queued inputs and animations continue. Prefer a local presentation change when rules must stay fixed. Avoid a global freeze or blocking wait. Check a miss, repeated contacts, pause, recovery and restart for lost inputs or duplicate outcomes.

## Compare and report

For requested changes, use the current project and `ada-game-builder`. Keep a single tuning source. Use `ada-3d-animation`, `ada-sound-design` or `ada-game-ui` only for the affected layer. Follow `ada-build-run` for available Swift target tests or AdaScript checks. Use `ada-visual-verification` for rendered behavior. Trust only tools the host advertises.

Replay the same setup, controls and destination before and after the change. Verify the protected rule and the new cue independently. Name the observation, likely cause, one change, tradeoff and retest. Distinguish a computed interval from a player's opinion. Leave sound, feel or device response unverified when playback, players or the device are unavailable.

Conceptual reference: [kociden/sakurai-skill](https://github.com/kociden/sakurai-skill/tree/913dc46b9dedc5e0b12e3834d25d684cf8213f87/skills/sakurai), an unofficial summary. The examples and checks here are specific to Ada Studio.
