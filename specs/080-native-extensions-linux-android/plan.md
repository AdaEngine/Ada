# Native extension platform implementation plan

## Technical context

Extend the existing package and C ABI without changing plugin namespace or callback semantics. A target identifier controls payload paths, portable inventory, local dependency selection and approval. Use the existing Windows PE validation and add a platform-independent bounded ELF validator. Share the library callback table across the Win32 and POSIX loaders.

## Delivery

- Keep the existing Windows ZIP format and Windows loader. Add explicit Linux x64 and Android arm64 targets to the packer and Studio.
- Reuse the desktop child process protocol for Linux. Stage a Linux player bundle from the existing standalone layout.
- Use the existing Android interpreter export for enabled extensions. Stage approved ELF libraries through the APK builder and load them from the installed application library directory.
- Extend the existing Native Extensions review controls to show the selected target. Update the DocC article, offline catalog, author guide and fixture.
- Use targeted packer, ELF, package and platform tests. Independently review runtime and editor boundaries before publication.
