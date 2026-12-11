# Implementation tasks

- [x] T001 Implement and test hosted Web provider isolation, connection state and settings.
- [ ] T002 Implement and test the mobile connection lifecycle and integrate it into Agent settings.
- [x] T003 Exercise local connection states, return handling, rejection and cancellation using deterministic test responses.
- [ ] T004 Localize the settings, document the workflow and check the rendered UI.
- [ ] T005 Confirm the partner contract, wire the OpenAI OAuth and Responses adapter in Ada Cloud, and verify turn usage, refresh and revocation on staging. Blocked on partner access.
- [ ] T006 Run independent review and record the actual readiness of the local slice and staging-dependent work.

## Local evidence

- The final Web slice passed 16 focused tests including loopback SSE, provider isolation, status from a different Ada account, cancellation, and English/Russian rendering.
- The real Web assistant dialog completed a fixture consent flow in Chromium. It preserved the previous billing selection until Continue, loaded the Plan model catalog, and supported disconnect.
- Two Swift tests against the production return parser passed in an isolated SwiftPM target. The iOS-specific sources parsed against the simulator SDK, and the Android manifest generator preserved Device Code and generated verified-link filters for the two HTTPS hosts.
- After the merge with current main and regeneration of the native agent contract, all 316 WebUI tests passed. The WebUI build, localization and 60 offline guides passed.
- The macOS Editor build and all 1,996 Editor tests passed. Regression coverage includes rotating the mobile conversation when the Cloud owner changes and rechecking the Web card owner after refreshing the connection. The changed Swift files also parsed for the iOS Simulator target. This does not provide current mobile runtime or real OAuth verification.
- The iOS simulator build is queued in bq as #400 and the Android APK build as #401. Native rendered validation, production links, and OpenAI usage are pending.
- Independent review found no remaining blocking local client defect after account binding and history isolation. Feature approval remains open pending mobile and real backend evidence.

## Ada Cloud local evidence

- The Ada Cloud workspace contains the production routes and a provider adapter gated by configuration. The test target substitutes OpenAI at the provider boundary and exercises real PostgreSQL and Redis.
- The full Ada Cloud test run passed 98 tests across 23 suites. The Plan tests cover cookie/bearer separation, revoked sessions, mobile return replay, encrypted grants, cancellation and expiry revocation, OAuth Basic encoding, connection binding and streamed tool output. Wallet regression tests also passed.
- A separate loopback browser smoke connected the production Web Studio settings to actual Ada Cloud HTTP routes with a mock OpenAI sign-in. Consent populated the Plan catalog, a selected Plan model produced a streamed response, and disconnect prevented a subsequent request.
- Public partner access, actual OpenAI plan usage, Apple/Android domain associations, and mobile native runtime verification remain pending.
- Android preflight passed with Swift 6.4, the matching Android Swift SDK, NDK r30 and Android build tools 36.0.0. The installed artifacts are isolated under the Seagate build directory. The queued command for #401 was updated in place to use those paths.
- iOS #400 reached Swift compilation and found a state property shadowed by a local binding. The one-line fix was independently reviewed and the incremental retry #403 passed. The simulator app has bundle ID `org.adaengine.editor`, an arm64 executable and the AdaEditor resources, and passed strict signature verification.
- Android #401 reached SwiftPM and failed before compilation because the Android staging helper had omitted SloppyA2UI. The first retry #404 exposed the transitive EventSource dependency. All seven local packages in the evaluated SwiftPM graph are now present in staging, including EventSource, and the next retry is #407.
