# Agent Interface

On desktop, use the mode icon in the top toolbar to switch between Editor and Agent.
The choice is remembered for each project on this computer. The editor can also
show Agent Chat as a sidebar. Both desktop chat surfaces use the same conversation layout.

In a new conversation, the prompt is ready for input at the top. The first sent message
appears in its own outlined block and the agent replies below it. From that point,
the composer stays at the bottom, including when you reopen the conversation.
Use `/` for available commands and skills or `@` for project context. The suggestion
menu opens near the caret. Use arrow keys and Enter to choose a result, or Escape
to dismiss the menu. The bottom toolbar contains context, provider settings,
and Send or Stop.

The chat header shows the current conversation and offers **New Session**. In the
editor sidebar, **Session history** opens conversations and their deletion actions.
Agent has a project session list on the left. The history button appears in its
chat header when the list cannot fit. **Add Project** opens Studio's project picker,
and **Agent Settings** opens the provider catalog and configuration. The messages,
composer, and toolbar span the available conversation pane, including when the
workbench is open beside it.

## Dictate a prompt offline

On Windows x64 and Linux x64 you can dictate into the Agent workspace or Agent Chat
sidebar. Typing works without an extension. Installing TinyASR adds a local speech
recognizer to Studio. It does not add models or microphone access to exported games.

1. Obtain the signed ZIP for your operating system from a reviewed speech provider.
   For [TinyASR](https://github.com/AdaEngine/TinyASR-Plugin), use the archive for
   Windows x64 or Linux x64. Keep the ZIP intact. The microphone menu also opens
   the installer and Studio Tools.
2. Choose **File → Install Extension from File…**. Select the ZIP. Check the platform,
   version and signing fingerprint against the publisher's release notes. The worker
   runs native code under your account. Choose **Trust Publisher and Install** only
   for a trusted release.
3. In **Studio Tools**, select **TinyASR → Allow and use for dictation** for this
   project. Choose **Use for dictation** to switch to another enabled provider.
   Earlier protocol 4 releases use **Allow and Enable**. Review each new release
   and repeat the choice for other projects.
4. Type “Add a bridge.” and keep your scene reference attached. Put the caret after
   the period. Select **EN**, **RU** or **UK** for English, Russian or Ukrainian.
   Studio remembers your choice. Click the microphone and wait for **Recording**.
5. Say “Put lights on both sides.” The text can change as you speak. A pause keeps
   the microphone open. Choose **Done** to stop recording and finish recognition.
   Change “lights” to “lanterns” and review the prompt before pressing **Send**.

From the prompt, **Ctrl+Shift+M** focuses the language control. Press **Enter** to
open it, use the arrows to select a language and confirm with **Enter**. Press
**Tab** to move to the microphone and **Enter** to start. While recording,
**Ctrl+Shift+M** finishes the take.

Select plain text before recording to replace it. Move the selection off any inline
reference first. Undo restores the previous draft. **Cancel** or **Escape** discards
the take, even while recognition finishes. Switching conversations or leaving the
window also cancels it. Only one window can record at a time.

Recognition runs offline. Studio keeps audio and tentative words in memory. The final
text follows normal draft rules and goes to the selected agent when you send it.
To stop using TinyASR, choose **Disable Extension** for the project or **Uninstall
Extension** in Studio Tools to remove the local package.

If the picker is missing on Linux, install Zenity and reopen it. The extension folder
must allow execution. If recording fails, check system microphone access and the
default input device. If no words appear, check the selected language and retry.
Silence or an interrupted take leaves your original text intact.

To build a provider or a model client, see [Desktop system plugins](doc:StudioSystemPlugins).
The bundled skills `ada-plugin-authoring`, `ada-studio-panels`,
`ada-studio-system-plugins` and `ada-studio-native-extensions` cover package
selection, panel bindings, resource grants and signed releases respectively.

## Dictate on iPad

In an Ada Studio iPad build with TinyASR, open **Voice with Ada** from the
microphone button in the chat or workspace. **TinyASR** is selected on first
use. Choose English, Russian or Ukrainian. Tap **Download** to fetch the
[offline model pack](https://store.adaengine.org/store/assets/cfed3106-ce90-4723-8b35-c767d35c0d9a)
from Ada Asset Store. One download of about 36 MB includes all three languages
and the Silero voice activity model. The microphone stays off during transfer.
You can cancel, retry or choose **Apple Speech** without downloading this pack.

1. Choose **English**, tap the bubble and allow microphone access.
2. Say “Add a bridge” and check the preview. Tap **Done** to append the final words
   to your draft, or **Cancel** to discard this take.
3. Tap the keyboard to edit the draft. Add where the bridge should go, then
   send the prompt when you are ready.

TinyASR processes microphone audio locally. You can dictate offline after the
download. Sending the prompt to an online agent still requires a connection.
Studio checks the models again before recognition. In the provider menu, choose
**Remove offline models** to reclaim storage. The next offline take requires
another download.

**Apple Speech** uses the system language and may require a connection and
Speech Recognition permission. Choosing it does not delete the TinyASR pack.
The iPad build includes the recognition library. Only model data and notices
come from the Store. Use the separate desktop extension on Windows or Linux.

## Design and test a change with Ada AI

Open the same AdaScript test project on desktop or in Mobile Studio and select
**Ada AI**. The bundled `side-scroller-3d` example is a starting point. Use a copy
of the project so you can test both setups independently.

On phones, tap the sparkle icon to open the conversation from **Scene**.
Tap a changed file in the conversation to inspect it. A scene file opens in
the scene editor. Return to **Ada AI** to continue reviewing the goal.

If a test fails to start, check the message above the composer. For example,
`Game.ada:1:73` points to line 1, column 73 of the script. Open the file, fix
the expression and tap **Play** again. A successful launch clears that error.

1. Choose **Plan** and ask “Help me add a checkpoint to the first level. Interview me
   about what happens when I reach it, then show a plan and wait.” Fill out the
   interactive form in the reply and submit it. The draft stays in the composer.
2. Review the goal and its steps. Open **Plan details** for assumptions and work
   outside the plan. Use **Edit plan** to change the proposal or **Run plan** to
   start a Build turn with the project's normal agent permissions. The goal link
   above the composer returns you to an in-progress or earlier card. If the run
   is interrupted, review the saved changes and choose **Resume plan**.
3. Ask Ada for a Store asset pack for a checkpoint marker. Search the suggested
   role, select one or more thumbnail rows, and set a primary asset when the
   role requests one. The eye button opens a preview. The asset actions open
   listing details or add a note. Choose **Review import** to check your selection.
   Confirm to download and add the files. Studio reports the committed paths.
   **Undo import** is available while the saved project revision matches the receipt.
4. Ask for a playtest of entering the checkpoint and restarting the level. Choose
   **Play myself**, open the checklist, and record what worked or where you saw
   an issue. On desktop, **Let Ada test** is also available for a supported
   AdaScript scenario with runtime assertions. Read the expected and observed
   values alongside the result.

The goal card reports build verification. Use the playtest card to record
gameplay outcomes. The chat keeps both cards in their project conversation.
If a saved project changes before an action, ask Ada for a fresh card.

See [Interactive agent UI](doc:StudioA2UI) and
[Mobile agent feedback and reference tools](doc:StudioMobileAgentTools).

## Check an AdaScript draft before saving

On desktop and mobile, an agent with the AdaScript tools can request `editor.adascript.context` before proposing an edit. Ask for a source component, a field such as `Health.current`, or a public function. The reply includes a revision, source root, entry points, enabled runtime plugins, type mode and matching declarations. An ambiguous field requires a qualified name. If a component is missing, confirm the intended declaration before creating it. Use `editor.components.describe` for native registrations.

Pass optional `conditions` text and an `examples` array with up to eight pairs of `input` and `expected` strings. For example, the proposal `{"input":"damage(5, -1)","expected":"5"}` can describe a no-healing rule. The reply echoes these under `requested` separately from project facts. Providers with a fixed cloud tool catalog may not advertise these MCP tools.

The built-in `ada-coding` skill reads the effective policy before generating new rules. Auto uses
`@contracts` on new rule files and callers. Whole project needs no marker. Off preserves prior
annotations and stops new ones. The choice belongs to the project author. The `contracts` field
reports the policy. For a requested function, `clauses` lists its declared conditions.
The draft report counts unverified conditions separately. A static response is not a gameplay test.

Context is limited to 4 KiB. When `truncated` is true, narrow the request. Treat examples as suggested game rules. Confirm them against the author's request and tests.

For example, with the default `Sources` root, send these arguments to `editor.adascript.check` after substituting the current revision.

```json
{
  "revision": "<revision from context>",
  "files": [
    {"path":"Sources/Rules.ada","content":"func damage(h: Int, n: Int) -> Int { return h - n; }"},
    {"path":"Sources/Hit.ada","content":"import { damage } from \"./Rules.ada\";\nfunc hit() { return damage(5, \"two\"); }"}
  ]
}
```

The second argument expects an integer. Replace `"two"` with `2` and check both files again. The type finding disappears. A type mismatch blocks a strict file or project and is advisory in dynamic mode. Lint findings are advisory. Positions count lines and UTF-16 code units from zero. The `existing` flag identifies an identical finding at the same location in the original snapshot.

Supply complete project-relative additions or replacements, up to 64 files and 512,000 UTF-8 bytes combined. The checker includes open AdaScript buffers and locked dependencies. It cannot delete files, edit libraries or follow linked source paths. A stale revision requires fresh context and another check. When supported, pass the checked revision to the desktop file write or patch tool. Refresh after each saved edit. Ordinary editor permissions and unsaved-document protections still apply.

A static report covers imports, delimiter balance, schemas, inferred query access, types and layout. Unknown and dynamic values may escape these checks. Inspect omitted checks and truncation, then build and test through the usual tools. Neither read-only request runs the game or saves a draft.

### Attachments in the draft

In desktop Agent, place the caret inside the prompt, then choose a file under
**Add Context** or accept an `@` file suggestion. Studio inserts an attachment
chip at that position. On macOS you can also paste an image directly from the
clipboard. Choose **Insert selected object** in **Add Context** to attach the
current scene selection, or use the code editor's action for discussing selected
code to insert a code reference in the draft.

On macOS and Windows, drag one or more files from Finder or File Explorer over
the message input in Agent or Agent Chat. Release when the input shows a blue
outline. Studio adds a chip for each readable file at the caret. The chips replace
any selected text. Files can come from outside the project, and folders in a
selection are skipped. For example, type `Compare  with the existing scene`,
place the caret between the spaces, and drop a text file and a reference image.
Undo restores the draft as it was before the drop. Remove a chip if needed, then
send the draft when it is ready.

With a scene visible beside chat, drag an entity row from **Hierarchy** into the
highlighted prompt. The chip appears at the text caret. For example, type
`Compare `, drop the Door row, type ` and `, then drop the Wall row. Both chips
remain editable, and the agent receives both scene references when you send the
draft. Dropping the same entity again moves its chip to the current caret. Within
the hierarchy, dropping a child on another valid row changes its parent.

For example, type `Compare  with the existing scene`, place the caret between
the two spaces, and attach a reference image. Continue writing on either side
of the chip. Use its remove control, or put the caret immediately after it
and press Backspace. Undo restores both the chip and its attachment. A chip
wraps as one item. Sent messages show the named references and attachment previews.

## Documents and results

Completed tool events containing diff payloads list changed files under the
selected session and above the composer. Reads, failed tools and unfinished edits
do not count as changes. This list describes reported agent changes across the
session; it is not a Git working-tree diff or a rollback snapshot.

Clicking a changed file opens its current project document through the same loader
used by Editor. The right activity strip opens **Files**, **Workspaces** or **Source Control**. Files reuses
the project navigator; selecting a file opens its editor or asset preview. Workspaces lists
open editors and previews, including unsaved-change markers, and selects their existing
document models. Source Control uses the same Git/Lore changes and history panel as Editor;
opening a diff reveals it in the document area. These navigation choices do not change
the standard Editor mode's panel preferences.

The activity strip's **Show Workspace** action opens the existing document workbench beside
the conversation in wide windows. In smaller windows it occupies the central
area; **Back to Chat** returns to the conversation. The result panel fills its
allocated area with square outer corners on desktop, with a visible divider and a wider drag target in the side-by-side layout. Dragging
changes the conversation/document proportions while keeping both panes usable;
closing it restores the conversation to the full available width. Code, scenes, asset previews
and scene Play use their existing implementations. **Editor** restores the full
editor with its Inspector and tool panels. Existing selection-to-chat actions
remain available in the document workspace and return to the conversation with
an unsent selection-backed draft. Project-file search opens its selected result
in the document area while keeping Agent Interface active.

Neither mode switching nor closing the result area closes document models,
saves/discards dirty buffers, or cancels the agent. The editor's panel preferences
are independent of Agent Interface. The document models survive switching;
transient view state such as scroll positions is not guaranteed to be retained.

## Sessions and execution

Assistant Markdown uses native block layout: headings and inline styles, lists,
selectable code blocks with horizontal scrolling, quotes, tables with wrapped
cells, separators and clickable HTTP(S)/mail links. User prompts remain literal.
Parsing is cached per mounted message and reuses unchanged document blocks while
the reply grows. Text deltas and full-text snapshots coalesce for up to 33 ms; control events flush pending
text before permissions, tool updates, errors or completion. Individual transcript
rows and A2UI display text own their observation state, so a growing reply does not
invalidate older messages or the composer. Bottom following preserves the reading
position when the user scrolls into history.

In desktop Studio, select text within a paragraph of an assistant reply and use
**Add to chat** to quote it in the current draft. You can select across wrapped
rows. The quote goes at the draft caret, replaces the current draft selection,
or appends when there is no caret. Edit the quote and add a follow-up before
pressing **Send**. With the reply focused, use **Select All** to select its text
block. **Shift+F10** opens the action for an existing selection, and **Escape**
dismisses it. Mentions inside the quote remain literal text.

During a response, three dots below the latest transcript content show that the
open conversation is still running. Use the red **Stop** button by the draft to
interrupt the response.

After a successfully saved reply, **What next?** shows up to three concrete next
messages authored by the connected agent using that turn's task, project context
and tool results. The agent returns them in a hidden `ada-next` JSON fence during
the ordinary reply; this requires no second model request. Missing or invalid
suggestions leave the area empty. Clicking a suggestion only fills the editable
draft. Suggestions remain attached to the latest completed turn after reopening
the chat; a new user turn clears them.

Both modes use the same project-scoped session store and agent service. Switching
chats keeps each session's unsent text, attachments, scene annotations, selected-code context and
chat mode in memory. Unsent drafts are not persisted across app restarts.
One turn runs at a time in each project window. Switching chats does not cancel
that turn, and later events are saved to its original session. The tree marks the
running session; other chats show that another session is running and cannot send
until it finishes. Stop interrupts the running turn even while viewing another
chat. Provider/model controls still come from the existing agent configuration.

The mode switch is available in the shared desktop and visionOS workspace. The dedicated
iPhone UI and iOS agent implementation are outside this feature's scope.

## Scene annotations

Open a scene and choose **Annotate** in its toolbar. Click an object in the 2D or
3D viewport, or in the hierarchy, write a note and choose **Add to message**.
The assistant opens with an editable draft. Add more notes before pressing Send;
adding a note never starts an agent turn. Up to eight notes fit in one message.

Numbered chips above the composer edit or remove notes; remaining numbers stay
stable. Manual edits in the composer remain authoritative. Object references
include the originating scene and entity ID, so similarly named objects in
different scenes remain distinct. Sent references persist with the conversation.
Unsent notes follow the same in-memory lifetime as other native chat drafts.

Annotation picking suppresses transform gizmos and scene selection writes.
Camera navigation still works. Choose another editing tool or press Escape in
the viewport to leave picking mode. Scene Play and standalone model previews do
not expose annotation authoring. This operates on authored scene entities; it
does not identify individual pixels or nested widgets inside a rendered UI.
