# UI Scene actions in AdaScript

Status — Approved for implementation.

Approval — The user explicitly approved this design on 2026-12-01.

## Outcome

Let an AdaScript game connect a designed UI control to a handler on the script
attached to the same entity as the UI component. Support ordinary button
activation, pointer enter and leave, focus gained and lost, and user insertion
and deletion in a TextField.

## Authoring

A UI Scene declares named actions using its existing action editor. In the
entity inspector, a Script action bindings section follows Script field
bindings. Each row selects a named UI action, an attached script, and one of
that script's exported handlers. Missing or incompatible handlers receive the
same style of validation feedback as missing script fields. Save the mapping
as scriptActions on the UI component source.

The proposed AdaScript handler declaration is:

    @scriptable(id: "game.coin-hud")
    class CoinHUD {
        @export var coins = 0;

        @uiAction
        func addCoin() {
            coins += 1;
        }
    }

Bind the ordinary Button's action to a UI Scene action named addCoin and map it
to CoinHUD.addCoin. The existing field-binding workflow remains available for
displaying the resulting state. The same action mapping works for the control
transition and text events below.

## Control event semantics

- A Button sends one action per activation through its existing action slot.
- Controls with the applicable interaction expose pointer enter and leave and
  focus gained and lost. Deliver transitions once. Use existing hover and
  focus management so keyboard focus moves and pointer routing match AdaUI.
- TextField exposes textInserted and textDeleted for committed user edits.
  Typing and paste insert text. Backspace, Delete and cut delete text.
  Replacing a selection emits deletion followed by insertion when both occur,
  including equal-length replacement. The payload includes the final text and
  the inserted or deleted fragment. Provisional IME changes, no-op input,
  undo, redo, and programmatic binding writes do not emit these two actions.
  Emit committed IME text through the same edit path as regular input.

## Runtime delivery

Reuse [the named action dispatcher](../../Sources/AdaUI/Scene/UIBindingContext.swift).
Install handlers in the entity's UI context before mounting its scene. A handler
queues detached values and the attached script identity. The scene scripting
system drains the queue at a safe update point in event order, after applying
pending UI field edits. Dropping, replacing, or reloading a script invalidates
queued actions for the retired instance. UI construction and input dispatch
stay independent of the script VM.

Validate the handler's signature and action arguments against the compiled
script metadata. The VM and AOT runtimes share the same named action and
argument contract. Swift-owned UI contexts continue to use their existing
registration path.

## Acceptance and documentation

- Mount real UI scenes in tests. Verify pointer and keyboard button activation,
  hover and focus transitions, handler ordering, field writeback visibility,
  source-located errors, reattachment, and stale event cancellation.
- Verify typed input, Backspace, Delete, paste, cut, equal-length replacement,
  committed IME input, cancelled composition, and programmatic updates.
- Verify the Inspector with actual rendered evidence on supported Studio hosts.
  Exercise missing scripts and handlers and keyboard navigation. Deliver the
  same game behavior in the supported VM and AOT runtime paths.
- Update [UI Scenes](../../Editor/Documentation/UIScenes.md) with the verified
  button and TextField examples and link it from
  [the Editor Guide](../../Editor/Documentation/EditorGuide.md). Add the article
  to the offline catalog inputs and run the offline documentation check.
