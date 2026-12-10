# Implementation tasks

- [x] T001 Record the missing debug Play request regression and verify real browser sampling.
- [x] T002 Add debug shell selection and revision-scoped Player sampling.
- [x] T003 Render the status badge and verify release, debug, project change, and responsive states.
- [x] T004 Document building and using the debug shell in Studio Web.
- [ ] T005 Validate WebUI and the exported browser runtime and obtain independent review.

T005 evidence includes the WebAssembly build, both frontend builds, 180 WebUI
tests, browser captures, and a scoped independent review. Visibility reset
passed a controlled sampler check. The headless browser did not transition
the tab to hidden. The full contribution profile remains open.
