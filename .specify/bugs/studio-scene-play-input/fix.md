# Initialize Scene Play input with the project action map

Scene Play reads the project metadata before registering the input plugin and passes the saved action map as the plugin's initial configuration. If the metadata is absent, Scene Play uses the action map already resolved with the runtime. The editing viewport keeps its existing empty map, and native player startup keeps its existing configuration.

The regression exercises the Scene Play world builder and input scheduler with keyboard and mouse events. It covers saved metadata taking precedence over an older runtime map and a scene using the resolved map when no metadata is present.

The user guide describes the shared project bindings in both Play modes. The bundled offline catalog was regenerated from DocC, including the previously missing editor scrolling note from main.
