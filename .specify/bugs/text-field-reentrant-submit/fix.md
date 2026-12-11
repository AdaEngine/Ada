# Fix

Guard the adjusted text field's synchronous completion callback against reentry during reconciliation. Keep the existing behavior for failed submits and focus transitions.
