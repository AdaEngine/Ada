# Playground debug FPS implementation plan

Define a debug shell mode in the existing WebUI build. In Play, the preview
client requests FPS on the load request and validates the returned number
through its existing source, origin, revision, and ready checks. The fixed
Player samples completed scene callbacks and sends two measurements per
second or fewer. Visibility and new load requests reset the sample. The
existing Play status badge owns the presentation and remains non-interactive.

Use the real local exported Player for the regression. Keep the release
build default, test the old Player fallback and verify Stop/restart,
visibility, reduced cadence, and narrow EN/RU layouts. Run the existing
preview protocol tests and localization checks. Document the debug build
command and explain scene cadence in Studio Web, linked from the existing
README and browser guide. Perform independent review of the final code and
runtime evidence.
