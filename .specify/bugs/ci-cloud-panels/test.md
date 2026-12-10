# Verify Cloud panels in the WebUI build

- **Result**: verified

The original contributor quality job failed to find `cloud-panel-messages.json`. The unmodified WebUI build reproduced that failure locally with `ADA_CLOUD_PANELS_DIST` pointing to an absent directory.

At website `main` revision `dd33e1cb`, `npm ci --include=dev` and `npm run build:panels` emitted the JavaScript, CSS, and message-key manifest. With `ADA_CLOUD_PANELS_DIST` set to that output, the same WebUI build succeeded and emitted `studio.js`, `cloud-panels.js`, and `cloud-panels.css`. All 305 WebUI tests passed.

The [hosted WebUI build](https://github.com/AdaEngine/Ada/actions/runs/48547533858/job/149155556862) passed along with all 305 WebUI tests. The same run found that the job-wide panel path leaked into `test_doctor_reports_missing_requirements_as_json_without_saving_state`. The updated workflow uses the WebUI build's relative lookup. With the actual panel files staged there, the WebUI build and the focused doctor test both passed in the same environment.
