# Game development workflows in Ada Studio

Open a game project and describe the decision you need help with in agent chat.
For example, ask “Can a new player afford the ferry before reaching the dock?”
Include the starting state and the destination you care about. Ask for a review
to get advice in chat, or specify the change you want to make in Build mode.

Studio bundles the workflows below with the [game builder](doc:StudioAgentCatalog).
You can ask in ordinary language. The names identify the instructions an agent
can load. Selection depends on the agent. No separate installation is needed.

## Try a mechanic in AdaScript

**Prototype** (`ada-prototype`). “Design a quick test for a rare fish that
bites only at dusk. Keep it in chat.” Expect a short playable loop, the question
it answers, the first minute of play and a way to retry.

To try it, ask “Build that experiment in my AdaScript scene. Use the time of
the bite and leave the other fish alone.” Test a cast before dusk that gets
a bite during dusk, a bite after closing and a restart. Inspect eligibility
separately from the random catch. A missed catch alone is inconclusive.
Ask for a vertical slice when you also need representative visuals, sound
and feedback to judge the experience.

## Find out why a jump feels late

**Game feel** (`ada-game-feel`). Ask “My AdaScript jump feels late. Keep the
same reach. The game accepted input at 0 ms, upward motion began at 16 ms
and the pose changed at 96 ms. What should I try first?”

On a shared clock, the pose trails movement by 80 ms. A useful experiment is
to change only the first pose or its blend and replay the same jump. Check
that the character still reaches the same ledge. Movement may already be
visible before the pose changes. A single screenshot can show a hidden ledge,
but measuring delay needs a timed sequence.

For a Swift game, try “Make landing feel firmer without camera shake.”
Compare a more distinct contact pose with the original. Use existing target
tests to check landing and scoring, then look at playback through the game
camera to see whether the next landing spot stays clear.

For a quiet puzzle, ask for a different signal, such as a persistent outline
on the occupied cell. Repeat with sound muted and reduced motion. Check that
the player can still act on the next cell. A player can tell you whether
the cue felt satisfying.

## Connect a quest to a Swift game

**Rules** (`ada-game-systems`). “In my Swift game, let players pay for the
ferry or earn passage through a favor. Map the rules before we change code.”
Expect a state owner, payment and reset conditions, and checks for exact
payment and repeated interaction. A later fare change should identify which
prompts and tests need attention.

**Level design** (`ada-level-design`). “Sketch the dock for a player who
arrives broke.” Look for a visible route to the favor on the near bank, a
return path and a way to recover after leaving halfway through.

**Narrative** (`ada-narrative`). “Draft the ferryman's dialogue before and
after the favor.” Expect conditions, lines, choices and consequences. A player
who already earned passage should be able to board without paying again.

## Diagnose difficulty and prepare a demo

**Balance** (`ada-balance`). “I start with zero coins. Each catch pays eight.
The first upgrade costs sixty. How long will it take?” With no other income
or expenses, seven catches give 56 and eight give 64. Buying leaves four.
Estimating minutes needs timing data. If the reward is unknown, the number
of catches is also unknown.

**Playtest** (`ada-playtest`). “Two people tried the dock. One walked past
the ferryman twice. What should I test next?” Expect observations separated
from possible explanations and a follow-up session that avoids giving away
the solution. Two passes by one player count as one affected player.

**Regression checks** (`ada-game-qa`). “Check that the upgrade never charges
twice.” Expect cases for insufficient, exact and surplus funds, repeated
input and restart. Ask the agent to run available checks and name any it
could only plan.

**Retry review.** “After a miss, the player waits five seconds. New players
miss the safe path and experienced players ignore the harder route. Both
pay the same. What should I test?” Time the wait until control returns and
the delay until the next real choice separately. Check the safe path from
the player's approach before changing rewards. Compare the routes for time,
risk and other benefits. Try one adjustment per run so you can tell what helped.

**Demo review** (`ada-game-polish`). “What can I cut and still demonstrate
the dusk catch? Review only.” Expect a list of blockers, optional cuts,
tradeoffs and checks to repeat. The review should preserve your files and
leave publication to a separate decision.

## Read the evidence

Desktop, mobile and browser sessions have different tools. The workflows can
use existing Swift test targets on a supported host, or AdaScript tests and
runtime inspection where available. Browser sessions cannot build native Swift
targets. Check the reported build, destination and starting state. A rule test
can prove a balance calculation. Seeing the correct price requires a rendered
frame. Knowing whether a player understood it requires player feedback.

The instructions are bundled offline. Access to an AI provider still depends
on your [agent configuration](doc:StudioAgentCatalog). See also [Build and export](doc:StudioBuildExport)
and [game interfaces](doc:StudioAgentGameUI).

The original eight workflows adapt [Claude Code Game Studios](https://github.com/Donchitos/Claude-Code-Game-Studios)
by Donchitos under the MIT license. The game feel and player experience
guidance draws on ideas from [kociden/sakurai-skill](https://github.com/kociden/sakurai-skill/tree/913dc46b9dedc5e0b12e3834d25d684cf8213f87/skills/sakurai),
an unofficial summary of [Masahiro Sakurai on Creating Games](https://www.youtube.com/@sora_sakurai_jp).
The examples and recommendations here are Ada Studio's own.
