---
name: ada-balance
description: "Economy and progression tuning"
---

# Diagnose game balance

Identify the player's decision and target experience. For an audit, answer in chat and leave the game unchanged. Read only the relevant project notes, configuration, scene overrides, live rules and supplied observations. Cite where each input came from and label units. A target, a coded value and a measured result can all differ.

## Reproduce the curve

Compare routes from the same starting state for a newcomer and a practiced player. Include time exposed, chance of success, failure cost, recovery time and what the reward actually enables. Equal payouts can favor the safer route. Check other benefits such as speed or discovery before changing the payout. If chance decides the outcome, identify what the player can anticipate or influence. Label missing probabilities and timing instead of assuming them.

- Trace gains, costs, caps, cooldowns, rounding and reset order. Sample early, middle and late progression plus the values immediately around an unlock. Compare at least one plausible alternative strategy when one exists. Look for an always-better choice, a dead end, a runaway loop or a reward that arrives after it can help.
- For a fixed positive net reward, round the remaining cost divided by that reward up to the next whole action. An upgrade costing 60 from zero at 8 per catch takes eight catches. Seven yield 56, eight yield 64 and a purchase leaves 4. A funded player needs zero more catches. With no net gain, a shortfall cannot close from that source.
- For variable rewards distinguish a guaranteed bound from an expectation. State the distribution or measured sample, failures and variance. Do not convert actions into minutes without timing. If a necessary input is missing, give the conditional calculation, name the gap and leave that result unassessed.

## Compare one change

Propose one lever with a predicted benefit and tradeoff. For example, raising rewards also accelerates every later purchase. If asked to tune, use ada-coding to change the authoritative value in the current Swift or AdaScript project. Use ada-tweaks only for supported scene fields when ongoing control is wanted.

Repeat the same starting state and actions, keeping the seed fixed only when supported. Compare before and after against the target, flag regressions and report actual evidence separately from arithmetic. If runtime checks are unavailable, give the exact retest still needed.

---

Adapted from Donchitos/Claude-Code-Game-Studios (MIT, © 2026 Donchitos), .claude/skills/ at abc0de79 (balance-check). See AgentSkills/NOTICE.md.
