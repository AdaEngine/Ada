## AdaEngine clarification

Use the repository's adaengine-enrich skill to settle the design decisions. Validate the
active path with `python script/check_contribution.py spec-kit path` before opening or modifying
artifacts. Follow the human approval procedure in Documentation/SpecKit.md after clarification.
For Studio UI, prepare the required rendered visual proposal before approval.
Never interpret checklists, the original task, or silence as approval.

{CORE_TEMPLATE}

After clarification, run `python script/check_contribution.py spec-kit check-design` and present
the final spec path and revision from `python script/check_contribution.py spec-kit draft`.
