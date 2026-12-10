# Implementation Plan

Render the existing project destinations with a shared React component. Keep the desktop rail instance and place a compact disclosure before the breadcrumb row. Compact CSS releases the rail column and uses the existing theme and breakpoint. The disclosure closes after an action, outside click, Escape, focus leaving, or transition to a desktop viewport. It retains the existing routes, project permissions, and save behavior.

Verify the production browser shell with the WebUI suite and the public repository fixture. Record Red, Green and Refactor on the responsive navigation flow. Exercise compact Russian and English text, touch targets, focus, menu dismissal, navigation, and wide viewport restoration. Test an outside click over the isolated game surface.

Update the existing Ada Studio Web navigation instructions, follow the Editor Guide link, exercise the new menus in Edge, and regenerate and verify the offline guide snapshot.
