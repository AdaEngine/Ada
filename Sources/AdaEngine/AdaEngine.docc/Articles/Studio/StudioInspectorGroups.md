# Inspector groups and scene hierarchy

On desktop, **Settings > General > Appearance > Tree size** adjusts the icon,
label, and row sizes in the scene hierarchy and Project Navigator. Use
**Larger sidebar icons** to adjust the two tool strips independently.

## Open and edit component cards

Select an object in the scene hierarchy. Each editable component has its own
card under **Components** in the desktop Inspector. Select a header to open or
close its properties. You can also focus a header with the keyboard and press
Enter.

For example, open **Transform**, then edit **Position** to move the object. Add
a **UI Component** to see a purple header alongside the blue Transform header.
Camera headers use green and physics headers use amber. The component name and
disclosure icon remain visible when a card is closed or the panel gets narrower.

A removable component has a trash button in its header. Hover over the button
to see its action. Use the editor's undo command to recover a removed
component.

In **Transform**, select an axis field under **Position**, **Rotation**, or
**Scale** to type a value. Press Enter to apply it. Drag horizontally on a
field to adjust the value while watching the scene, then release to apply the
edit. The X, Y, Z and W badges identify the axes. Rotation shows the four
quaternion components.

Drag the Inspector divider to resize the panel. Axes wrap onto additional
rows as the panel narrows. You can continue typing in the same field during
the resize. During Play, a selected live object's Transform shows its
current values for inspection.

## Group exported fields

Export groups are explicit authoring metadata. Field-name prefixes and nested
serialization paths do not automatically create inspector sections.

AdaScript components, resources and scriptable objects can declare a section:

```ada
@export(group: "Auto Exposure") var minimumEV = -4.0;
@export(group: "Auto Exposure") var maximumEV = 2.0;
@export(group: "Camera/Auto Exposure") var speedUp = 0.5;
```

Swift components use the same path on the existing property wrapper:

```swift
@Component
struct CameraSettings: Codable, Sendable {
    @Export(group: "Camera/Auto Exposure") var minimumEV: Float = -4
    @Export(group: "Camera/Auto Exposure") var maximumEV: Float = 2
}
```

Paths have one to four nonempty names separated by `/`. Deeper paths and empty
names are diagnosed by the component macro or AdaScript schema parser.
Inspector groups collapse independently and keep their first declaration order.
Each header has a subtle tint derived from a stable hash of its component or
scriptable-object ID and full group path. Colors survive restarts, folding and
language changes; the field text keeps the theme's normal contrast.
Saved field names, payload structure and runtime bindings stay the same. Exported
custom structs are not implicitly expanded by this feature.

Native editor descriptors set `EditorComponentField.groupPath` explicitly.
Environment 3D uses authored sections for Auto Exposure, Bloom, Depth of Field,
Skybox/Starfield and other related settings.

## Find objects by their components

Use the search field in the native scene hierarchy to look for part of an
object name or a component type. For example, type **sprite** to find an
object called **Flags** with a Sprite component. When a component accounts
for the match, its name appears on the row. Select **Flags** to open its
Inspector.

Open **Components** beside the search field to browse the types in the
current scene. Choose **Sprite** to show objects with that specific type.
Use the field in the picker to narrow the list, or use the arrow keys and
Enter to select. Escape closes the picker. The regular search stays
available for narrowing the results further.

To find decals, type **decal** or choose **Decals**. Select the owner of the
decals, such as **South Wall**, and open the Decals section in its Inspector.
Hierarchy search uses components attached to objects in the scene document,
including disabled objects. Individual decals appear in the Inspector.

Matching objects appear with their ancestors, even when the branches were
collapsed. Clear the component selection and the search text independently.
Clearing both restores the saved expansion state.

Use the folder button or **Add Group** in the hierarchy background context menu
to create an empty parent. **Add Child Group** creates one inside the selected
entity. Rename groups to describe their purpose and drag related entities onto
them. These are ordinary parent entities with the usual transform inheritance,
save and undo behavior; check inherited transforms when moving existing objects.

Drag the divider between the hierarchy and viewport to change its width. The
width is remembered on this computer and constrained to leave viewport space.
