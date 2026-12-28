# Audio

AdaEngine plays WAV, MP3, FLAC and Ogg Vorbis files through `AudioResource`. The design of the sound and asset tooling is in
ADR-0026.

## Playing a sound from a scene

`AudioSource` is a serializable component, so scenes, the Studio inspector and scripts all use the same data:

| Field | Meaning |
| --- | --- |
| `source` | `@res://` path to a WAV, MP3, FLAC or Ogg Vorbis file. |
| `volume` | Linear gain, 0 to 1. |
| `spatializationEnabled` | Apply distance attenuation and listener-relative stereo panning. Defaults to `true`. |
| `bus` | Stable project mixer bus identifier. The default route is Master. |
| `pitchScale` | Playback pitch and speed multiplier. The default is `1`. |
| `pitchVariation` | Random deviation in percent, selected once per play. The default is `0`. |
| `loops` | Repeat the sound until stopped. |
| `autoplay` | Play once as soon as the sound has loaded. |
| `play` | Request: start or restart the sound. The engine clears it. |
| `stop` | Request: stop the sound. The engine clears it. |

```swift
app.spawn("Jump sound") {
    AudioSource(source: "@res://Audio/jump.wav")
    Transform()
}
```

`AudioSourceSystem` (installed by `AudioPlugin`) loads the file, plays it from the entity's position and applies
`volume` and `loops` every update. A file that cannot be loaded sets `AudioSourceState.error` instead of
failing the game. Removing the component stops the sound.

A script plays an effect by setting `play`:

```ada
@query(AudioSource, with: JumpSound)
var jumps;

func update() {
    for (var entity in jumps) { entity.audioSource.play = true; }
}
```

Sound is spatial by default, including in older scenes that omit `spatializationEnabled`. The usual listener is
the active camera. Moving away from the listener lowers the source's volume. Moving to either side or turning
the listener changes the left/right balance on stereo outputs.

Set `spatializationEnabled: false` in scene data, Swift, or AdaScript for music or interface sounds. The track
keeps its original channel balance and plays at the configured gain regardless of camera movement. You can change `entity.audioSource.spatializationEnabled`
in an AdaScript system with write access to `AudioSource`. The change applies while playback continues.

```swift
app.spawn("Music") {
    AudioSource(source: "@res://Audio/music.ogg", loops: true, autoplay: true, spatializationEnabled: false)
}
```

A second `play` restarts the same sound. Use one `AudioSource` entity per sound that may overlap itself. Use an Ogg
Vorbis encoder for `.ogg` project assets. An Ogg container can carry other codecs, such as Opus, which AdaAudio does
not decode.

For a scene exported from a portable AdaScript project, keep the audio file under the project's asset directory.
The packager includes it with the scene and the browser plays it through the same AdaAudio mixer after a pointer
or keyboard gesture unlocks audio. For a hand-authored Web Player manifest, list scene sound files in `files`. The
manifest's `assets` entries of kind `audio` are for the separate browser music action.

Swift callers can also use `Entity.playAudio(_:)` and `AudioPlaybackController`. Spatial playback on an entity
starts in the `updateAudio` phase after camera and transform updates. Include that phase in a custom
main scheduler order to update positional sounds and the mixer.

For more examples, see <doc:AudioPlayback>.

## Route sounds and expose volume settings

Use the [Studio Audio Mixer](doc:StudioAudioMixer) to create the project mixer at
`@res://Audio/ProjectMixer.adamix`. Put menu sounds on `ui`, footsteps on `sfx`,
and background audio on `music`. Use stable identifiers from the project mixer
when assigning `AudioSource.bus` or calling `AudioPlaybackController.setBus(_:)`.
`AudioServer.setBusVolume(_:for:)` applies a linear player volume in `0...1` without
changing the authored snapshot gain. `AudioServer.applyMixerSnapshot(_:duration:)`
applies saved bus settings by identifier over a duration in seconds.

## Generated sounds

Studio's agent can synthesize WAV files from an AdaScript program (`editor.audio.generate`) and measure any WAV
(`editor.audio.inspect`). The same synthesizer and analyzer are available in Swift as `SoundSynth`,
`WAVWriter`, `WAVReader` and `AudioAnalyzer` in `AdaAssets`:

```swift
var spec = SoundSpec()
var blip = SoundVoice(wave: .square, frequency: 260, duration: 0.16)
blip.endFrequency = 620
blip.decay = 0.12
blip.sustain = 0
spec.voices = [blip]
let wav = try WAVWriter().encode(SoundSynth.render(spec))
let report = AudioAnalyzer.analyze(try WAVReader().decode(wav))   // peak, loudness, pitch, silence
```
