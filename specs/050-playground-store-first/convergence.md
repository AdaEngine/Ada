# Store selection evidence

The 2026-12-19 Ada Asset Store snapshot contains 65 distinct files from 40 free CC0 listings. The initial selection grew by three Kenney sound cues after inspecting the source archive. SpacyLoop was converted to 24 kHz mono PCM. The extra pistol node was disabled on the astronaut rig. Project credits contain the conversions and digest for each imported file.

## Shared HUD selection trial

The same snapshot now includes five more white PNGs from Kenney Game Icons
for a total of 70 files. A single shared instruction derives roles from the
brief before selecting assets. No genre skill supplies a shopping list.
The trial asks for ten HUD roles in two settings. Before the index refresh
seven were unresolved. After the refresh, eight come from the Store.
Slingshot and phase jump remain gaps. Two separate generated PNGs in the
preview illustrate the result. The preview uses a manually derived role
query and does not establish a live provider's choices.

## Local verification

In the isolated 050 checkout based on 730f4f769 plus the 046 creation work, the four selection checks failed on the missing behavior and passed after implementation and refactoring. Run node scripts/check-localization.mjs, node scripts/build.mjs and node --test test/*.test.mjs from Editor/WebUI. The full suite passed 381 tests, including a failed asset transfer, selection of an alternate rig, omission reporting and direct write attempts before and after the authorized edit. The isolation avoids concurrent work changing native schema inputs. The 050 change does not update native schemas.

The local API 4 Web Player ran the six exported projects after ZIP import without a Store connection. Chrome recordings include movement, wins, retries, parkour falls and pursuit losses, captured at 960 × 540 with additional 1440 × 900 screenshots. The real import reported no failed Store file and no runtime diagnostic. Audio was active during Play and stopped after leaving it. Strict adastudio validation passed for all six. Editable packages, recordings and screenshots are in .build-tools/quest-qa/store-games. Credits in the exported ZIP are authoritative.

| Setting | Language | Store files including dependencies | Missing media |
| --- | --- | ---: | --- |
| Forest | ru | 16 | score |
| Ice | en | 16 | battery, score |
| Roofs | ru | 15 | score |
| Lava | en | 14 | score |
| Ruins | en | 14 | score |
| Station | ru | 19 | none |

Guide classification and offline verification passed. DocC 6.3.2 in WSL emitted StudioWeb using the local symbol graphs. The direct browser harness exercises tool implementation and playback. It cannot measure live model choices or first-message latency.

## Open acceptance

SC-004 remains unqualified. The local Cloud check lacks the required services including Identity and AIService. No authenticated matched baseline, twelve-prompt comparison, cold cohort or independent quality signoff is claimed. Keep T005 open until these checks and the contribution gate pass.
