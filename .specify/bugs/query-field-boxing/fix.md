# Scalar query property access

- **Slug** — `query-field-boxing`
- **Fixed** — 2026-12-30
- **Assessment** — [Reproduction and scope](assessment.md)
- **Status** — applied

## Summary

Pass the borrowed receiver and VM value through synchronous, opt-in property callbacks. Resolve component access and field permissions on each operation. Preserve the normal delegate, conversion and error paths for other values. The instrumentation counts Swift wrappers only in debug builds.

## Changes

| File | Change |
| --- | --- |
| `Sources/AdaScripting/AnnotatedGravityQueryView.swift` | Modified |
| `Sources/AdaScripting/AnnotatedGravityScriptSupport.swift` | Modified |
| `Sources/gravity-lang/binding/GravitySwift/GSValue.swift` | Modified |
| `Sources/gravity-lang/binding/GravitySwift/GravityVirtualMachine.swift` | Modified |
| `Sources/gravity-lang/binding/GravitySwift/GravityVirtualMachine+Bridge.swift` | Modified |
| `Tests/AdaScriptingTests/AnnotatedGravityScriptPluginTests.swift` | Regression test |

## Tests and local verification

`scalarQueryWrapperCount` reproduced the original issue and passed after the fix. See [verification](test.md) for the observation and the host.

## Scope and user documentation

Changing the dynamic cursor alone had no repeatable benefit. The fix leaves that code and the embedded C runtime intact. The fix preserves the existing scene and scripting contracts. No change to authoring or project settings is required.
