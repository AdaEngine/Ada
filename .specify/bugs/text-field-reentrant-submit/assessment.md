# Numeric field can re-enter editing completion during reconciliation

- **Result**: in-contract

A real animation Editor test crashes with SIGSEGV after a text field finishes editing. Its completion closure updates the curve binding, triggering synchronous reconciliation. The adjusted text field sees a new revision while the prior edit is still marked focused and calls the completion closure a second time. The nested update exhausts the main stack. The stack shows both calls to TextFieldAdjustmentViewNode.endEditing.

Prevent a reentrant completion while the same field is already ending its edit. Keep the existing behavior for failed submits, focus loss and changes to a field after its edit completes.
