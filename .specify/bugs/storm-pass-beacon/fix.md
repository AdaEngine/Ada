# Bug Fix: Storm Pass beacon direction

- **Slug**: storm-pass-beacon
- **Assessment**: ./assessment.md
- **Status**: applied

StormShader projects the emitter through the same chassis transform as the visible housing and reflection. Reject the centre behind the near plane and rays looking away. Keep the existing falloff and fade behind foreground depth.
