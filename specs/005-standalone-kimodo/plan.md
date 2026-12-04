# Implementation plan

[Approved specification](spec.md)

## Technical approach

Extend the signed archive contract with a native worker for the current host OS and architecture. Preserve publisher pinning, verified staging, and release-bound project consent. Add Linux to the existing platform schema and desktop tool entry points. Mount the package's existing AdaScript and UI on both hosts.

Start the verified worker directly with the absolute request path. Keep the provider-neutral JSON job, event and clip formats. Use Windows Job Objects and Linux process groups for cancellation and deadlines. Validate the returned clip and target before preview or save. Give the Linux runner executable permission during verified package staging.

Build the plugin's Windows and Linux launchers and Python wheels in the matching CI jobs. Bundle the launcher and locked dependencies metadata with shared AdaScript, UI, Python and SOMA retargeting. The launcher owns the user cache and provisions dependencies. The worker checks CUDA and model access.

## Ownership and evidence

Studio Tools owns package verification, grants and job orchestration. The shared process runner owns process lifetime. Compiler Core and AdaScripting own platform declarations. The external plugin owns its packages, launcher, UI and inference pipeline.

Capture Red, Green and Refactor evidence for platform matching and native Studio worker launch. Exercise tampering, cancellation, staleness and portable clip writes. Run plugin packager, launcher and retarget tests on both hosts. Stage both distributions, validate the panel in English and Russian, and verify native Linux launch and actual Windows RTX 4070 generation, save, restart and export. Update Animation Authoring, Editor Guide navigation, Studio Tools and the plugin README. Regenerate and verify offline guides and supply both diffs and validation logs to independent review.
