# Data Model

- Sequence record: schema version, stable ID, name, scene reference, duration, ordered camera poses, cuts and timed cues. Use scene entity IDs for binding. Validate times, transforms, referenced assets and conflicting keys before render.
- Project profile: resolution, frame rate, output format, quality, audio and output directory for Draft and Final.
- Job: validated, copied sequence and profile, exclusive take path, stage, planned and saved frames, completion and output metadata. UI and automation read the same state. Keep valid intermediate frames after cancellation or encoding failure.
