# Browser contract

Launch with `?scene=fireflies` or `?scene=foundry`. Add `&stress=1` for the larger population and `&auto=1` for deterministic motion. A click triggers a wave, pointer movement steers the scene. The keyboard switches scenes and load, resets movement, and hides the readout.

The driver obtains one local JSON record per run, including validity, timing data and environment. It exits unsuccessfully on invalid samples, fallback rendering or page errors. No external service receives the report.
