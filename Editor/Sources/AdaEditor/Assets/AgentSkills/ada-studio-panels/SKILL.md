---
name: ada-studio-panels
description: Create an Ada Studio panel, dock, workspace tab or Plugins command with AdaScript @tool, a Designer .ui form, bindings, actions, reload and document Undo. Use for editor tools owned by a project or plugin.
---

# Build a standalone Studio panel

Read [Level Helper](https://github.com/AdaEngine/Ada/tree/main/Editor/Documentation/Examples/StudioTools/LevelHelper) under `Editor/Documentation/Examples/StudioTools/`. Put the following two files together under `Tools/SceneCount/` in a project. Pick a unique tool ID. Studio excludes this directory from the game.

## SceneCount.ada

```adascript
@tool(id: "sample.scene-count", name: "Scene Count", version: "1.0.0", api: 1,
      platforms: ["windows", "linux", "macos"], permissions: ["editor.documents.read"],
      placement: "panel.right", icon: "search")
class SceneCount {
    @export var total = "Open a scene";
    func activate(editor) {
        editor.addPanel(id: "count", title: "Scene Count", location: "right", ui: "Panel.ui");
    }
    func refresh(editor) { total = "Entities " + editor.entityCount; }
}
```

## Panel.ui

```yaml
format: ada.ui
schemaVersion: 1
inputs:
  - {name: total, type: string, defaultValue: Open a scene}
actions:
  - {name: refresh}
root:
  id: count
  type: VStack
  children:
    - {id: total, type: Text, arguments: {text: {binding: total}}}
    - {id: button, type: Button, arguments: {title: {value: Refresh}}, actions: {action: refresh}}
```

Match exported scalar names and types to Designer inputs. Keep each action a synchronous instance method taking `editor`. Studio copies input changes in before the action and exported values out after it. Use Designer for layout, the running panel for behavior. Keep the form usable at narrow widths and include an accessible label for each field.

Choose `panel.left`, `panel.right`, `workspace` or `menuBar` in the tool's `placement`. To open a specific registered panel set `panelID`. Use `context: "asset.model3D"` only for actions that require the current model.

## Verify the interaction

Open a scene, enable in **Project Settings → Studio Tools**, click **Refresh** and compare the count with the scene. Edit the label, reload and check the new label. Revoke access and ensure the panel closes.

For a scene edit request `editor.documents.write` and stage `editor.createEntity(name, x, y)` calls in one action as in Level Helper. Undo should reverse the batch. Script fields and external file writes have no scene Undo. If the panel needs OS resources, use the API 5 package layout from `ada-studio-system-plugins` and handle completion in `onSystemEvent`. Keep game UI and chat cards separate from editor panel registration.
