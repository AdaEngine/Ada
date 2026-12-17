# Desktop Player Contract

The player toolbar has one single-selection Input / 2D / 3D group. The open Stats panel is a separate input surface above the game. An active selection is available to the Studio Inspector and remains selected when its marker is hidden. Native size options and full-screen controls appear in the separate window. Refer to [the specification](../spec.md) for precise behavior and [the approved visual](../proposal.png) for layout and states.

Windows retains the existing privately framed selection message containing a read-only snapshot or null. The child owns Stats and local playback commands. The parent correlates Inspector updates by the existing session and ignores obsolete messages.
