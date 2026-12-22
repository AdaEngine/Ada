# Repository Projects Verification

## Completed

- The Spec Kit design revision was explicitly approved before planning. The contributor runner recorded Red, Green and Refactor for the README route regression with the same formatted test.
- The focused browser provider, workspace, navigation and runtime feedback tests exercise pinned nested reads, GitHub commit preconditions, PR retry, branch-local drafts and edits arriving during a branch change.
- Edge ran a fixture through the production browser shell with local GitHub API and OAuth responses and a real isolated AdaPlayer. The fixture opened a public repository from a fragment, reached Game running and rendered the 3D scene, opened a real PNG asset, switched branches, preserved edits through reload and reauthorization, committed changes, and created a draft PR. It also opened a mock private repository after authentication and restored a separate draft after two browser tabs edited the same branch. The request trace contained no repository payload at Ada Cloud. Screenshots are in `.build-tools/repository-browser/`.
- Desktop and 390 px narrow layouts were inspected. The browser check exercised Escape and focus return, a native branch selector, the Russian PR dialog, a visible focused field and a 44 px primary touch target. Independent review identified a clipped title and draft races. Fixes were exercised in Edge and in focused tests.
- The standard bundle opened the documented Mesh Terrain Workshop project directly from public GitHub and rendered it in Edge. The browser made 16 successful provider requests. The only Ada Cloud routes observed during this read were payload-free catalog and Player configuration reads.
- Browser localization and verification of 54 offline guides passed. Ada Cloud targets `Identity` and `AICommerce` compiled with Swift 6.3.2 on Ubuntu under WSL.

## Remaining release checks

- The original base failed the standard Playground bundle and 20 full-suite cases because the native agent contract was stale. Rebuilding the Windows AdaEditor product and running the checked-in native exporter refreshed the existing generated contract. The standard Playground bundle and all 181 WebUI tests then passed.
- A live private GitHub open and write require deployment with a GitHub App installed on an authorized fixture repository. The browser passed those workflows against an authorized local provider fixture.
- The Windows native Editor product and test package built in the original isolated build directory. A focused run passed all 9 portable-project and Git tooling tests. The full native run completed 432 tests successfully, recorded five assertion failures in achievement and agent suites, and exited during the animation curve test. The changed feature has no native Swift source diff.
- The feature remains open in the contribution workflow pending the full native validation and live installed-app evidence.
