# Quickstart for Validation

1. Build the production browser Player and launch the existing loopback Playground using separate editor and Player origins. Run the WebUI tests and validate the negotiated catalog.
2. Load `side-scroller-3d` in a temporary project. Use a deterministic agent provider fixture to replay one obstacle and restart. Compare the score before the obstacle, after scoring, before restart and after restarting. Change the fixture's scoring rule to award two points, rerun and require a failure. Apply the correction through the assistant and rerun.
3. Run a game UI fixture with mouse and touch in separate viewports. Repeat the fixed-step jump under identical settings. Cancel one run with an input held and retry from a fresh session.
4. Run the side-scroller's existing AdaScript tests, then a filtered intentional failure and an unmatched filter. Check the same project with the native runner. Validate the public docs and offline snapshot.
