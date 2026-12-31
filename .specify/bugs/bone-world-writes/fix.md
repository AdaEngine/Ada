# Avoid intermediate world writes during skeletal playback

TransformSystem used to publish the local matrix as a world transform on every changed bone. The subsequent hierarchy pass visited the changed query three times and enqueued replacements even when the row already had a GlobalTransform.

When both systems are scheduled together, TransformSystem now handles isolated rows. ChildTransformSystem collects affected branches once, propagates from changed ancestors, and publishes one composed matrix per reached entity. Existing components are replaced in place through World, preserving write ticks and the change journal. Structural insertions remain deferred. The scheduler declares the global writes. A task-local reference identifies the actual executing graph, including saved schedulers. A standalone TransformSystem still processes every matching row.

Playback retains the arrays used for presentation, reuses the most recent root lookup across adjacent rows, and uses the sampled local pose directly when solving modifiers in the same step. Explicit modifier re-evaluation still starts from the base pose. Matrix construction scales the rotation basis and writes the translation directly.

## User documentation

These are internal changes under the current API and ordering contracts. There are no new settings, assets, commands, supported targets, authoring steps, or changes to the intended appearance. The same full pose is evaluated each frame. Existing user guides remain applicable.
