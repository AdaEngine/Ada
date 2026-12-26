# Verify assistant notice lifetime

- **Assessment**: ./assessment.md
- **Fix**: ./fix.md
- **Result**: verified

The regression exercises the browser agent loop with a fixture local ChatGPT Plan connection. One turn emits an interruption. During the next connection check and while the new turn runs, the old event exists but its notice is dismissed. After the successful reply, the notice remains hidden and the retained error describes an interruption. Recorded Red, Green and Refactor in the contributor runner. The fixture did not send ChatGPT requests.

Switching conversations during the next connection check interrupts admission before the prompt can be sent in the new conversation.
