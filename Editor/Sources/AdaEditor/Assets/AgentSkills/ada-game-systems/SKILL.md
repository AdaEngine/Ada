---
name: ada-game-systems
description: "Game rules and dependencies"
---

# Design or revise game rules

For a single timer, cost or threshold, trace the live value to its source. Give the old and proposed values with units, the reason, affected behavior and a boundary check. Stop there unless other systems actually depend on the change. Answer design questions in chat.

For interacting systems, start with a player action. Read the relevant design notes, configuration, scene overrides and code. Flag disagreements with paths and distinguish intended behavior from what runs.

For a new mechanic, compare two plausible choices for the intended player. Identify what they know before committing, what is at stake, when the benefit arrives and what changes in the next decision. If the reward arrives too late to use, test moving the opportunity earlier. Preserve distinct strengths and tradeoffs when revising the rules.

1. For each rule identify the input, eligibility condition, state owner, transition, visible result and reset or persistence policy. Note what happens to an interrupted action and to a repeated input.
2. Connect producers and consumers. Separate a prerequisite from a downstream reaction. If two systems depend on each other, decide which commits the transition first and what each reads during that update.
3. Walk one success, one refused action and a return after restart. Before changing a rule, list the values, displays, saved state and checks that actually depend on it. Keep unrelated systems and text intact.

Example: paying the ferry fare consumes coins once and grants passage. Completing a favor grants the same passage without spending coins. Check existing passage before charging. A wallet one coin short stays unchanged. Exact payment leaves zero. Dialogue and the dock gate read the same entitlement. Decide whether it lasts for a crossing or the whole game before defining reset.

For requested edits, use ada-game-builder and ada-coding. Keep one authoritative rule in the existing Swift target or AdaScript project. Reuse its configuration and test conventions. Check the rule directly, then exercise the scene interaction and visible feedback where available. Keep predictions separate from observations. A design request alone creates no files.

---

Adapted from Donchitos/Claude-Code-Game-Studios (MIT, © 2026 Donchitos), .claude/skills/ at abc0de79 (quick-design, map-systems, design-system, propagate-design-change). See AgentSkills/NOTICE.md.
