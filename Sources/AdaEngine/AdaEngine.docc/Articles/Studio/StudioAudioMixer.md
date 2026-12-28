# Mix game audio in Ada Studio

Open **Tools > Audio Mixer** on desktop and choose **Create project mixer**.
Studio creates Master and three starting buses called Music, SFX and UI. In a scene,
select an entity with an **Audio Source** and set its **Output bus** in the Inspector.
Music can use **Play on start** and **Loop**. Assign a short footstep to SFX and a menu
sound to UI, then trigger each from the scene as shown in <doc:EngineAudio>.

## Balance and audition

Start Play. Lower Music by 6 dB while triggering the footstep. Master still includes
both signals, and the SFX fader and meter reflect their own channel. Use **M** to mute
a bus and **S** to audition a bus and its descendants. Click **S** again to return to
the full mix. Solo is temporary. Groups, gain and filters are stored with the project.

Select the footstep entity and leave **Pitch** at `1`. Set **Pitch variation (%)** to
`5`. Each new play chooses a pitch and playback speed between about `0.95×` and `1.05×`.
For existing scenes, unassigned sources play through Master at their original pitch.

## Save an underwater mix

Capture a snapshot called **Normal** with the SFX filter off. On SFX, enable
**Low-pass filter**, set it to `1200 Hz` and capture another snapshot called
**Underwater**. During Play, choose either snapshot and set the transition duration.
Apply the snapshot while replaying the footstep and UI cue. Only SFX has the cutoff
change. The game can use the same snapshot with <doc:EngineAudio>.

If you remove a bus, select a **Replacement bus** first. Sources using the removed
route retain their settings and resolve to the replacement at playback. Studio saves
the mixer in `Assets/Audio/ProjectMixer.adamix`. Save the scene to keep changes made
to its Audio Source components.

## Let the agent configure the mix

Connect an ACP agent with **Editor MCP** enabled for the project. In Agent Chat,
ask the connected agent to route named entities to a bus, change pitch or gain, or
apply a snapshot during Play. The agent reports the project settings and live levels
when audio is available. You can also ask it to configure the shader and terrain in
the same project. See <doc:StudioAgentCatalog>.
