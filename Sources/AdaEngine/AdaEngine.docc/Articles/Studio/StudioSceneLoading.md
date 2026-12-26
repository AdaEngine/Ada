# Large scene loading

## Opening a project

The project window first draws a loading screen. It reports settings, file
indexing, script components, document restoration and workspace preparation.
Blocking filesystem reads and script schema parsing run on the concurrent
executor. The workspace consumes that prepared snapshot, including the restored
document, without repeating the file index or script reads on the UI actor.
Closing or replacing the window cancels preparation and discards stale results.

File indexing reads each entry's directory/link properties once before sorting.
Folders retain natural name ordering, resource-root membership and the existing
generated-directory exclusions. Symbolic directories remain visible without
recursively traversing them. Script component bindings share one reflection
descriptor snapshot per catalog load.

Scene preparation also reports document decoding, resource discovery, distinct
model/skeleton imports and scene object creation. The import stage shows its
completed/total resource count and current file, including authored LOD models.
Stages of unknown length show their current activity. Both loading screens follow
the editor's English/Russian language setting.

Run the focused loading, ownership and localization checks:

```powershell
swift test --package-path Editor --filter EditorProjectLoadingTests
swift test --package-path Editor --skip-build --filter EditorSceneAssetCacheTests
swift test --package-path Editor --skip-build --filter EditorLocalizationTests
```

Measure the actual project index/catalog and the background preparation's UI-actor
heartbeat with `EditorProjectStartupTests`. Set `ADAEDITOR_STARTUP_BENCHMARK` to
the project directory, `ADAEDITOR_STARTUP_BENCHMARK_REPORT` for the index/catalog
JSON, and `ADAEDITOR_STARTUP_RESPONSIVENESS_REPORT` for the background preparation
JSON. These CPU/filesystem measurements complement native window verification.

## Loading the editing viewport

When you open a scene, the editing viewport shows the hierarchy, gizmos and
available geometry while models load. A wireframe shows a known bounding box.
A small cross marks the origin when the size is unknown. These guides disappear
as the models arrive and are never saved.

For example, open a scene with three copies of a tree and one house. If the
tree loads first, all three trees appear while the house is still loading.
A model with additional animation libraries, lightmaps or LODs waits for its
dependencies. A failed import produces a warning and leaves other models visible.

The strip at the bottom of the viewport shows the current phase, progress and
a lock. Wide windows also show the filename. The count measures distinct
resources, so all three trees count once. You can move the camera or switch
tabs during loading. Editing and Play become available after the completed
frame appears, subject to the original document permissions. The usual viewport
status then replaces the strip. Hover over the viewport toolbar icons to see
their actions.

The preview uses the parsed document, including unsaved edits. Closing the
viewport or replacing the document cancels obsolete work. The editor suspends
hosted updates while applying batches and allows rendering between them.

JSON scenes parse component values through Foundation's JSON value parser and
decode the small typed document envelope separately. Studio can decode groups
of entities in a large block-style YAML scene in parallel. Each group uses
the same YAML decoder and the entities retain their file order. Other layouts,
including documents with anchors, use the whole-document path.

The editing world omits physics-body geometry because it has no physics
simulation. The source document and Inspector retain the complete payload.
Play uses the ordinary physics-loading path.

`EditorSceneAssetCache` retains strong asset handles in the preview world. Repeated
references, including nested scenes, reuse one imported model. Reloading authored
scene data reuses unchanged model files and prunes resources absent from the new
scene. Modification date and size changes of a model/skeleton file trigger a fresh
import. An invalid model produces entity warnings without preventing the rest of
the scene from opening. The cache is released with the world.

Model material import shares identical encoded texture contents across model
documents. Cache identity also includes color interpretation, sampler settings
and render device. Materials remain separate mutable objects. The texture index
contains weak references, so it does not retain unused GPU textures. Edited image
contents produce a different key on import.

The native glTF importer validates each complete strided accessor range before
reading through one borrowed byte buffer. Floating-point attributes use unaligned
little-endian loads; normalized integers and sparse overrides retain their
existing conversion rules. Out-of-range offsets fail before pointer access.

These are loading and resource-sharing improvements. Scene zones and individual
texture mip levels are still loaded in full; this does not implement world or
texture streaming.

## Checking a slow scene

Use a copy of the project and keep the same camera and window size throughout.

1. Open a scene from the project tree. Record when you can first identify
   an object in the viewport. Record a second time when the lock disappears
   and the viewport status returns. The gap between them includes bringing in
   the remaining resources and finishing the editable world.
2. Select the same file again while its tab is open. An unchanged, clean
   scene keeps its prepared document. Switching back while the progress strip
   is visible keeps the edit lock. Closing the tab and opening the file again
   exercises a separate load.
3. After loading, select an object and drag a transform handle. Release,
   undo and redo the move. Save the copy, reopen it and check the transform
   in Inspector. If motion is smooth but release takes time, record that
   delay separately. Release commits the edit to the scene document.
4. Drag a panel divider in both directions. Compare the same gesture with a
   source file open and with a populated viewport. If both appear to stop
   at the same rate, check the refresh rate of the display holding the
   window. A 60 Hz display can show at most 60 distinct positions per second.

Include the scene size, entity count, first and repeated timings, the visible
loading phase and any import warning in a performance report. See
<doc:EngineTooling> for capturing a stall trace.

## Reproducing the Last Autumn workload

Run the focused ownership, cancellation, changed-file and texture tests:

```powershell
swift test --package-path Editor --filter EditorSceneAssetCacheTests
```

Select a real scene for the editing-viewport benchmark:

```powershell
$env:ADAEDITOR_PREVIEW_BENCHMARK = 'D:\Development\LastAutumn\Assets\Scenes\Courtyard.ascn'
$env:ADAEDITOR_PREVIEW_BENCHMARK_REPORT = 'D:\Temp\courtyard-preview.json'
swift test --package-path Editor --filter realPreviewBenchmark
```

The report records document decode time, total preview load time, maximum main
actor gap, entity counts, import counts and warnings. Its renderer is headless;
native window responsiveness and displayed scene contents require a separate
Studio check. Follow the Windows dependency setup in `AGENTS.md` when building
manually, and use the normal complete distribution for native validation.

The independent `EditorRuntimeScenePreparationTests.realScenePreparationBenchmark`
uses `ADAEDITOR_SCENE_BENCHMARK` and `ADAEDITOR_SCENE_BENCHMARK_REPORT`. It measures
asset preparation, rather than the full editing-viewport load. Keep that scope
distinction when comparing measurements.

### Courtyard measurements (Windows, 2026-10-27)

The Debug/headless workload contains 1,918 authored entities, 17,549 runtime
entities and 638 distinct model imports, including the authored LODs. Assets and
scene contents were not reduced. Measurements from this optimization run:

| Measurement | Initial measurement | Final measurement |
| --- | ---: | ---: |
| Runtime scene asset preparation, same benchmark | 365.54 s | 82.90 s |
| Full editing preview, including document decode | 112.67 s | 76.86 s |
| Longest UI-actor gap during editing preview | 10.32 s | 0.63 s |
| Preview process peak working set | 9,476 MiB | 2,654 MiB |

The initial editing-preview measurement already included asynchronous asset
preparation and texture sharing; it is an intermediate baseline, rather than an
unmodified-engine measurement. The final preview also exercises the production
file/document opening path: the request returns in 0.018 s and document decoding
finishes in the background after 20.65 s. All 638 models import once and no model
or skeleton load failures occur. The headless fixture does not register project
gameplay components, so their unknown-component warnings are expected.

These timings describe this machine and Debug workload, not native Release FPS
or a guarantee of frame-perfect loading. GPU presentation is validated separately
in a complete Windows Studio distribution.

Native acceptance used the complete `scene-loading-release-20261027-r2` Windows
distribution. The original Last Autumn project restored `Courtyard.ascn`; the
resource-loading message was visible, menus responded during preparation, and the
loaded viewport displayed textured buildings, road and autumn trees. No scene or
asset contents were edited for this check. This establishes loading/presentation,
not gameplay physics or an FPS benchmark.
