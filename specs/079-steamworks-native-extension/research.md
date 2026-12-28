# Ownership and platform decisions

The old preview has no users and is retired from the Ada PR. The generic host supports authored settings and private dependencies independently of any vendor.

Steamworks discovers the App ID through the [Steam client or a developer hint](https://partner.steamgames.com/doc/sdk/api#initialization_and_shutdown). The adapter creates the hint only in the private Window Play working directory. Exported games use the client context and carry only the approved redistributable. Public release verification uses an authorized test app.
