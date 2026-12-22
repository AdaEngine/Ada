# Window hosting contract

Existing app entry points, `UIWindow` configuration, input bindings and hosting commands continue to work. A standalone window may start hidden and receive programmatic requests before it is visible. Its native owner applies the configuration and carries later event changes back to the same Ada window. A close request runs through the normal close delegate, renderer retirement and last-window policy.

Linux accepts an X11 or Wayland display selection, while automatic selection can report an X11 fallback after a native Wayland setup failure. Android uses a logical window with a replaceable native surface. Browser exports keep the existing mount and loader contracts and pass the same mounted canvas to input and presentation.
