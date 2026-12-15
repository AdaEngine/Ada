# Verify gameplay audio

1. Place an Ogg Vorbis effect under `@res://Audio`. Play it on each side of the game listener and rotate the listener.
2. Start a looping second source with `spatializationEnabled: false`. Move the camera, toggle spatialization during playback and reload the scene.
3. Export that project for Web Player. Verify the Ogg asset is packaged and start playback with a browser gesture. Confirm PCM reaches the browser output.
4. Use the documented Swift and AdaScript examples, then run the owning validation suites.
