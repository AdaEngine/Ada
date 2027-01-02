# AdaScript compiler and runtime

Source: https://github.com/AdaEngine/gravity-lang
Revision: `26f80cc250d478b16dbbd21a3a517a669d13f616`
License: MIT (`LICENSE`)

This directory contains the pinned `src`, `binding` and `tools` trees, the upstream README,
license, Makefile and CMake entry point. The SwiftPM manifest exposes the runtime/compiler
libraries and macro. Upstream examples, development tools and test projects are omitted.
The native module ABI remains version 3.

The subset manifest accepts SwiftSyntax 602 and 603 so its macros can share the
compiler support selected by AdaEngine and the pinned Swan dependency.

Local Swift binding fixes:

- `GravityQueryProgram.swift` and `GravityVirtualMachine.swift` let an unrestricted
  host opt into the compiled query loop callback. The VM retains the normal iterator
  as a fallback. The host resolves fields using the prepared query for this world.
  They also pass iterator tokens and row IDs without allocating argument arrays
  for calls that resolved to the original registered descriptors.
- `OptionalMethodArguments.swift` lets a bridged method receive up to two
  optional values. Omitted arguments are nil so calls with no arguments can
  share the same exported name as their filtered form.
- `GSValue.swift`: copy Swift strings with the C VM's allocator and count UTF-8 bytes.
- `GravityCompiler.swift`: pass the source's UTF-8 byte count to the C compiler.
- `GravityVirtualMachine+Bridge.swift`: imported files also report UTF-8 bytes.
- `GravityVirtualMachine.swift`: global symbol lookups use UTF-8 key length.
- `NativeModule.swift`: validate string/list lengths with a failable `UInt32`
  conversion. Converting `UInt32.max` to `Int` traps on 32-bit WASM, including
  ordinary host getters returning vectors, parameter names and parameter IDs.

Byte counts matter for both non-ASCII text and CRLF: Swift counts a CRLF pair as
one Character, while the C lexer consumes two bytes. The previous count truncated
Windows source files and Cyrillic text.

Local CMake build settings require C11 for the VM's atomic GC callbacks and
enable `/experimental:c11atomics` when compiling with MSVC.

The local compiler recognizes bounded arithmetic stores on an annotated query
using the checked AST in `src/compiler/gravity_query.c`. The interpreter uses the
previously reserved third opcode slot for `TRYQUERY`. Existing bytecode keeps its
opcode numbers. A VM predating this patch cannot execute new bytecode containing
that opcode. Recompile scripts with the runtime's compiler. Generated native code
uses the optional query operation in `gravity_aot_objects.h` with the original
host callback layout. Old modules keep using their emitted iterator. When updating
the vendored sources or using a development checkout, include the matching
compiler, bindings and runtime headers.

`ADAENGINE_GRAVITY_PACKAGE_PATH` still selects an external development checkout.
Changes here must preserve the pinned ABI and be verified through the real AdaScript
VM, AOT fixtures and engine integration tests.
