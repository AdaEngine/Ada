# Local inbox repeat sign-in verification

- The HTTP regression reproduced the loss of the remembered address at the ten-minute boundary before the repair. The same test passed with the repair and verified replacement of the expired code by a fresh delivery.
- The empty inbox test passed with a Russian browser preference and a custom local Playground port. The WebUI development Python suite passed all 22 tests under Windows and WSL.
- A mailbox HTTP stress check interleaved 50 deliveries and 50 refreshes for one address. All responses succeeded, and only one record remained on disk.
- The Windows Chrome and Edge smoke used separate browser contexts with a disposable account on the restarted WSL stand. Chrome signed in first. The fixture delivery was then aged past ten minutes. Edge showed the address without the expired code, followed the account link, requested a fresh code and signed in to the same account. The Russian mailbox fit the 390 px viewport.
- The shared Spec Kit task gate detected concurrent changes for the separate Playground image generation task. Whole-launcher Ruff and Bandit checks also reported existing findings outside the mailbox change.
