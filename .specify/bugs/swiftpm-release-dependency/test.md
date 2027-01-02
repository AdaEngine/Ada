# SwiftPM Release Dependency Verification

- **Result**: verified

On Windows with Swift 6.3.1, the isolated Git-backed consumer reproduced the Gravity resolver error against the v1.2.0 commit. Removing only its local Gravity declaration in a fixture exposed the same error for StudioCore. After the patch, the resolver test passed in both Green and Refactor. The Git mirror supplies the candidate source without publishing it.

The synthetic consumer compiled the full AdaEngine dependency graph and linked `Starter.exe` with MSVC 14.44. A second project generated with the production `EditorProjectTemplateSourceFactory` linked from its Swift entry point and AdaScript starter. The second build checked the template's SwiftPM resource bundle and generated AdaScript plugin with a test asset. It reused only the dependency and build caches from the first test.

A separate cold build used a new project from the same Studio template and a new SwiftPM build directory. The source-control mirror contained the exact v1.2.0 release with the corrected manifest applied. The build compiled the engine and script plugin from source, copied the assets, and linked `Starter.exe` in 722.87 seconds.

The Linux launcher test ran in WSL and confirmed that neither local package-path override is automatically exported into an installed Studio session. All vendored Gravity C sources included in the library passed Linux syntax checking with C17 and `_DEFAULT_SOURCE`. A Windows launcher fixture verified restoration of an explicit caller override after a build failure. SwiftPM manifest dumps verified the bundled and explicitly overridden Gravity product links.

These tests verify the generated Git-branch requirement. The released tag has its original manifest. A semantic-version requirement also requires a version-compatible graph for the engine's other revision-pinned dependencies.
