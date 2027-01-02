# Mobile library illustrations and loading artwork

**085 · Visual improvement to 084 · Draft for approval**

[Rendered proposal with the two empty states and two game covers](studio-artwork.png). The proposal uses the actual Studio fonts, the new transparent illustrations and the two local QA covers. Progress values illustrate the layout.

## User Scenarios & Testing

Open Projects on a phone with an empty library, then open an empty Community catalog. The two illustrations should look like a pair at phone size. Start a game over a slow connection and see the same artwork both behind the content and in the clear thumbnail.

## Requirements

- **FR-01** Use the blue rounded play cube for Projects and the blue planet with an orbit for Community. Both sit directly on Studio’s black canvas with the existing spacing. Preserve the localized headings, actions, tab bar, large type and short landscape layout. Search, error, populated and busy states keep their own graphics.
- **FR-02** During native Community file checks, transfer and startup, center-crop a softly blurred version of the game's cover to fill the player background. Dim it more behind text and controls. Keep the central thumbnail sharp, the blue progress bar easy to follow, and the same controls and measured progress as in 084.
- **FR-03** Reuse the same artwork for both layers without an additional network fetch. A missing, failed or delayed cover keeps the existing dark background and placeholder. Never delay play, show a different game's artwork or repeat expensive filtering on each progress update. Keep artwork decorative and outside input and accessibility focus.
- **FR-04** Scope this to the shared mobile Studio library and native Community loader. Preserve game code, storage, network policy, navigation, gameplay, the menu, project preview and desktop behavior.

## Success Criteria

Review Projects and Community on Android in portrait and landscape with standard and enlarged text. Check the titles, action and illustration bounds. Inspect a bright cover, a dark cover and unavailable artwork. Check progress, cancellation, retry and cached replay with local games. Verify both artwork layers disappear on entering play. Check shared Apple layouts on available hosts and report any untested platforms.

## AdaEngine Design

The two generated PNGs replace the small line drawings. Their distinct silhouettes and shared blue highlights preserve the existing visual language. A cover-derived backdrop gives each title its own palette, including games outside the two examples. The editor owns these assets and the presentation. Source images are identified below by SHA-256.

- Projects — f7058a67e679a15321de7cceb8eeaf53cf3f1da3945ce9ab36f728bb36eed331
- Community — 870e2e22ea94abdc543bf81da861a0a0181bc4040da3dd7ec7d2b1afb6279827

**Guide delivery** · Update the existing loading and first-use examples in `Sources/AdaEngine/AdaEngine.docc/Articles/Studio/StudioMobileWorkspace.md` and `StudioAndroidMobile.md` as applicable. Preserve discovery through the Studio topics in `AdaEngine.md`. Verify the local Play example, guide links and offline guide checks.
