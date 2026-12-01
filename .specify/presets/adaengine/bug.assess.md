## AdaEngine bug assessment

Read AGENTS.md and Documentation/SpecKit.md. Validate the work-item path before writing it with
`python script/check_contribution.py spec-kit path --item .specify/bugs/<slug>`. Register that
path with `spec-kit start --kind bug --item .specify/bugs/<slug>`. Use the supplied slug if given.
Classify the expected behavior against the accepted contract and the reproduction evidence.

{CORE_TEMPLATE}

Add exactly one standalone status line to `assessment.md` before reporting completion.
Use `- **Result**: in-contract` for a supported defect within the existing contract,
`- **Result**: contract-change` for a change that needs design approval, or
`- **Result**: unsupported` for an unsubstantiated diagnosis. For `contract-change`, stop at
assessment and route the work through the feature or improvement workflow. For `unsupported`,
record the missing evidence and stop before editing source.
