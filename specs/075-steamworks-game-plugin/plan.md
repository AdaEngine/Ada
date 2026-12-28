# Steamworks game plugin implementation plan

## Technical context and constitution check

Use the existing Swift 6.2 Studio and AdaScripting packages on Windows x64, the Store's
Tools addon contract, and Valve's flat client ABI from a locally supplied SDK. The
runtime remains an opt-in and reports unavailability on all other hosts. Windows
exports reuse the shipping game-only AdaScript runtime with a standalone entry point.
Preserve the accepted scope, unrelated work, native player isolation, and compatible
project decoding. Add real archive, gameplay bridge, and distribution tests with
Swift Testing. Record Red, Green and Refactor, run Ada contribution validation, and
obtain independent review. The approved visual direction includes the Runtime
settings proposal in this work item and the seven-screen follow-up mockup.

## Ownership

1. **Runtime addon.** Extend the common Studio ZIP entry point with a fixed, versioned
   Steamworks descriptor. Store a validated receipt under the project and keep SDK
   folder selection local. Render installation management and Steamworks Runtime
   settings using Studio controls and English/Russian localization.
2. **Game API.** Give the AdaScripting owner a typed client lifecycle and a small,
   always-available AdaScript API. Only a configured Windows game session loads the
   local Valve DLL. Use named symbol and ABI checks, match the effective Steam App ID,
   pump callbacks serially, and make achievement states observable. Handle errors,
   timeout, reload, duplicate requests, and shutdown explicitly.
3. **Windows Play and export.** Prepare an isolated local launch context for Studio
   child Play. Use the same game API for a relocatable Windows player distribution,
   with an explicit packaged game role and a required DLL only for an enabled Steam
   export. Keep the existing output in place on failure. Diagnose enabled
   Steamworks on unsupported export targets.
4. **Delivery.** Build a deterministic, declarative ZIP with guide, license, and an
   opt-in example. Validate the public listing/download under the authorized Store
   account when publication checks pass. Link and verify Studio Steamworks DocC and
   its offline article. Use a Steam partner test application for live achievements.

## Validation

- Verify malformed ZIP contents, project isolation, installation integrity and safe
  updates, disabled and unsupported behavior, successful and failed adapter callbacks,
  launch teardown, and clean staging of enabled and disabled Windows exports.
- Build and run the actual Window Play path and a relocated exported player with
  Steam SDK absent from the recipient machine. Exercise the documented example with
  Steam available and unavailable. Run validation of the Store archive and listing.
- The real Steam result requires the matching developer SDK and a permitted test game,
  achievement, account and depot. Store publication requires a signed-in publisher
  with rights to distribute the addon. Report missing prerequisites as blocked evidence.
