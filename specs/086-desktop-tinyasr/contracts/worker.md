# Speech worker protocol 1

A signed native archive declares capability `speech.transcribe` under Studio extension protocol 4. The worker runs in its installed directory. Its sole argument selects en, ru or uk.

Both pipes use an unsigned 32-bit little-endian byte count followed by that many bytes. The worker first sends a framed `{"ready":1}`. Audio frames contain at most 4,096 mono Float32 little-endian samples at 16 kHz, finite and in the interval [-1, 1]. A zero byte count requests finalization. Each request receives one UTF-8 JSON event array of at most 262,144 bytes. Commit appends confirmed words, partial replaces the provisional tail, replace supplies the entire correction, and eou marks a pause. A clean process exit is required after the last reply.

Unexpected EOF, a ten-second transaction timeout, malformed data or nonzero exit is failure. Cancel terminates the worker and discards results. No project paths, credentials, network requests or audio files are part of this protocol.
