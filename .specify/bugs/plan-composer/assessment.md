# ChatGPT plan text interrupts the composer

- **Severity**: minor visual regression
- **Result**: in-contract

The screenshot of Create shows the connected plan at the border, a browser-default link and a large vertical gap. In Composer the plan is a paragraph between input and actions. Its fine-print style supplies a negative top margin and a large bottom margin, with no horizontal inset or link treatment. The shared editor uses the same component.

Keep the billing explanation and usage link in the composer footer under FR-004 and FR-007 of 061-local-chatgpt-plan. Preserve the existing send and model controls. Keep the wide layout on one line and wrap the usage information at narrow widths. Test English and Russian, both composer variants, keyboard focus and disconnected state.
