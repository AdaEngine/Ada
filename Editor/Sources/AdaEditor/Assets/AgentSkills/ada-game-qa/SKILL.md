---
name: ada-game-qa
description: "Smoke and regression tests"
---

# Check a playable change

Start from the requested behavior, the existing target, changed rules and relevant past defects. For planning or evidence review, stay in chat. For an authorized test run use an isolated save or reversible scenario. Preserve existing player progress and authored scenes.

## Select evidence by risk

1. Trace the shortest path from the selected product entry to a meaningful input, feedback, outcome and retry. Add the changed branch and the failure it must prevent. For each past defect repeat its original trigger and one neighboring case. Flag missing, skipped or stale tests.
2. Record build, destination, initial state, action, expected result and the evidence needed. Include input order and timing. Use the same seed only where supported. When randomness is uncontrolled, test an invariant across attempts and report the sample.
3. For each check record the actual observation, evidence location and verdict. Distinguish passed, failed, blocked and untested. A blocked check gets a reason and a concrete next step. Continue independent checks.

## Choose a supported path

For a retry change, compare failure to restored control and restored control to the next meaningful decision. Try input at the transition boundary and again immediately after reset. Check stale input, repeated awards, timers and checkpoint state on consecutive attempts. Record the clock and uncertainty. A shorter fade alone does not establish a faster retry.

Use ada-build-run and the tools advertised for the current host. In Swift, use the existing test target for rules and integration. In AdaScript, use available script tests or runtime inspection. A browser session cannot run a native Swift build. Confirm a test actually ran and inspect failures. For end-to-end checks launch the selected product when available. Name a scene-only run explicitly.

For a one-time upgrade, test one coin short, exact cost and surplus. Give the player enough for two purchases before sending two rapid inputs. Otherwise insufficient funds can hide a duplicate charge. For a cost of 60 and a wallet of 120, expect one unlock and 60 remaining. Reload and retry if the unlock should persist.

Check the balance and unlock together, then verify the visible price and state through ada-visual-verification. Compilation cannot establish a purchase. A frame cannot establish persistence. Leave touch, sound quality and human comprehension open unless actually assessed.

Summarize critical risks first. Tie every pass to the current revision and flag anything that must be repeated after edits. Use ada-playtest for player feedback.

---

Adapted from Donchitos/Claude-Code-Game-Studios (MIT, © 2026 Donchitos), .claude/skills/ at abc0de79 (qa-plan, smoke-check, regression-suite, test-evidence-review). See AgentSkills/NOTICE.md.
