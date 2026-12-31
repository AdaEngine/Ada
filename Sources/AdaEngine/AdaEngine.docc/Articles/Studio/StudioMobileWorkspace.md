# Edit a game on your phone

Open an AdaScript project, adjust an object, and run the game in Ada Studio Mobile on iPhone or Android.

## Open your project

On the Studio tab, choose **New game** or tap a project. Search filters the list by title.
Studio puts the most recently opened project first. A project gets its own cover when you run its scene.

A project with an editable entry scene opens in **Scene**. If the scene is missing or unreadable,
open **Files** and choose an existing scene, or ask **Ada AI** to help repair the project.
The project menu also contains settings and previous sessions.

On a bottom bar, touch and hold an icon to read its name. Release to dismiss the label.
Tap to switch. On a device with a side bar, use the icons along the outer edge.

## Play a Community game

With an empty project library, tap **New game** below or beside the blue play cube to create a project.
To play someone else's game, switch to **Community**. If the catalog is empty, tap **Refresh** next to the blue planet.
If a search has no matches, use **Clear search** to restore the list.

1. Choose a native game, open its detail page and tap **Play**. Studio checks the release and its files.
   The loading screen shows the cover in the center and a blurred copy in the background.
   Games without a cover use a dark background and a placeholder.
   The download bar counts only the bytes needed for missing or damaged files. Tap **Cancel** to
   return to the game page. If a download fails, check your connection and tap **Try again**.
2. Tap the floating Ada button to open the game menu. **Settings** lets you move the button
   to the other side and switch sound off when the game has its own audio output.
   These settings last until you leave the game.
3. **Resume** continues a solo game at the same point. **Restart** reloads the game.
   In a connected room, the other players keep playing while the menu is open and Restart is unavailable.
4. Choose **Leave game**, then **Play** on the same page. Studio still checks the release online.
   When all cached files are valid, the game can start without showing a download bar.

Games marked **Play in browser** open outside Studio. For Android Back behavior, see
<doc:StudioAndroidMobile>.

## Move an object and check the result

1. Open **Scene**. Choose an object with a Transform in the hierarchy. You can also tap
   an object in the viewport and choose **Properties**. If the panel says **No object selected**,
   tap **Return to scene** to go back to the hierarchy.
2. In **Position**, type a different value in **X** and confirm the edit.
   The viewport reflects the new position. **Undo** restores the original position and
   **Redo** reapplies your edit. Studio saves committed changes with the scene.
3. Switch to **Files** to inspect a script, then return to **Scene**.
   On a wide phone, turn the screen sideways to keep the scene beside its properties.
4. Open **Ada AI** and start a question about the scene. You can switch panels while composing.
   See <doc:StudioMobileAgentTools> for project feedback and attachments.
5. Tap **Play** to run the saved project. Pause to inspect a frame, resume to continue,
   or restart to reset the game. Use **Ask Ada** to capture feedback. Close Play to return to the editor.

Tap **3D** beside **Play** to view the same scene from the 3D editor camera. Tap **2D**
to return to the flat view. This changes the editor view and preserves the scene document.

The Properties panel uses the axes stored by the component. Rotation includes a fourth axis, W,
for the quaternion. Keep incomplete numeric input in the field until you have a valid value.
If another editor or the agent changed the file on disk, Studio blocks a conflicting save.
Review that version before replacing any edits.

## Use both panes on iPhone Duo

Open the device to see the scene beside the assistant. Choose **Files** to browse the project
beside the conversation, or **Scene** to bring back the editing tools. Use **Game preview**
in the expanded assistant workspace to run the game beside the chat.

When the device rests with a horizontal fold, the conversation or scene controls sit above
the fold and the viewport sits below it. Folding and rotating keep the current project,
selection and unsent prompt. On smaller surfaces, switch between the panels with the tab bar.
