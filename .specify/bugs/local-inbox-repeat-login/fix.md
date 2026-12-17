# Local inbox repeat sign-in repair

The developer mailbox now lists each email it has received in newest-first order. A record older than ten minutes shows the address and an expiry message. A fresh delivery for that address replaces the previous entry. The mailbox links to the account page and explains how to request a code in the browser being used for sign-in. English and Russian are selected from the mailbox request's preferred language.

The mailbox handler was moved from the launcher to `Editor/WebUI/scripts/dev_inbox.py` so an HTTP test can exercise it independently of PostgreSQL and the Cloud executables. The existing loopback binding, authenticated mail writes, and production sign-in API are retained. The Web development guide now describes the repeat sign-in sequence.

Each delivery is written to a temporary file and atomically replaces the previous record. A mailbox-local lock coordinates replacement with readers, including hosts where an open file handle prevents replacement.
