# AdaUI Textured Menu

`Menu.ui` is a UI document fixture for testing AdaUI resource loading.
The textures come from Kenney UI Pack 2.0. The original CC0 license is in `License.txt`.

## Run on macOS

The interactive Swift example is in AdaExamples.

## UI Designer

Open `Menu.ui` from a project that includes this folder, with the PNGs alongside the file.
The Image control supports `capTop`, `capLeading`, `capBottom`, and `capTrailing`.
Add the `textureButtonStyle` modifier to the Button and supply relative texture paths for
`normal`, `highlighted`, `pressed`, and `disabled` along with the four `cap*` fields.
Edit the paths in the text fields. A graphical slicing tool is still unavailable.
Rebuild AdaEditor after changing the libraries.

## Swift

```swift
let skin = TextureButtonStyle(
    normal: normalImage,
    highlighted: hoverImage,
    pressed: pressedImage,
    disabled: disabledImage,
    capInsets: .init(8)
)
Button(action: startGame) {
    Text("New Game").frame(width: 240, height: 48)
}
.buttonStyle(skin)
```

For panels, use `panelImage.resizable(capInsets: .init(8))`.
Specify insets in source pixels that correspond to layout units.
For Double assets, increase the insets according to the required scale.
Insets that exceed the source dimensions are clamped to preserve the center pixel.
The Swift API clamps negative values to zero. Invalid values in `.ui` produce diagnostics.
If the destination is smaller than the sum of the insets, the edges shrink proportionally.
Unspecified state textures fall back to normal. The focused state uses highlighted.
