# Research

- **Release identity.** `v1.0.0` is the published preview. Use package version `1.0.0`, ID `adaengine.steamworks`, tag `native-v1.0.0`, and filename `steamworks-native-1.0.0.zip`.
- **Steam lifecycle.** Use the supported flat Steamworks client ABI from the existing preview, including manual callback dispatch. Correlate a single outstanding store request with the current app, and consume late callbacks before the next request.
- **Local dependency.** Resolve a fixed SDK input through Studio. Approve both the installed inventory and the resolved dependency bytes. The game receives an inventory that contains all binaries. The distribution contains no source SDK path.
- **API naming.** The compiler reserves the existing global `Steamworks`. The new package defines `SteamAchievements`, which scripts import as `Steamworks`.
- **Store.** The Tools addon type supports ZIP downloads. Native ZIP recognition belongs in the existing localized project import paths. Use the native installer for its transactional and trust behavior.
