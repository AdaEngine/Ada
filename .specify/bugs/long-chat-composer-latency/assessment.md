# Keep the composer responsive in long Playground conversations

- **Result**: in-contract

The reported conversation persisted 581 records and a project snapshot of roughly 9 MiB. Typing in the project composer calls the whole-project change path for every input event. This validates the chat, queues a durable recovery write, and notifies the root editor even when the assistant is idle. Analysis in the previous fix covered a large asset with a short chat, leaving the long-chat input and redraw paths exposed.

Keep the live draft in the composer during input. Commit the latest draft after a pause or at the existing navigation and save boundaries. Reuse unchanged Markdown output across editor updates. Preserve the existing visual layout, conversation separation, draft recovery, and active assistant controls.
