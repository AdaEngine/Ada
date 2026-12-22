# Fix — Studio runtime and AdaScript draft checks

Normalize the source directory and each enumerated path before comparing
components and constructing a source-relative path. Keep the existing
project inclusion, symlink rejection and checked project URL before loading
the source contents.

Select the portable in-process destination in the two tests that inspect
an in-process test window manager. Keep their window creation, scene
presentation and close assertions.
