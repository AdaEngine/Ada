# Voice state

A signed release is identified by publisher, extension ID, target, version and manifest digest. A project grant covers one release. Consent and language choice are local. Only the supported publisher can supply the speech capability.

A take owns a unique generation, original session, draft and selection, language, release, input cursor, preview and status. Idle → preparing → recording → finishing → idle. Cancel, invalidation and error end the take without draft insertion. A completed take inserts once if the owner and grant remain valid.

The provider accepts ordered mono PCM. A partial hypothesis replaces the previous hypothesis. A commit appends stable words. A replacement supersedes prior words. Finish drains once. No audio, provisional text or debug transcript is persisted.
