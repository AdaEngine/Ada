# Windows collaboration session checks

## Mixed session

On 2026-12-10, two locally packaged Ada Studio processes and the Playground JavaScript session client connected to a disposable Ada Cloud relay backed by PostgreSQL and Redis. The two Studio processes used one synthetic account in the local fixture. No live Cloud data was used.

- Studio created the room and showed the code. A second Studio entered that code, supplied a display name, and waited for explicit admission. The Playground client also waited.
- After admission, both guests received the same three project files. The Windows guest created a private session folder, opened the project in its viewer, and published camera presence to the host. A `README.md` saved to the host's fixture appeared in both guests. [Three participants](windows-mixed-participants.png)
- The host removed the Studio guest. The guest displayed the removal reason and its session folder disappeared. The Playground guest stayed in the room and received the end notification when the host ended the session.
- The Playground participant ran the production JavaScript session and transport code in Node. The small-fixture run recorded ordering and file contents.

## Invitation and viewer

- The updated Windows package opened the invite on cold start with a recent project available. The code was filled in, the name remained editable, and explicit Join was required. The English dark theme showed readable inputs and a white text caret. [Invitation](windows-invitation.png)
- The Playground session client hosted the small fixture. After admission, Studio displayed the full 3D viewport with a view-only banner and disabled Save, Run, Terminal and Agent actions. Leaving removed the private session folder. [Viewer](windows-guest-viewer.png)

## Large message reproduction

- The Playground session client delivered 20,974,663 bytes through the real local relay to another Playground client in 54.94 seconds from admission.
- The Windows FoundationNetworking client returned a connection-lost error at the first full data frame. A standalone native socket reproduced the behavior with a 96 KiB binary payload. With WebSocket fragmentation it failed inside FoundationNetworking.
- The WinHTTP Windows adapter passed the standalone round trip with a 96 KiB payload each way, a fragmented inbound WebSocket message and cancellation during an outstanding receive.

## Packaged WinHTTP transfer

- Playground to Studio delivered 20,974,663 bytes in four files. The Windows guest started writing the verified snapshot 53.96 seconds after admission. The subsequent rendered observation showed the full scene and both audio files. Leaving removed the session folder. [Large project in Studio](windows-large-viewer.png)
- Studio to Playground delivered 20,975,023 bytes in six files. The Playground client finished assembling the snapshot 89.21 seconds after admission alongside a Swift build, then 85.50 seconds in a repeat after that build completed. Both runs exceeded the 60-second target.
- The Windows Editor session suites passed 57 tests, the isolated Windows relay regression passed two tests, and WebUI passed all 244 tests. The contribution review gate still has lint and mandatory runtime/platform work outstanding.

## Validation still required

- Complete keyboard, narrow-window and Russian states. macOS remains untested on this host.
- Check the 60-second scene-open target in both directions with the full Playground application and reduce Studio host transfer time. Complete the execution canary, remaining cleanup paths, same-continent camera latency and seven-guest frame-rate measurements, and the explicit Cloud storage before/after comparison.
