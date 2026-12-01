## AdaEngine intake

Read the repository-root AGENTS.md and Documentation/SpecKit.md. Decide feature or improvement.
A terminal run supplies its path in `SPECIFY_FEATURE_DIRECTORY` and registers the task first.
In chat, use a unique `specs/<id>-<slug>` path. Before writing artifacts, run
`python script/check_contribution.py spec-kit path --item <path>` and register it with
`spec-kit start --item <path> --kind <feature-or-improvement>` on the same CLI.
Use the active project and retain existing user changes. If a spec already exists, preserve
it and use the clarification stage. Write the spec in English. A non-interactive run
records unresolved decisions in the draft and defers them to the human review.
Do not plan or implement during this skill.

{CORE_TEMPLATE}
