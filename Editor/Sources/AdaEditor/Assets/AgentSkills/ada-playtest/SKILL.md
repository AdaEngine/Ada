---
name: ada-playtest
description: "Playtest notes and bug triage"
---

# Turn play into useful evidence

Choose a session plan when no one has played yet, or analyze the supplied notes, recording or observations. Keep the report in chat unless the creator wants a saved report. Do not invent participants, quotes, telemetry or consensus.

## Prepare a session

Name one decision and a behavior that would inform it. Record the build, destination, input method, starting state and relevant experience. Give the player a goal without revealing the solution. Observe the first attempt before coaching. Mark any help, then try recovery or a second attempt. Ask what the player expected at the moment of confusion.

For example, ask a player to reach the far bank without enough coins. Note whether they notice the favor, where they turn back, and what they expect on returning. Record time to first useful action only if timed.

## Analyze observations

For pacing complaints, separate time spent choosing or practicing from forced inactivity. Compare the first encounter with a retry. Note when the player first notices the opportunity, acts, sees the result and can try again. A pause can mean planning, confusion or a locked transition. Check which explanation fits before recommending a cut. Use `ada-game-feel` for a specific delayed action.

Group repeated incidents by player goal. Keep observations and exact words separate from interpretations. Report affected people out of known participants separately from repeat attempts. Preserve conflicting feedback. Mark automated or agent-only runs explicitly and leave human experience unassessed when there was no player.

For a suspected defect, give the smallest reproduction with build, initial state, steps, expected and actual behavior, frequency, impact, workaround and supporting evidence. Distinguish a blocker from friction or a preference. If reproduction fails, retain the original observation and state what differed.

Rank next actions by player impact and confidence. Pair each hypothesis with a confirming or disconfirming check. Route reproducible regressions to ada-game-qa and numerical questions to ada-balance. Analysis alone never applies a fix.

---

Adapted from Donchitos/Claude-Code-Game-Studios (MIT, © 2026 Donchitos), .claude/skills/ at abc0de79 (playtest-report, bug-report, bug-triage). See AgentSkills/NOTICE.md.
