# Medival forward shader checks

Use a native M3 Pro Release player with Metal HUD and the Valley siege. Press
T at 0.5 s, release at 1.2 s, move at 3 s. Measure the scene frame sequence at
6, 10, 14, 18 and 22 s in a 24 s run, with the original 2048 × 1400 target.

Set ADAENGINE_SAGA_TRACE_GROUPING=1 and ADAENGINE_VIEWPORT_LATENCY_TRACE=1.
Use MEDIVAL_FRAGMENT_TRACE to pass the log to
`python3 -m unittest script.tests.test_medival_fragment_time`.
The opt-in test matches command identifiers across labels, encoder counts
and GPU callbacks. It requires at least 500 populated, fully grouped frames.
Its 12.5 ms budget reserves a quarter of a 60 Hz frame for the rest of the
pipeline. This is a regression threshold for this workload on M3 Pro. It
does not certify 120 FPS or measure hardware presentation timing.

The first control failed at a 13.50 ms median over populated passes.
The updated player passed. The steady measurement window showed a median
forward command interval of 13.75 ms before and 10.86 ms after. These
intervals include overlapping GPU work and must not be added together.
The first updated run coincided with the start of validation package
resolution. Treat it as diagnostic. Exclude runs with script errors, missing
geometry, diagnostic changes to lighting or unsuccessful launches from
product results.

26 focused tests passed on Metal, including a zero-tolerance pixel comparison
of a ground material with and without a bound height texture at zero strength,
the PCSS/contact transition, alpha masks, graph output and cascade boundaries.
The complete platform matrix remains unverified.

A second comparison ran with validation package compilation paused. The
median steady main command interval fell from 13.296 ms (922 commands)
to 11.898 ms (1000 commands), GPU active time per update from 15.02 to
13.71 ms and the publication interval P95 from 29.65 to 27.10 ms. The
median of the four sampled frame rates rose from 56.875 to 60.125 FPS.
Both runs retained 140 median geometry draws in one encoder with no
script errors. P95 still exceeds a 16.67 ms frame.

In Studio product Play with HUD, the separate child produced 64.75, 68,
68 and 61 scene frames per second in the four windows, median 66.375.
These are scene publications, not instantaneous display rates. A later
refactor extracted the unchanged forward draw ordering into a helper.
