# stb_vorbis

`stb_vorbis.c` is the unmodified upstream decoder, pinned to commit
[`21866938dc8288aec83f31bb02e655a0d3847cd7`](https://github.com/nothings/stb/blob/21866938dc8288aec83f31bb02e655a0d3847cd7/stb_vorbis.c).
Its MIT/public-domain dual license is at the end of the source file.

AdaEngine uses miniaudio's built-in adapter in the C and Apple translation units.
The local miniaudio header stores the listener's up vector atomically so camera roll
can update it while the native device is mixing.
