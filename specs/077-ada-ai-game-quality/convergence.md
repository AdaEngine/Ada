# Convergence findings

Scope covers FR-001 through FR-007, SC-001 through SC-004 and the browser, desktop, evaluator and documentation changes in the plan. The approved specification is unchanged.

| Area | Evidence | Remaining work |
| --- | --- | --- |
| FR-001 | The WebUI check uses the negotiated Play scenario, compares expected assertions on the same revision, identifies concrete failures, and respects the existing repair limit. A Windows debug build passed the 15 EditorCloudAgentTests, including hosted guidance, mode and tool selection. | Verify model adherence in fresh trials. |
| FR-002–004, SC-001 | The offline command reads actual Web and Windows reports. Both ice controls scored 0,1,2,3,0,1. The English firefly control reached 0,1,2,3,4,5,0,1,0 on the Web and 0,1,2,3,4,5,0,1,2,0 in Studio. Injections cover false awards, early finish, stale or absent observations, missing reset and skipping a required jump. | Keep test controls outside comparisons. |
| FR-005–007, SC-002–004 | Local worksheet and comparison tests cover English prompts, pairing, missing evidence, failures, repeatability, preference and regressions. Offline guides and navigation pass. The guide-only DocC build includes the two creator articles. The complete DocC conversion using all 18 symbol graphs passed in WSL with the two updated articles present. | T008 has no approved credits or player sessions. Results remain unmeasured. Native Windows DocC reported invalid file names before the successful WSL run. Complete T010 validation and independent review. |

## Local evidence

In `.build-tools/quality` see `native-test.log`, `verified-web.log`, `localization.log`, `web-build.log`, `play-web-current.log`, `control-results.json`, `web-fireflies.json`, `fire2-scenario.json`, `cases/*-result.json` and `AllGuides.doccarchive`. Controls use the pilot Player and installed Studio with the current WebUI logic. Browser and native frame timing differ. The first, shorter desktop trace `fire-scenario.json` stopped at four and was retained separately. The longer run includes all five. Both ran the same controlled scene. The browser images show a night sky and the Windows win frame shows a lighter sky. These checks do not certify visual parity.

The WebUI suite passed 547 tests, including 20 focused checks. The production web build, localization check, isolated Player integration and native contract verification passed. `docc-linux.log` records the Linux conversion, with unrelated documentation warnings. `wsl-dir.txt` identifies the temporary archive directory.

The contribution runner recorded behavioral failures before fixes and reran the tests. The initial zigzag check turned left at a right-hand bend. The corrected trace turns right. Additional regression tests cover duplicate checks, runtime diagnostics, missing observations, empty control input and an interrupted comparison. Independent review identified these gaps before the final checks. No change to creator language support, credit handling, player permissions or the browser acceptance criteria is intended.
