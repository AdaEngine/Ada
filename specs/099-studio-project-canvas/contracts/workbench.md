# Workbench and Generation Contracts

## Open and save

**New File → Canvas** creates a valid empty board at the selected project path and activates the file's tab. Project navigator open focuses the tab if the file is already open. Save and Save All persist the matching board. Closing an edited board follows the workbench's dirty document policy. An unsupported version or unreadable file produces a diagnostic without rewriting it.

## Context to output

An output run receives the selected route, edited prompt and resolved linked input snapshot. The route checks supported text, file/media types and counts before calling a provider. The UI shows which input needs adjustment. Approved generation publishes at most one validated result for the active request. Cancellation or failure preserves the previous result. A late prior result cannot modify the current board output.

## Canvas to scene

The scene node can open a saved scene or preview its generated draft. **Save scene** publishes the draft once to a normal project file that opens in a regular scene tab. **Add to Scene** on an existing scene passes the model reference and current revision to normal placement. A revision conflict preserves the current document and gives the user a retry path.
