# Steamworks for AdaEngine 1.0

Install the Steamworks ZIP in **Project → Project Settings → Native Extensions** in compatible Windows x64 Ada Studio. Set your Steam App ID and choose the Valve Steamworks SDK in **Steamworks**, then review the extension and enable it.

```adascript
import { SteamAchievements as Steamworks } from "@adaengine.steamworks/api.ada";

func awardFirstCrystals() {
    return Steamworks.unlockAchievement("FIRST_CRYSTALS");
}
```

Use the API name of an achievement published for your game. Run Window Play with Steam open and an account entitled to the game. `Steamworks.achievementStatus(name)` returns `confirmed` after Steam confirms the store.

See the [Steamworks guide](https://docs.adaengine.org/adaengine/studiosteamworks/) and the [Steamworks repository](https://github.com/AdaEngine/Steamworks) for the example and migration instructions.

## Build the ZIP

From an x64 Visual Studio developer shell in AdaEngine, run:

```powershell
python Tools/Steamworks/Native/build_extension.py steamworks-native-1.0.0.zip
```

In the standalone source repository, supply `--engine-root` with the path to the compatible AdaEngine checkout. The build uses the public native extension ABI header and ZIP packer from that checkout.
