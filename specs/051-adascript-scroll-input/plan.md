# Two-axis scroll input plan

1. Recover the scroll-only change from the stash and use the existing AdaInput event pool and event ownership marks. Query both signed axes without altering mouse motion or named wheel actions. Match precision and Shift together. Honor modal capture even without bindings.
2. Expose both call forms in the compiler catalog, the Gravity interpreter and the native Input host. Use the existing two-component vector representation and callback lifetime. Keep platform event producers unchanged.
3. Exercise real input frames and AdaScript consumers with Swift Testing. Record the initial behavioral failure, the passing implementation and the refactor check. Run the affected suites and contributor checks on macOS, with cross-platform validation in CI.
4. Update Sources/AdaScripting/AdaScripting.docc/AdaScriptECS.md under the existing AdaScripting.md topic. Exercise the panning and zoom example, verify its link and regenerate the offline Studio guide. Review the diff independently before completion.
