# Mobile library artwork delivery

Use the approved transparent PNGs from the shared editor resource bundle and preserve the existing dimensions, line wrapping and accessibility of MobileLibraryState. Replace the old line drawings with fitting images.

Keep the cover request and decode owned by the shared artwork loader. In the mobile loading view only, produce one small filtered texture away from the UI actor. Reuse the sharp source in front. Fill the viewport with the filtered version and a dark gradient, keeping the controls above it. Keep progress updates independent of the artwork lifecycle. Preserve the fallback, cancellation and release checks.

Verify resource loading and blur behavior with Swift Testing. Reproduce the old appearance on a dedicated Android API 35 emulator before the change, then cover both empty states, both local games, a missing cover, landscape, progress and cancellation. Check request counts and replay. No cloud writes.

Update StudioMobileWorkspace.md and StudioAndroidMobile.md under Sources/AdaEngine/AdaEngine.docc/Articles/Studio. Keep their Studio topic links in AdaEngine.md. Check the first-use and Community Play examples, guide links and offline content.
