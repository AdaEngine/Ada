# Fix — sparse screen probe flicker

A lone contributing screen probe supplies both ends of a temporal clamp. Its jitter then moves the whole clamp and defeats accumulation. With no fallback at all a drawn surface also reverted to full sky for that frame.

Only clamp to a range supplied by distinct probes. Edge tiles repeated by clamping have the same index, while genuinely independent probes can legitimately have the same light. For fewer samples use the existing fallback blend. Reproject even when no probes reach a drawn pixel, retaining validity only if a previous lit sample matches both depth and normal. The contribution then fades toward the default instead of switching in one step. Camera cuts still invalidate the history.

This restores still-camera stability within the dynamic GI contract. No public controls, serialized data, resource formats or workflow changed. No user guide change is needed.
