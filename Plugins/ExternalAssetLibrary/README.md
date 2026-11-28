# External Asset Library

This Ada Studio plugin adds a project-local gallery for saved Fab and Unity Asset Store listings. The same ZIP targets Windows, macOS, and iPadOS. Use a Studio build with API 3 and support for installing plugin sources under `Sources/`. `Sources/AssetLibrary.ui` declares the workbench view. The AdaScript files under `Sources/` implement storefront URL rules, filters, attachment decisions, and Ada AI search and details. Studio supplies project storage, file pickers, and model previews.

Fab files come from the Fab website or launcher. Unity Asset Store files come through Unity. The gallery accepts self-contained GLB models and optional PNG or JPEG covers.

The [ExternalAssetsPlugin repository](https://github.com/AdaEngine/ExternalAssetsPlugin) is the plugin source. AdaEngine carries a copy for offline Studio integration tests.

Build the Ada Asset Store upload ZIP with Python 3.

```text
python package.py dist/ExternalAssetLibrary.zip
```

In an open Ada Studio project, go to **Project Settings → Studio Tools**, choose **Install Plugin ZIP**, and review and enable the package. On iPad, select the ZIP in Files. Open the gallery from the Studio Tools sidebar and use **Add GLB from Files** to attach a model. Drag or pinch in the preview and select **Import into project** to copy the model into the project's assets. Ada AI access is a separate project setting.

Run the build command from the plugin directory. The ZIP packages the manifest, UI declaration, and both AdaScript sources. Install a newer package the same way and review access again. The project library is preserved when updating or uninstalling the plugin.
