# Play world sounds and music

Use Ogg Vorbis, WAV, MP3 or FLAC audio assets in a scene. An audio source
has independent playback settings even when several sources share one asset.

## Play a sound in the world

Place the clip under the project asset directory and reference it by its
`@res://` path. A source at the left of the active camera is louder in the
left speaker on a stereo output. As it moves farther away, its gain drops.

```swift
app.spawn("Forest birds") {
    AudioSource(source: "@res://Audio/birds.ogg", loops: true, autoplay: true)
    Transform(position: [-6, 0, -3])
}
```

## Keep music independent of the camera

Set `spatializationEnabled` to `false` on music or interface sources. Older
scene data without the field defaults to spatial playback.

```swift
app.spawn("Music") {
    AudioSource(source: "@res://Audio/music.ogg", loops: true, autoplay: true, spatializationEnabled: false)
}
```

An AdaScript system with write access to `AudioSource` can change the setting
on a playing source. That source continues from its current playhead.

```ada
@access(write: [AudioSource])
@system(id: "game.audio-music-mode", scheduler: "update")
class MusicMode {
    @query(AudioSource) var sources;
    func update(context) {
        for (var row in sources) {
            if (row.audioSource.autoplay) {
                row.audioSource.spatializationEnabled = false;
            }
        }
    }
}
```

This example turns off spatial processing for every autoplay source. Select the
music entities in your own game if other autoplay sources need world positioning.

## Play an exported scene in the browser

Use a Vorbis-encoded `.ogg` under the portable project's asset directory.
The Web Player export includes these files. If you author the Web Player
manifest directly, list the sound path in `files` so the scene mixer can
open it. Start the game with a tap, click or key press to enable browser
output. A clip that needs AdaAudio playback must use Vorbis when encoded as Ogg.
