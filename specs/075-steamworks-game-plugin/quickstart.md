# Acceptance walkthrough

Use a staged Windows x64 Studio and an AdaScript game. Obtain a matching Steamworks
SDK from Valve. The live portion needs a partner test app and a published achievement.

1. Download the released ZIP, install it with the local ZIP command, and confirm the
   plugin is absent in a second project. Check an invalid update preserves the receipt.
2. Enable Steamworks under Runtime, set the App ID, choose the local SDK folder, and
   reopen the project to confirm setup. Add the example, use the test achievement API
   name, and run Window Play. Observe a Steam-confirmed state.
3. Close Steam and start the same game again. Finish the gameplay goal and inspect
   the unavailable state and Studio Output. Stop and start again to exercise cleanup.
4. Export for Windows, confirm the relative DLL and absence of developer launch files.
   Launch the relocated result through the authorized test branch on a client-only PC.
   Repeat with Steamworks disabled and with the SDK folder temporarily unavailable.
5. Run the package, focused Swift Testing, and documentation checks recorded in the
   contribution report. Independently review the saved Windows and Store evidence.
