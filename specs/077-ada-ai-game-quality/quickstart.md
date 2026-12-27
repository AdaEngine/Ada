# Compare Ada AI gameplay

These commands run offline from the repository root with Node 24. They do not connect to a model or transmit any data.

```powershell
$tool = "Editor/WebUI/scripts/game-quality.mjs"
$sheet = ".build-tools/quality/trials.json"
node $tool init $sheet
node $tool report $sheet > .build-tools/quality/results.json
node --test Editor/WebUI/test/game-quality.test.mjs Editor/WebUI/test/quest-verification.test.mjs
```

The first command refuses to overwrite an existing sheet. Use another filename for a new experiment. Keep sheets, captures and traces private. Use anonymous labels. Omit keys, accounts, chat messages and personal information.

## Replay a collection control

Use the [pilot](pilot.md) and the Play tools to obtain an unedited scenario JSON report for each host. Watch the single `quest.display` component. Sample every score starting from zero, a completed victory, a restart at zero and the next pickup. Name the reset snapshots `retry` and optionally `again`. In Playground use fixed ticks and typed assertions. In Studio use timed snapshots in seconds. Use more samples when the frame rate varies. The checker reads the progress text, 200-unit fill bar, finish state and changed goal. It accepts consecutive samples of the same score. Missing intermediate scores prevent verification. Check the actual item identities, feedback and goal visually as well.

```powershell
# Use the starting and observed revision from the independent capture log.
$records = Get-Content .build-tools/quality/control-results.json -Raw | ConvertFrom-Json
foreach ($r in $records) {
  $count = if ($r.file -like "*ice*") { 3 } else { 5 }
  node $tool control ".build-tools/quality/$($r.file).json" $r.result.host $count $r.revision $r.observedRevision
}
```

For new captures use `control REPORT HOST COUNT START_REV END_REV`. In Playground use SHA-256 of the UTF-8 base64 scene data before Play and compare with the reported `sceneRevision`. In Studio keep the same sorted source file list and compare the project bytes before and after Play. Exclude runtime captures and session files. A Studio report has no embedded project revision, so store these measurements with its trace. The pilot's local capture log stays outside source control.

Use `jump` in place of the count for the synthetic flat-gap fixture in the test suite. On a level with a far ledge at Z = 3, record four Player transform snapshots. Hold forward without jumping for `walk`, restart at the origin for `reset`, then jump and record `jump` in the air and `land` on the far ledge. Walking to the ledge alone fails the challenge. This fixture checks the evaluator. Do not prescribe its names, keys or distances to generated games.

A straight collection route is valid. In a separate jumping game, try walking across a gap without jumping. Record a bypass only if a required action can be skipped. Use this evidence when scoring a real trial. Never enter a control in the trial sheet.

## Run a paired comparison

1. Obtain a credit cap before any hosted run. The worksheet cannot enforce spending limits. Fill in the two build IDs under each host in `conditions`. Use matching nonempty text for all other settings including the 2D and 3D starting project types. Use fresh single-player Build projects. Keep the conditions fixed throughout.
2. Follow the row order. The first eight rows cover the forest and unfamiliar 2D game in both hosts and versions. Send **only** the matching English `prompt` from `cases`. Keep checks and solutions private. Stop if the setup is broken. Use all 32 initial rows only with sufficient budget.
3. Give each started attempt a unique local `project` label. Set `status` to `completed` for a playable result, `failed` for generation or build failure, `interrupted` for timeout or cancellation, or `unverified` for a missing observation. Unstarted rows stay `missing`. Preserve the initial outcome and each repair in `repairs`. Record `cold`, time to first play and reply in milliseconds, rounds and credits when known. Leave unavailable measurements null.
4. Save the tested `revision`, the current `observedRevision`, actual `actions`, what you `observed` and a local trace or capture reference in `evidence`. Include the failure reason for a broken attempt. Keep `presentation` notes separate. If the project changes, preserve both revisions and recheck before crediting the result.
5. For each playable game, record true or false for each check. Try pressing, releasing and reversing. Contrast a near miss with a success. Check the actual rule, visible feedback, outcome, applicable recovery, restart and an action in round two. Set `corrected` for creator intervention and `bypass` for a demonstrated shortcut. Neither can earn a pass. Unobserved checks stay null.
6. Run `report` again. Read each host's primary totals, case changes (pass delta, shortcut delta), regressions and evidence. A null result is inconclusive. The targets are five core games and both unfamiliar games per host. For a changed case, append two new pairs with `repeat` 2 and 3, new projects and alternating version order. Never overwrite the original attempts. A repeatable change requires both confirmations to be run and at least one to agree with the first pair.

## Observe people playing

Use the three preselected pairs per host from `playtests`. Hide version labels, present versions in the recorded order, give the same goal and controls and avoid coaching the first try. Record an anonymous participant, `blind`, help needed, retries, decisive action and preference (`baseline`, `candidate`, `tie`, `neither`). Record the reason and classify its `factor` as `controls`, `decision`, `retry` or `other`. Two supported preferences out of three are required for a positive or negative signal. Without participants enjoyment remains unassessed. Results refer only to these cases.
