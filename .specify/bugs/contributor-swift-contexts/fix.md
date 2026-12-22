# Fix — missing Swift build contexts in contributor validation

The macOS contribution build and test commands activate the optional host
targets when either source directory changes. SwiftPM then compiles their
sources in the same native graph used for the other analysis inputs.
The flag does not enable the browser renderer or expose an additional
plugin product. X11 is still only used by the Linux build.
