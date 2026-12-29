# Use a portable home directory for native extension approvals

- **Status** applied

Use `NSHomeDirectory()` to form a directory URL when both `LOCALAPPDATA` and the user Application Support directory are unavailable. Studio already uses this Foundation API in shared host tools. Directory precedence, project canonicalization, approval keys and file access checks follow the existing code path.

The regression is a compiler availability error. The hosted iPad failure is the baseline evidence, and the simulator build checks the fixed production target. A behavioral Red test would require compiling the unavailable API. The existing native extension installation suite is available on x86-64 Linux and Windows when its fixture packages are supplied.

The contributor quality job runs the existing project settings test for changes to this file. That test opens the Native Extensions settings page on macOS. The existing Shader Graph Apple job covers the iPadOS build and launch.

Apply the formatting required by SwiftLint to the rest of the touched file.

The iPad validation launches Studio, opens the existing ShaderGraphSmoke project through its document URL, and waits for SAGA to create the scene’s shader graph pipeline. The fixture verifies the rendered project after Studio opens successfully.

Build the payload staging helper and exported module paths on Windows and Linux, where desktop export and Window Play call them. Android continues to use its existing `stageAndroid` method.
