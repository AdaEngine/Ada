# Local inbox hides email addresses on repeat sign-in

- **Slug** local-inbox-repeat-login
- **Source** User report with a screenshot of the Playground development inbox
- **Verdict** Valid
- **Severity** Medium
- **Result**: in-contract

## Reproduction

1. Sign in to the local Playground by email and allow the ten-minute code window to elapse.
2. Open the account page and its test inbox shortcut in a fresh browser session.
3. The inbox shows its title and delivery note, with no email address to reuse.

The running WSL stand retained nine delivery records. All nine were older than ten minutes, and the HTTP inbox response contained zero code rows.

## Cause and repair

The loopback mailbox in `Editor/WebUI/scripts/dev-cloud.py` filters entire records by code age. The address and code have different useful lifetimes. Render the already stored addresses after expiry and explain how to request a fresh code on the account page. Keep the existing code lifetime, authenticated mail delivery, and Identity verification contract. Cover fresh and expired records through the HTTP mailbox handler, including the empty inbox instructions.
