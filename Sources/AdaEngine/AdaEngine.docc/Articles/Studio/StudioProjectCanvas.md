# Project Canvas

Create a separate board for each part of your game.

## Create and open a board

In the desktop Studio project navigator, choose **New File**, then **Canvas**. Name the board
`Lighthouse`. Studio creates `Lighthouse.canvas` in the selected folder and opens it in a document
tab. Open the file again from the navigator to return to its existing tab.

Create a second board named `Lighting` and open a scene. You can switch between
`Lighthouse.canvas`, `Lighting.canvas` and the scene from the workbench tab bar.

## Add ideas and project files

Choose **Add to Canvas** at the bottom of the board. Add **Text** or **Table**
and type directly in its card. Drag the card by its heading to move it. To move around the
board, turn on the hand tool or drag with the middle mouse button.

Choose **Image**, **Video**, **Audio**, **3D model**, or **Scene** to create an empty
card. Select it and choose **Choose Asset** to attach an existing file. **Document** finds
a text file, and **From Project Assets** searches across file types. Choose
**Import Assets** to copy files into the project and create cards that refer to them.
Image and 3D model cards show their contents. Drag within a selected model preview to
orbit. Audio cards have a playback button. Use **Open** to open
a card's resource in Studio or play a video in the system's default app.

Use the minus and plus buttons to change scale. Select the percentage to return to
100 percent, or choose **Fit to View** to see all cards.

Select a text card and drag its lower-right handle to resize the card without changing its
font size. The header also has a size menu. Use **Card color** to tint a card, then save the
board to keep its size and tint. Notes from older boards appear as Text cards.

## Generate from a card

In **Add to Canvas**, choose **Image**, **3D model**, or **Scene**. Drag a connection
from the right edge of a text, document, or image card to the left edge of the generation
card. You can connect multiple references and reuse the same card for several outputs.
Use **Link references** in the generation card to add or remove connections from a list.

Select the card to show its controls below the preview. Enter any extra directions,
check the provider and its available settings, and select **Generate**. Image cards use the
configured Studio image provider and accept one image reference. Video and Audio cards show
whether a generation route is available. Model and Scene cards use the Codex account from Agent
Settings. Studio uses the returned AdaScript to build a GLB
under the project's asset folder in `Generated/Canvas`.

Open the full model editor with **Open**. For scenes, choose **Preview** to inspect the draft
with its generated layout, camera, and light in a separate tab. Choose **Save Scene** to
publish and open it as an editable `.ascn` project file. Save the Canvas tab to keep its connections
and output references.

## Save board changes

Add a text card for the lighthouse. On `Lighting.canvas`, add a different text card. The two boards
have independent contents.

Use **Save** for the selected board or **Save All** for all edited documents. Reopen either board
from the project navigator to continue with its own contents. A Canvas file is a project document
that you can include in source control like the other files in your project.

If Studio reports that the file changed on disk, copy any note text you want to keep. Choose
**Reload from Disk**, then confirm **Discard Local Edits and Reload** to open the version on disk.
