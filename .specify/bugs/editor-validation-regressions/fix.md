# Restore file Inspector and immersive Build and Run

The right sidebar keys the contextual Inspector by whether it is showing a
scene. Switching between scene and file remounts the contextual panel while
edits within the same mode retain its identity.

The Apple device build predicate gives an installed in-process AdaScript
launcher precedence. The shared Build and Run commands therefore use the
immersive workspace's build path when it supplies that launcher.

Menu and navigation handlers capture the current editor model through a
weak reference to an immutable local binding.
