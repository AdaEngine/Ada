# Cloud panels are missing from contributor web builds

- **Result**: in-contract

On `main` at `1868872c`, contributor quality ran `Editor/WebUI/scripts/build.mjs` without building the Cloud panels or setting `ADA_CLOUD_PANELS_DIST`. The build failed opening `cloud-panel-messages.json` with `ENOENT`. The log is in the [contributor-quality artifact](https://github.com/AdaEngine/Ada/actions/runs/48541672810).

The WebUI build requires panel JavaScript, CSS, and a message-key manifest from the AdaEngine website. The workflow currently installs only the WebUI dependencies. Restore the build prerequisite by building panels from a pinned website revision and passing that output path to the existing WebUI validation step. Apply those setup steps to the WebUI profile.
