# Scene Play discards project input actions

- **Result**: in-contract

## Reproduction

On Windows Release at 12dcae3b7, launch Atrio.ascn with Scene Play and select Input. After clicking the game image, the 2 key and left-button drag leave the camera in its original position. The viewport event trace records the raw mouse input. Opening the same project in Window mode makes both camera controls respond.

## Cause

The scene viewport queues InputPlugin with an empty action map. Its later attempt to load project bindings checks for the Input resource before AppWorlds.build runs plugin setup. No Input resource exists at that point. The separate player supplies the project action map directly to InputPlugin when it registers the plugin.

## Remediation and scope

Load the current project action map before configuring the play world and pass the map to InputPlugin. Use the already resolved Scene Play runtime map when project metadata is absent. Keep the edit viewport map empty. Test the production play-world entry point with real project metadata and with the runtime fallback. Inject keyboard and mouse events through the runtime input scheduler.

The production scope is EditorSceneViewportView.swift. Regression coverage extends EditorScenePlayNavigationTests.swift. The Playtest guide already documents Input for Scene Play and will clarify that both launch modes use project bindings.
