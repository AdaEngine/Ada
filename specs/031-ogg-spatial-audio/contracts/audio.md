# Runtime contracts

- Ogg Vorbis uses the same asset paths, failure reporting and playback methods as existing audio.
- Legacy scene payloads default to spatial playback. Explicit false survives editor decode and runtime serialization.
- Entity-bound playback uses current world positions and listener orientation on start and during updates. Global playback retains its intentionally non-spatial mode.
- Changing one source's setting during playback preserves playhead, looping and gain and leaves all other instances independent.
