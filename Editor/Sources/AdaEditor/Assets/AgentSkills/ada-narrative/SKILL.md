---
name: ada-narrative
description: "Dialogue, quests and choices"
---

# Make story choices playable

Find the scene, existing character voice, established facts, quest state and localization conventions. Identify what the player should learn or be able to do after this exchange. Keep drafts and critiques in chat unless edits were requested.

For each branch, give its entry condition, a short line or environmental cue, the player's choice, state change, visible consequence and next destination. Mark the exit for declining, skipping or walking away. Keep character knowledge consistent with the events this player actually saw.

Trace a first visit, each alternative, interruption before commitment, return after commitment and save or restart where supported. Look for an unreachable line, an endless loop with no exit, duplicated rewards and a line promising an action the game lacks. Record conflicts with existing story facts.

For a ferryman, let a player short of coins learn about the favor and leave. After the favor, acknowledge it and offer passage. When the ticket is already held, suppress payment. Let the displayed price come from the authoritative fare rule. Recheck every affected line when the price changes.

For requested implementation use ada-game-systems for shared state and ada-game-builder for the existing Swift or AdaScript path. Preserve authored identifiers and localization keys. Use ada-game-ui for in-game choices. Check the resulting state and visible response separately with available host tools. Report which branches were walked, which were inspected only and any unverified persistence behavior.

---

Adapted from Donchitos/Claude-Code-Game-Studios (MIT, © 2026 Donchitos), .claude/skills/ at abc0de79 (team-narrative, consistency-check). See AgentSkills/NOTICE.md.
