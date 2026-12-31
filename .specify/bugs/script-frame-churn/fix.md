# Avoid rebuilding the scene for a moving HUD element

Numeric changes to script fields used by the built-in frame and offset modifiers previously invalidated the entire observed scene. In a running Player this reconstruction competed with the fixed-step simulation for the main actor. Its time also appeared in the async physics system span. A counter around the native step ruled out expensive collision processing for this particular scene.

Keep an unobserved scalar snapshot for initial input validation and observe the current number at the mounted geometry view. Finite changes within the same scalar type update the public revision. Other readers still observe the slot value. Binding replacement, errors and type changes retain whole-scene invalidation. Identify built-ins on their descriptors so adding native views to a catalog preserves the behavior and custom modifiers with matching names keep their own implementations.

Script property callbacks also wrapped C values through the generic Swift object conversion path and looked up a weak registry entry under a lock. Pass the already typed values to GSValue and read the VM context installed on the delegate for the duration of synchronous property callbacks. Retain the registry fallback when the context is missing. The component query, access checks and script execution frequency are unchanged.

## User documentation

These are internal changes under the current API. No new setting, action, authoring step, binding syntax, platform requirement or intended visual change. Existing user guides still apply. The private stored flag on a public Swift descriptor requires a consistent rebuild of binary clients.
