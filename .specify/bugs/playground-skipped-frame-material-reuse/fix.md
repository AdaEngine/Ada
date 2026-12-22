# Retain immutable material buffers through short extraction gaps

## Changes

`PBR3DUniforms.beginFrame` now evicts a value-keyed buffer after `max(2, maxFramesInFlight)` unused extraction frames. The material identity cache still releases owners after one unused extraction. A draw must still write the material in its current extraction before it can retrieve a buffer. Material edits continue to use separate buffers when the value changes.

## Validation

The focused Swift Testing run recompiles the two affected sources with their original module identities and flags against the WSL AdaEngine build, then links the two replacement objects into the test executable. The new buffer identity assertion failed before the production change. All five material upload tests passed after it, including owner release and preservation of in-flight buffers during edits. The standard Windows SwiftPM run encountered missing generated module maps on its first attempt and a compiler `fatalError` on retry.
