# Sprite smoke
Run python ada_tool.py import-canvas Examples/CanvasShaders/sprite_outline.gdshader outline.canvasmaterial and repeat with tint.gdshader. Load the output in the Swift sprite harness, set width to 2, test inside mode, flip and compare adjacent opaque atlas frames. Repeat for both batching modes.

Use swift run CanvasDemo with the packaged artifacts. Set ADA_CANVAS_FIXTURES to the absolute output directory and ADAENGINE_SAGA_WINDOWLESS to 1 for swift test --filter importedCanvasPixels.
