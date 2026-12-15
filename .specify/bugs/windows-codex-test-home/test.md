# Version rotation on Windows

- **Result**: verified

The original Windows ACP test resolved the host npm launcher after the newest temporary version was removed. It failed in the full editor suite and in isolation. After passing the temporary home, the original assertion resolved the remaining temporary executable. Two Windows ACP runs completed without failures, with 11 passes and four optional integration skips each. Changing the fixture call changed the test file hash, so the recorded Red and separate rebuilt runs are reported explicitly.
