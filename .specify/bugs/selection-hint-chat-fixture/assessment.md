# Selection hint test fixture

## Bug summary
The Studio suite fails at EditorSelectionHintTests.swift line 63 on Windows x64, Swift 6.3.1. This blocks validation of unrelated changes.

## Reproduction
Run AdaEditorPackageTests.xctest --testing-library swift-testing --filter EditorSelectionHintTests --no-parallel from Editor. The colorsAndDrawing test requires the hint and receives nil. The positioning test passes. See .build-tools/032-hint-red.err.

## Root cause
EditorCodeFileView only creates a hint when a writable document supports sending selections to chat. The fixture supplies a writable document but no callback.

## Proposed Remediation
Enable the existing chat capability via a no-op handler in the test fixture.

## Files likely to change
- Editor/Tests/AdaEditorTests/EditorSelectionHintTests.swift

## Tests to add or update
Use the existing colorsAndDrawing test with the chat-enabled fixture. Keep all assertions and the positioning test intact.

## Risks & Considerations
Test setup only. No user behavior changes or documentation impact. No network connection or messages are needed.

## Assessment
- **Verdict**: valid
- **Severity**: medium
- **Result**: in-contract
