# Steamworks integration research

- **Store format.** The Store already treats Tools packages as addons. Native Studio,
  direct Store links and the CLI share the ZIP installer. Recognize only the fixed
  Steamworks descriptor and a short media-free member list. A separate arbitrary
  runtime ZIP format would expand the executable trust boundary.
- **Project configuration.** Keep installation, runtime opt-in, and local SDK
  selection independent. Use an atomic project receipt plus the existing Studio
  project settings and local preferences. A global install would leak across games.
- **Player.** Windows Window Play already starts a dedicated native child and builds an
  interpreted AdaScript artifact. Share that runtime in a packaged game-only role
  instead of adding a second gameplay binding. The package places an explicit
  game descriptor beside the executable and stages the authorized runtime assets.
- **SDK.** Use Valve's client lifecycle, the x64 redistributable from the selected
  SDK, explicit interface lookup, and Steam's achievement storage callbacks.
  Keep the developer App ID file in the owned Window Play working directory.
  Steam supplies the production launch context. [Steamworks API](https://partner.steamgames.com/doc/sdk/api)
  · [Achievement API](https://partner.steamgames.com/doc/api/ISteamUserStats)
- **Publication.** The existing Store uploader validates ZIP and preview art. Its
  native publishing CLI is macOS-only. On Windows the authorized Store web publisher
  is the appropriate production route. No service or schema change is required.
