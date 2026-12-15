# Technical decisions

- The vendored miniaudio header already contains an stb_vorbis backend for both memory and file decoders. Enable it through the wrapper translation units with upstream decoder declarations before miniaudio and the decoder implementation afterward. Pin the source and preserve its license. [Upstream decoder](https://github.com/nothings/stb/blob/master/stb_vorbis.c)
- Keep the resource manager for existing file formats and validate Ogg file and asset bytes with the same page boundary, checksum, and end-of-stream checks. The built-in decoder handles Vorbis frames and gives every copy an independent cursor.
- Run audio poses, source starts, and the browser PCM pump in the audio phase after post-update transforms and camera movement. Use atomic listener direction and up vectors so the native mixer can track rotation without an unsynchronized read. Preserve active listener selection.
- Retain non-spatial behavior for global playback and explicitly opt out at affected entity-bound call sites that have fixed music or interface playback.
