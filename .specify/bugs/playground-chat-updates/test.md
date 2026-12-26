# Verify Playground chat updates and image attachments

- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

The original reproduction used a 10 MiB asset. A chat edit took 555–760 ms before the fix and under 1 ms after it in the document fixture. Save preparation for that fixture dropped from about 700–800 ms to 19–23 ms. These measurements cover the document operations.

Regression tests cover chat snapshot isolation and invalid drafts, images in saved messages, opening the image by exact file path, missing assets and focus restoration. The initial cases were exercised in Red, Green and Refactor. A later independent check also exercised batched recovery and stream updates.

The Chromium test page used the production assistant and two existing 1024 px prototype images. Both opened visibly. Escape restored focus to the triggering chip. The composer accepted text during the fixture response, and reading older chat entries stayed at the same scroll offset during further updates.
