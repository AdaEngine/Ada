# Validation quickstart

Use Windows x64, Swift 6.3.1, Rust 1.100 and the Windows SDK with fxc.
Run `python ada_tool.py doctor --profile studio`, then build the pinned GPUI
checkout with `cargo bench --locked -p gpui_platform --features bench-support --bench realistic_ui --no-run`.
Use the Realistic UI guide for the opt-in Swift build. Run the nine-case smoke check, inspect
the preview and popup, then run a paired editor-scroll comparison and the whole suite.
Confirm the report preserves two opposite orders, all nine rows and raw sample paths.
