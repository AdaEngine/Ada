# Opening-edge flicker verification

- **Result**: verified

On SAGA Vulkan with an RTX 4070, the unchanged fixture failed before the fix with 56 displayed levels of green-channel variation on the entrance lintel and 42 at the roof opening. The limit was 15 levels in either region. Both assertions passed in Green and Refactor.

An isolated A/B capture at the reported camera pose reduced the largest RGB channel change from 58 to 9 at the door and from 45 to 6 at the roof over 12 frames. Captures used dynamic GI with ambient occlusion disabled. A control fixture with both GI and ambient occlusion disabled stayed unchanged across its fixed frames. Normals at the reported coordinates stayed unchanged.

Eight relevant tests passed in the final Vulkan run, including the opening edges, the previous skylight stability regression, the column silhouette, the outdoor case, the roof response, the moving-box case, camera turning and CORTAO in a room with blocked sky. The full platform matrix was outside this local verification.
