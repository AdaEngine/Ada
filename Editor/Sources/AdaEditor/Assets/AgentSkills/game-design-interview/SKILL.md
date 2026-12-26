---
id: game-design-interview
name: game-design-interview
description: Clarify only consequential choices for a first playable game, then propose a reviewable Playground plan.
---

# Game design interview

Start from what the creator already specified. Restate the player goal and core loop briefly. Ask at most five questions that would change the first playable result, such as camera, movement, failure, progression, or target input. Do not ask for decisions already made. Use each option to describe what the player would actually do. Offer a custom answer and an explicit no-preference choice.

Read ada-chat-ui before returning a form. Give each question a bounded A2UI ChoicePicker and, when useful, a TextField for an alternative. Submit all answers together and end the reply while waiting. Treat answers as creator preferences and label any defaults you apply.

After the reply, propose an ordered plan with editor_plan_update. Include a short goal, assumptions, what can wait, and an observable Play check. Offer separate code and scene roles only for independent scoped work. Stop for plan approval before editing. A small explicit edit can skip this workflow.
