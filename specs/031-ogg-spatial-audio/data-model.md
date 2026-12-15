# Audio state

`AudioSource.spatializationEnabled` is a Codable Boolean with a default of true for existing scenes and new sources. The runtime copy of each sound owns its spatial mode. The shared AudioResource owns a prototype and stays independent of per-source settings. The listener derives position and basis from the scene transform. A failed asset load continues to appear on AudioSourceState.
