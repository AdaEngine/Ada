## AdaEngine bug repair

Run `python script/check_contribution.py spec-kit code --item .specify/bugs/<slug>`.
Stop if the assessment or scope is missing. For testable behavior, record Red on the actual
reproduction with the Ada TDD skill before changing code, then record Green and Refactor.
Use the `bug-<slug>` runner task and register exact changed source and test paths first.
If the fix changes the contract, stop and seek approval through the feature workflow.

{CORE_TEMPLATE}
