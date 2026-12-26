# Keep the Playground composer responsive and view sent images

- **Result**: in-contract

A chat edit or assistant message clones and validates the whole project, including decoding unchanged binary assets. A 10 MiB attachment reproduced a 555–760 ms synchronous chat edit on the development machine. Streaming also redraws the app for every text fragment and forces the conversation back to the bottom.

Validate chat-only changes without reprocessing project files. Coalesce streaming redraws and only follow new content when reading at the bottom. Keep the existing composer and image chip design. Resolve sent image chips against the stored project attachment and open them in the same kind of dialog used by the Asset Store. Keep older messages that have only a file path compatible, with an inert chip when the file is absent.
