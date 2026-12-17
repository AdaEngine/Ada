# Movie Maker in Ada Studio

## Stage and export a cinematic

For a 3D AdaScript scene, enable the 3D Rendering runtime plugin or choose the
3D game preset. Movie rendering uses the project's game runtime settings.

Open a scene in desktop Studio and choose **Animation** in the top toolbar.
Create a sequence under the viewport. Select a camera in the hierarchy and use
**Add Camera Pose** at the start. Move the playhead, reposition the camera with
the scene tools and add another pose. Use **Add Camera Cut** with a second camera
to switch instantly. Select a key in its lane to adjust the timing or pose.
The sequence is saved with the scene and participates in scene undo.

To stage an eight-second take, add poses at two seconds and four seconds. Add a
cut at four seconds. Add an **Animation Clip** cue on the character and a **Sound**
cue on an entity with an `AudioSource`. Use **Preview** for playback or move the
playhead to check camera framing. Scrubbing skips sound, animation and visibility
cues. Use **Scene Keyframes** to return to the ordinary Animator tools.

Open **Project Settings → Movie Maker** to save Draft and Final profiles. The
default Draft is 720p at 30 FPS and the default Final is 4K at 60 FPS. Choose
MP4 (H.264/AAC), AVI (MJPEG/PCM), or PNG with optional WAV, then set resolution,
FPS, quality, audio and a project-relative output folder. Keep PNG and WAV files
if you want the source frames after encoding. MP4 and AVI require `ffmpeg` and
`ffprobe` on the desktop Studio process's `PATH`. Use an FFmpeg build with
libx264 for MP4. [FFmpeg downloads](https://ffmpeg.org/download.html)

Choose a profile in **Animation** and click **Render**. Studio captures the game
cameras at the chosen cadence. It encodes and checks playable files, and offers
**Open Movie** on success. Use **Cancel** to keep completed take frames and
stop the job. A PNG take reveals its folder, including its manifest and any WAV.
For a 4K/180 FPS frame master, choose PNG, 3840 × 2160 and FPS 180. Encoded
formats are subject to the installed encoder's resolution and frame-rate support.
Use the [CLI guide](doc:StudioCLI) for the corresponding automation commands.

## Record a project or scene directly

Open **Movie Maker** from the application menu for the direct recording dialog. Choose
**Project** to record the AdaScript project's startup scene and systems, or
**Current Scene** to record the active scene through the editor's Scene Play path.
Swift projects can record Scene Play; the Project option does not launch or capture
an external Swift executable.

Set FPS, width, height, duration in seconds, the `.png` output path, and whether to
include game audio. Resolution shortcuts select 720p, 1080p or 4K; custom dimensions
remain editable. Choose an integer FPS from 1 to 1000. Fractional durations
round up to a whole frame.

Paths can be absolute or relative to the project folder. **Choose Folder…** opens
the system folder picker and preserves the file name. Settings are saved per
project in `.ada/workspace/movie-maker.json`. They are not game runtime settings
and are not needed by exported games.

**Start Recording** saves open documents, prepares the project's runtime, loads
scene/model assets before frame zero, and runs the engine's fixed-step Movie Maker.
It records the authored game cameras without editor panels or gizmos, including
`UIComponent` overlays. A UI overlay drawn outside the game's render pipeline, such
as an AdaScript `@view` entry, is not included. Asynchronous game code,
network input and random seeds retain the same repeatability requirements as the
[Movie Maker guide](doc:MovieMakerGuide).

The dialog shows saved-frame progress and **Stop Recording**. Closing the settings dialog leaves
the recording running. The ordinary Run controls are disabled during capture;
the ordinary Stop button also finishes the movie. Closing the workspace cancels
the take and preserves completed frames and finalized partial audio.

For `Movies/clip.png`, the output is `clip00000000.png`, subsequent numbered frames,
`clip.wav` when audio is enabled, and `clip.movie.json` with the actual frame count
and completion status. Existing takes are rejected with an explanation; choose a
new name for another take. **Show Movie Files** opens the output folder.

PNG/WAV recording requires no external encoder. To assemble an MP4 at the same FPS:

```sh
ffmpeg -framerate 60 -start_number 0 -i Movies/clip%08d.png -i Movies/clip.wav -c:v libx264 -crf 15 -pix_fmt yuv420p -c:a aac -shortest Movies/clip.mp4
```

The shared controls are localized in English and Russian. Focused tests cover
real project-local persistence, validation, toolbar clicks, mounted text editing,
resolution presets and language changes. GPU integration is opt-in:

```powershell
$env:ADAEDITOR_MOVIE_GPU = "1"
swift test --package-path Editor --filter EditorMovieMakerGPUTests
```

Use the Windows dependency overrides documented in `AGENTS.md` for native Windows
builds and tests. This test uses real project/scene files, the production editor
recording command, the game renderer, and the offline audio mixer.
