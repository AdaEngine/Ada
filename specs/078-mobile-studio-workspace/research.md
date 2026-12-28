# Mobile editor decisions

- The existing project preparation routine writes a default scene even during reads. Restrict scaffolding to new projects. Resolve the project's own entry before opening a file. Preserve legacy extensions and surface unavailable scenes.
- Mobile scene covers currently instantiate their own workbench. Keep a project-scoped session so a size-class change cannot reset history. The existing save path already guards newer disk content.
- A wide compact phone needs a landscape panel even when the regular-width split does not activate. Honor the physical hinge for Duo and keep the keyboard separate from device posture. Keep the original game preview available.
- Home and workspace currently share automatic glass placement. Customize only the bottom row and retain the side controls. Play is an action with a return destination.
