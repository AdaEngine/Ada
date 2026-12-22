# Bug assessment — screen-probe sky visibility on Metal

- **Slug**: metal-sky-resolve
- **Created**: 2026-12-22
- **Source**: Ada #259 publication validation and independent repro on main 2fc3c3521
- **Verdict**: valid
- **Severity**: high
- **Result**: in-contract

## Reproduction

Run the SAGA Metal GPU package with the unchanged ball-on-thin-floor and
temporal-upscaling acceptance tests. Both main and #259 see a brightest
underside sky value of 0.68235296 with a maximum of 0.2. The roof opening
reaches 0.8846721 of its settled sky visibility in six frames, below 0.9.

## Cause

The sparse-probe history change makes a single geometry-compatible sky probe
follow the slow fallback path and blends toward the full-sky default when
coverage has no current observation. The former stalls convergence and the
latter injects unobserved skylight into a valid receiver history. Replacing
only the resolve shader in an isolated Metal package with its previous
version made both tests pass.

## Repair

Allow an actual probe that matches the receiver to bound sky history even
when it is the only one. Retain the validated sky value when there is no
current observation. Keep the gradual blend for sparse bounced light and
borrowed sky, and retain depth, normal and invalid-history checks.

Keep both thresholds and fixtures. Retest the original pair and the sparse
slat and opening-edge stability tests. No public controls, storage or guide
instructions change.
