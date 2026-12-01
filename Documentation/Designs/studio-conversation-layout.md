# Desktop Studio conversation layout

Status **Accepted**

Use one conversation layout for the Agent Chat panel and Agent workspace. Draw on the compact header, inline draft and caret-level completion shown in the supplied references. Use Studio's theme, bundled Material Symbols, text roles, and project document controls.

## Header and workspace

Show the current conversation title in a short header with a New Session action. In the editor sidebar, move session selection into a history menu that also provides access to the existing session actions. In Agent, use the existing left project session list for switching and keep the existing workbench available beside the chat with square outer corners. In narrow Agent layouts, expose session selection from the header when the tree cannot fit. Show connection, running, failure and retry status when it affects the current chat. Selection remains visible independently of hover.

## Conversation and draft

Render messages as a flat reading column with compact message spacing. Use the full width of the available conversation pane in both desktop chat surfaces. In a fresh conversation, place the draft at the top of the reading column. An empty prompt shows “Message agent - @ to include context, / to include skills and commands”. Localize the hint and wrap it to the available prompt width. Once the first user message appears in the transcript, display it in a full-width block within the reading column, with a subtly contrasting Studio surface, a thin border and a small corner radius. The agent reply follows below on the transcript surface. Apply the same message treatment to subsequent turns. A new chat opens with the draft and any current connection feedback. After an agent reply, next-message suggestions populate the draft when selected. Insert file, image and explicit editor context chips within the draft as described below. Keep scene annotation controls beside the draft. Use short labels and explicit remove actions. Keep tool output, permission prompts and interactive A2UI surfaces in the transcript.

When the first user message appears, dock the composer at the bottom, directly above the footer. Keep it docked for any conversation with prior user messages, including restored sessions. Anchor a short footer with Add Context, the existing provider selectors and Send or Stop. A newly created conversation starts with the draft at the top again. At narrow widths, allow selectors to overflow without covering Send or Stop. A footer action that edits the draft makes it visible. Keep the draft and keyboard focus through session switches and streaming updates. Scrolling back into history retains the reader's position.

## Completion

Reuse existing ACP, skill and project context completion results. Anchor slash and mention completion near the editor caret, bounded by the available panel. Open toward available space and scroll long result lists. Use existing keyboard selection, acceptance, Escape dismissal and focus return. Insert the selected project file at the current mention, with the draft still editable before sending.

## Add an assistant reply excerpt to the chat

Status **Accepted on 2026-11-29.**

In the desktop sidebar and Agent workspace, show a compact **Add to chat** button near the end of a nonempty text selection in an assistant reply. Show it when the user finishes selecting with the mouse or keyboard. Keep it inside the visible transcript and outside the selected text. Use the existing Studio button style, text roles, focus treatment, and English and Russian localization.

The button inserts the selected visible text as an editable quote in the current conversation's draft. Use the draft caret or replacement range, or append when the draft has no caret. Preserve line breaks and surrounding draft text, then focus the composer. The user sends the completed draft through the existing Send action. The transcript owns selection and button presentation. The composer owns draft insertion and focus.

Dismiss the button when the selection clears, the chat switches, Escape is pressed, or a click lands elsewhere. Hide it while its anchor is outside the scroll viewport. Offer the same action in the transcript's keyboard-accessible selection menu. Inline presentation keeps the action discoverable at the moment of selection. The menu provides access when the floating control is out of view. An editable quote lets the user trim the excerpt before sending.

The first release covers selection within an assistant Markdown text block, including wrapped rows. Separate blocks, table cells, and individual replies retain their existing selection boundaries. Cover macOS, Windows and Linux desktop Studio. The existing web and touch interfaces have separate interaction models.

Verify forward and reverse selection, a narrow transcript, selection after scrolling, English and Russian, keyboard access, dismissal, session switches, and insertion into an existing draft with attachments. The example should select two rendered rows of an assistant reply, add them to a draft, edit the resulting quote, and send it only when ready. Update **Sessions and execution** in `Editor/Documentation/AgentInterface.md` and retain its existing guide navigation. Regenerate and check the offline documentation catalog with `Editor/scripts/update-offline-documentation.py --check`.

## Acceptance and documentation

Verify the initial draft, the transition on first send, the separate user message block, the docked draft during streaming and after reopening, long and streamed transcripts, both workspace widths, English and Russian, attachment creation and removal, keyboard and pointer navigation, connection errors, permission and A2UI interactions, and disabled or running states. Confirm session drafts and open documents continue to survive mode switching. Exercise the existing transcript, suggestion and workspace tests with the changed rendering. Update the user guide in Editor/Documentation/AgentInterface.md and the discoverable editor-guide navigation. Use the native desktop Studio on the supported desktop platforms for visual checks.

## Inline draft attachments

Status **Accepted**

An attachment belongs at its insertion point in the unsent prompt. Apply this interaction to the
native desktop Agent workspace and Agent Chat sidebar. The transcript keeps its established
attachment cards and previews. Native mobile, browser Studio and the visionOS composer keep
their platform interactions.

### Insertion and editing

- Choosing a file or image, pasting an image on macOS, or explicitly attaching selected code or a scene
  object inserts a chip at the last caret position in the current draft. In a draft that has yet
  to receive focus, insert at the end. A picker returns focus to the prompt after insertion.
- A selected range is replaced by the attachment. Choosing a project-file completion replaces
  the active `@` mention with the chip. Typing a project path manually still uses the existing
  mention parser. Removing a chip also removes that attachment from the draft.
- A chip takes one position in the editor. Arrow keys cross it in either direction. Backspace
  and Delete remove it as a unit. Selection can cover text and chips together. Undo and redo
  restore the affected text and attachments. Plain-text clipboard content uses display names.
- A chip uses the existing semantic colors, Material Symbol and one-line label. It wraps to the
  next line as a unit and truncates long names with the full name available on focus or hover.
  A visible selected state and keyboard removal accompany its pointer remove action.
- Context from a changing scene selection is shown by the existing context control until the
  user chooses to insert that object. The numbered scene annotation workflow keeps its note
  editor and object identity. Editing text or changing the workbench selection does not move
  explicitly inserted chips.

### Draft and sending

The agent draft owns the ordered text and attachment references, using stable IDs for each
payload. Separate attachment metadata from text content. Expose an optional inline item to the
AdaUI text editor with a measured width, a single insertion position, and an exact edit range.
Selection, hit testing, caret placement, wrapping, and history use the same layout. Keep the
ordinary plain-text editor path for callers without inline items.

Session switching saves and restores the draft's inline order. Accepting an asynchronous picker
result uses the draft that opened the picker while that session still exists. Use the existing
attachment validation, deduplication and provider payloads. Construct the visible prompt with
the attachment display names at their positions and pass the attachment payloads through the
existing request path. Editor markers never become prompt text, clipboard text or persisted
conversation data. Existing saved sessions and attachments retain their existing decoding and
transcript rendering.

The existing plain `@` syntax only identifies project files. A chip also handles external
files, pasted images and editor context with stable IDs. Keeping the current row inside the
panel would leave attachments apart from the words they refer to.

### Verification and guide

Exercise insertion before, between and after text, including replacing an active mention or
selection. Cover images, duplicate handling, removing and restoring a chip, copying mixed
content, editing around Cyrillic and emoji, narrow wrapping, provider payloads, and switching
sessions while a picker is open. Verify default, caret, selected and pointer removal states
in both native desktop chat surfaces. Preserve first-send docking and test the existing
composer, completion and sending paths.

Update the desktop workflow and usage example in `Editor/Documentation/AgentInterface.md`.
Its discoverable entry is in `Editor/Documentation/EditorGuide.md`. Walk through inserting
a file after a word, deleting it and undoing the deletion on a native build. Run the
contribution checks and the applicable guide navigation and offline snapshot checks.

## Drag scene entities into the draft

Status **Accepted**

Drag entity rows from Scene Hierarchy into the visible prompt in the native desktop
Agent workspace or Agent Chat sidebar. A scene and a prompt can be shown side by side
in the workspace. The gesture adds one entity at a time, and one draft can hold chips
for several distinct entities from the project's scenes.

### Interaction

Highlight the prompt with its existing focus accent while a valid entity drag is
over it. On release within the prompt, insert the entity at the current text caret.
If the prompt has a selection, replace that range. When the prompt has never been
focused, append to the draft. Give focus back to the prompt after inserting the
chip so the user can continue typing. Preserve the ordinary chip editing and undo
actions.

Enable the chat drop for valid entity rows, including scene roots. Inside the
hierarchy, an ordinary valid child drop moves the entity to its new parent. Releasing
over the prompt adds context only. Releasing outside either destination, cancelling
the gesture, closing the scene or prompt, or switching away from the original draft
dismisses the feedback and leaves the draft and scene as they were.

### Ownership and delivery

Reuse the existing hierarchy row gesture and its window-coordinate location. The
project window's agent model coordinates the active drag and the mounted prompt's
current bounds. The hierarchy resolves the source entity from its document identity
and entity ID when the drop is confirmed. The prompt owns focus and its border
feedback. Use the actual release point and a distinct cancellation path so recapture
after a missed mouse-up cannot commit a drop.

Reuse the typed scene context that the existing **Insert selected object** action
uses. Identify scene chips by scene path and entity ID. Inserting the same entity
again moves its chip to the new position. Distinct entities remain independent,
including identically named entities from separate scenes. The desktop request
assembles all scene context blocks in draft order using the existing formatter.
Existing callers that supply a single scene context keep that request path.
Scope drag state to the project window so an absent or foreign prompt cannot receive it.

### Verification and guide

Exercise a real hierarchy row drag into the prompt twice, inspect distinct chips
and their emitted entity IDs, remove one, and undo the removal. Check caret and
selection insertion, repeated drops of the same entity, entities from two scenes,
release outside the target, cancellation, session switching, and ordinary hierarchy
reparenting. Verify the highlighted destination and the resulting chips at normal
and narrow widths on native desktop. Test ordered context serialization and the
existing single-context callers.

Update `Editor/Documentation/AgentInterface.md` under **Attachments in the draft**.
Its entry in `Editor/Documentation/EditorGuide.md` leads to the existing article.
The example opens a scene beside Agent Chat, drops two different entity rows into
the draft, and shows how both reference chips remain editable. Walk through that
example and verify the offline documentation snapshot before review.

## Drag files from Finder and File Explorer into the draft

Status **Accepted**

In native macOS and Windows Studio, drag one or more local files from Finder or File
Explorer onto the visible message input in Agent or the Agent Chat sidebar. Support
both a new conversation's prompt and a docked prompt. While an eligible drag is over
the input, draw the same one-point Studio accent border used for scene entity drops.
Keep the draft visible. The system drag cursor indicates an accepted copy operation.

On release, insert file chips in the order provided by the platform. Use the current
draft caret or replace its selection, and append if the draft has no caret. Return
keyboard focus to the prompt, with the caret after the inserted chips. The user can
remove them or undo the drop. Dropping an already attached file uses the same move
and deduplication behavior as choosing it in Add Context. The existing Send action
submits the draft and its file references. The gesture leaves the source files and
project directory in place.

Accept existing readable regular files from within or outside the project, including
images. Skip folders and unavailable files in a mixed selection. Reject a drag with
no eligible files, and preserve the draft and selection when it does not insert any
chips. Clear feedback on drag exit, cancellation, a change of conversation, or prompt
unmount. A drag invalidated by a change of conversation cannot insert into the new
draft, even if the user switches back before release. The rest of the chat is outside
the drop target.

The shared prompt owns the drop bounds, highlights and draft identity. Reuse AppKit
file URL handling from the project navigator's drop surface on macOS. Keep Windows
drag callbacks and file-path decoding at the native window boundary with an OLE
[`IDropTarget`](https://learn.microsoft.com/en-us/windows/win32/api/oleidl/nn-oleidl-idroptarget)
for [`CF_HDROP`](https://learn.microsoft.com/en-us/windows/win32/shell/clipboard#cf_hdrop).
Route enter, move, leave and release to the prompt in that window using the existing
window coordinate conventions. This provides hover feedback and keeps the drop scoped
to the prompt. The composer uses the existing attachment metadata, inline editing and
provider pipeline shared with Add Context. Native Linux, mobile and browser drops are
outside this change.

Verify with Finder on macOS and File Explorer on Windows in both desktop chat surfaces.
Exercise multiple files, external images and text files, names with spaces and Cyrillic,
caret and selection insertion, duplicates, removal and undo, invalid and mixed drops,
release outside the input, cancellation and session changes. Check normal and narrow
layouts, including Windows display scaling, and keep scene drops, navigator imports,
text editing and the attachment picker working. Confirm attachments reach the existing
send path only when the user sends the draft.

Update **Attachments in the draft** in the [Agent Interface guide](../../Editor/Documentation/AgentInterface.md)
for desktop Studio users and keep its entry in the [Editor Guide](../../Editor/Documentation/EditorGuide.md).
Walk through typing a sentence, dropping a text file and an image between words, and
removing one chip before sending. Verify the guide links and regenerate and check the
offline documentation catalog with `python Editor/scripts/update-offline-documentation.py --check`
after running the generator.
