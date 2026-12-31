# Pass a real C++ buffer through AdaScript

Use a desktop x64 build of Studio on Windows or Linux. The adapter links a separate private library. Its sole entry point is `ada_studio_v1`. The host checks the function table against the signed inventory and keeps the original address in a helper process.

## Build a local release

Install a C++17 compiler and Python with `cryptography`. On Windows run in an x64 developer shell with `clang++` and the MSVC linker available. On Linux use `g++` or `clang++`. From this directory run one of these commands with an output path that does not exist.

```powershell
python build.py --key "$HOME/ada-native-buffer.key" --output NativeBuffer.zip
```

```sh
python3 build.py --key "$HOME/ada-native-buffer.key" --output NativeBuffer.zip
```

The builder creates a new local Ed25519 seed on first use. Protect it and keep it outside version control and the project. Subsequent versions of this plugin must use the same publisher. To build independently copy this directory and the public [AdaStudioNative.h](../../../../Sources/CStudioSystem/include/AdaStudioNative.h) header, then pass `--headers <directory-containing-header>`.

Choose **File → Install Extension from File…**. Compare the full publisher fingerprint with the builder output. Only trust code you have reviewed. The helper contains ordinary crashes and timeouts. Its native code can access the operating system as your user. In **Studio Tools** enable Native Buffer for the current project.

## Use the panel

Click **Verify native buffer**. [NativeBuffer.ada](NativeBuffer.ada) allocates eight bytes, writes `00 80 FE FF` at byte 4 and reads them through a four-byte read-only window. [adapter.cpp](adapter.cpp) passes the original pointer back to the verifier, which uses [dependency.cpp](dependency.cpp). The script checks out-of-range writes, view ownership, wrong argument types, double release and expired views. The final status should be **Verified**.

**Keep a buffer** retains a new allocation. **Release buffer** frees it explicitly. Closing the session also cleans up outstanding owners through their declared destructors. After a helper crash discard all old handles. A failed helper cannot promise destructor execution.

To update, change the version in the AdaScript annotation and [build.py](build.py), create a fresh archive and review the new release. Keep private dependencies in the signed file list. Never load a package library directly into Studio.
