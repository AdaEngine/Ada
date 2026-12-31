# Windows OpenXR host cannot resolve its message pump

- **Result**: in-contract

The optional OpenXR Windows loop calls the package-level pumpWindowsMessages function on the main actor. It was inadvertently removed alongside a Windows frame timer change. A separate Swift consumer built with the package identity and the just-built AdaPlatform module fails to resolve the name. Restore the original Windows-only helper, including its quit handling, and compile the existing consumer with the pinned Khronos SDK. No runtime policy, timer behavior or public API change is needed.
