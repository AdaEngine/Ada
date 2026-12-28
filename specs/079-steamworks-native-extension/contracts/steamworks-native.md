# Steamworks native package contract

The package ID is `adaengine.steamworks`, package version is `1.0.0`, and API revision is 1. The entry DLL exports `ada_plugin_init_v1`. Its adjacent Valve dependency is `bin/windows-x64/steam_api64.dll` in the resolved player snapshot. The source of that binary is the SDK selected in Studio.

```adascript
import { SteamAchievements as Steamworks } from "@adaengine.steamworks/api.ada";
```

The namespace declares `isAvailable() -> Bool`, `unlockAchievement(name: String) -> String`, and `achievementStatus(name: String) -> String`. The return states for the achievement operations are `idle`, `pending`, `confirmed`, `unavailable`, and `failed`. Steam initialization failure disables integration for that game session.

Window Play provides the configured App ID and isolated developer context. An exported player supplies the expected project App ID and receives launch context from Steam.
