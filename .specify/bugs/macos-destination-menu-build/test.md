# Destination menu build verification

- **Result**: verified

The baseline macOS arm64 Release archive of `AdaEditor-Standalone` failed with `invalid redeclaration of 'chrome'` in `EditorAppleDestinationMenu.swift`.

After removing the duplicate, the same Release archive invocation on Xcode 26.6 compiled and linked the AdaEditor executable. The destination model tests remain part of the contributor run and are selected for this path in hosted CI.
