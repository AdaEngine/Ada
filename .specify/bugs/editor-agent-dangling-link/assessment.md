# Agent file result opens the workspace for a dangling symbolic link

- **Result**: in-contract

On macOS, resolving a symbolic link whose target does not exist can return the original path. The file result is then listed as a non-folder project item and the workspace appears even though no project file could be opened. Existing project containment tests cover the dangling external link and missing files.

Require an existing file after canonical containment checking, and treat unresolved symbolic links as unavailable in the file-result path.
