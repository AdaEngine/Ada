# Steamworks achievements

Add Steam achievements to a Windows x64 AdaScript game with Steamworks 1.0,
a native runtime extension for Ada Studio.

## Install and configure

1. In **Ada Asset Store → Tools**, open **Steamworks** and choose **Download ZIP**.
2. With the game project open, choose **Install local plugin ZIP** in the Store or
   **Install Plugin ZIP** in **Project Settings → Native Extensions**.
3. In **Steamworks**, enter your game's Steam App ID, choose the unpacked
   SDK folder, and save project settings.
4. In **Native Extensions**, review **Steamworks**, then choose
   **Approve and Enable**. Review the package again after changing its DLL or SDK.

Use a [Steamworks SDK from Valve](https://partner.steamgames.com/doc/sdk) compatible
with client ABI 1.64. Studio looks for `redistributable_bin/win64/steam_api64.dll`
under the selected folder and checks the x64 library and required interfaces.
The SDK folder is saved on your computer. Each developer sets up their own copy.
The ZIP contains the Ada adapter, its API metadata, instructions and license.
Studio resolves the Valve library from the SDK folder you select.

## Give an achievement

Create and publish an achievement in your game's Steamworks settings. Give it the
API name `FIRST_CRYSTALS` or change the following code to match your own achievement.
Copy the [achievement example](https://github.com/AdaEngine/Steamworks)
into your AdaScript sources. In
**Project Settings → Input Bindings**, add an action named `SteamworksCollect`
and bind it to a key such as K. Start Window Play and press the key three times
while the game window has focus. Stop the game and check **Output** for the
crystal count, goal completion and achievement status. Windows can buffer script
output until the game process exits.

The example's update system calls these functions when the player completes the goal
and on subsequent updates. Use the same functions with your own gameplay goal.

```adascript
import { SteamAchievements as Steamworks } from "@adaengine.steamworks/api.ada";

func awardFirstCrystals() {
    return Steamworks.unlockAchievement("FIRST_CRYSTALS");
}

func firstCrystalsStatus() {
    return Steamworks.achievementStatus("FIRST_CRYSTALS");
}
```

`Steamworks.isAvailable()` checks whether Steamworks is active. An achievement
returns `idle` before a request while the integration is available, `pending`
while Steam processes it, `confirmed` after Steam confirms it, and `failed` if
the request fails. An inactive integration returns `unavailable`. Keep the game
goal independent of the result, so the player can finish it while Steam is closed.

## Try it in Window Play

Open the Steam client with an account that can access your game's App ID. Use
**Window Play** in Ada Studio, then complete the goal and check the achievement in
Steam. Studio reports the game session's Steamworks status in **Output**. If the
SDK is ready but Steam reports an initialization error, check the Steam client,
account access and the App ID, then start a new Window Play session.

## Export the game for Steam

In standalone Windows Studio, choose **Build → Export AdaScript to Windows…**.
A Steamworks-enabled export carries the required x64 Steam DLL in the
extension's runtime folder.
Send the resulting player folder to a test depot and launch it through Steam using
the game's App ID.
The release gets its session from Steam. The developer's SDK installation and
local launch files stay on the development machine.

For a regular Windows build, disable Steamworks in **Native Extensions** and
remove its imports or exclude the Steam-specific scripts in that build's file
selection. This release covers Windows x64 AdaScript Window Play and Windows
native game exports.

## Migrate a preview project

Install the Steamworks 1.0 native extension ZIP. Disable the preview using its
Steamworks settings toggle and save. Your existing App ID and SDK selection
are available when you review and enable the native extension. Add the import
shown above to every AdaScript file that calls Steamworks. The two integrations
use a single Steam session, so only one can be enabled in a game project.
