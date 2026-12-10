# Verify Cloud panels in the WebUI build

- **Result**: verified

The original contributor quality job failed to find `cloud-panel-messages.json`. The unmodified WebUI build reproduced that failure locally with `ADA_CLOUD_PANELS_DIST` pointing to an absent directory.

At website `main` revision `dd33e1cb`, `npm ci --include=dev` and `npm run build:panels` emitted the JavaScript, CSS, and message-key manifest. With `ADA_CLOUD_PANELS_DIST` set to that output, the same WebUI build succeeded and emitted `studio.js`, `cloud-panels.js`, and `cloud-panels.css`. All 305 WebUI tests passed.

The workflow YAML parsed and points to the same source revision and output path. The changed workflow still needs a hosted run with the WebUI profile selected.
