# Research — Ada Asset Store tab

The existing workbench keeps the Store-selected flag only in the view and renders its button whenever the project is open. The project menu already uses a window-owned router for editor commands. Moving the Store session into the workbench model lets the menu, tab, and standard close command share the same state and avoids adding transient marketplace views to persisted file documents.

The gallery owns its temporary preview and cancellation behavior. Keeping the browse fields with the tab lets the gallery rebuild with the same search and selected result after switching to a file. Rendering a hidden second gallery would keep its focusable controls mounted and would require additional input and accessibility handling.
