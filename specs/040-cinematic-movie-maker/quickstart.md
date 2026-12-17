# Verification Fixture

Create an eight-second 3D scene with two perspective cameras, a lit foreground mesh and a contrasting visible beacon. Use the 3D game preset in the project's runtime plugins. Key the approach camera at zero and four seconds. Cut to the other camera and play a sound at four seconds. Hide the beacon at six seconds and show it at seven seconds. Scrub to verify framing, then play from the start to verify the cues. Save and reopen.

Render the draft from Animation. Compare frames 119 and 120 with CLI stills at `3.9666666667` and `4` seconds when the draft uses 30 FPS. Inspect the video and WAV independently for the camera move, cut, visibility changes and sound onset. Verify MP4 and AVI with sound, and a one-second 4K/180 PNG/WAV segment. Probe dimensions, FPS, frames, codecs and duration. Exercise missing encoder, collision, cancellation and repeated export. Repeat the normal workflow through CLI or MCP and keep rendered evidence for each target host.
