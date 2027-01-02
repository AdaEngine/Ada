# Validate the standalone package

1. Build the v1 and v2 reference packages using `Tools/NativeExtensions/build_examples.py` in an x64 MSVC developer shell.
2. Build the 1.0 ZIP and run the fixture suite from [AdaEngine/Steamworks](https://github.com/AdaEngine/Steamworks) using the AdaEngine ABI v2 header.
3. In Windows Studio, install the ZIP, open **Configureâ€¦**, enter the game App ID and select the SDK folder. Review both DLLs and enable the package.
4. Run the provided AdaScript example in Window Play and a relocated export. The fixture confirms the test flow without Steam. Use an authorized title and published achievement for the public release acceptance test.
