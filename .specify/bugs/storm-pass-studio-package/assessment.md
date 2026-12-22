# Storm Pass cannot resolve AdaEngine after Studio opens the project

- **Result**: in-contract

Studio recognizes the Swift package but adds a remote AdaEngine requirement alongside the checkout and injects another product into the player. SwiftPM rejects the remote revision because it requires the local gravity-lang package. The deprecated named URL warning is secondary. A local open on Windows reproduced the changed manifest. The screenshot confirms the resolution failure.

PackageManifestEditor reads the last component of an unnamed dependency path. The showcase's relative parent reference does not identify AdaEngine. Studio also converts literal local engine paths to portable URLs to repair machine-specific snapshots. Keep the project's intentionally relative checkout as a named dependency with a package-root variable and explicitly declare the executable product. Verify that Studio's production manifest editor leaves the real manifest unchanged on two opens, SwiftPM resolves the local checkout and the showcase builds. Preserve Studio's repair of leaked absolute paths.
