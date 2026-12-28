# AdaScript Steamworks API

- `Steamworks.isAvailable()` returns a boolean. It is false without an active local
  Steamworks session, including editors and unsupported targets.
- `Steamworks.unlockAchievement(name)` requests a Steam achievement by its
  published API name and reports a status string.
- `Steamworks.achievementStatus(name)` reports the latest state for that name.
  The statuses are `idle`, `pending`, `confirmed`, `unavailable`, and `failed`.
  Confirmation represents Steam's successful result.
- These calls leave gameplay free to complete independently of Steam. Steamworks
  protects the runtime session from script reloads and remains project opt-in.
