# Isolate Windows discovery in the fixture

Allow the caller of the internal Windows environment builder to supply the same home as the discovery catalog. Existing callers inherit the process home. Only the version-rotation test supplies its temporary root. Path precedence and assertions are unchanged.
