# Analysis: Store asset install

- **Result**: ready

The approved Store link supplies a UUID. The existing macOS URL router and host
validation preserve the Store origin and support both cold and warm starts.

Each package kind has an existing installer. Asset bundles validate their
manifest and dependencies and reject conflicting destinations. Add-ons use the
existing tool package validator and leave permission approval in Studio Tools.
Portable templates stage their files in a sibling temporary directory before
publishing the new project.

Legacy listings can be decoded without the new field. Unknown kinds and invalid
packages have a ZIP fallback. The web action uses the existing link, so a client
with the previous handler can still save the archive.

The tests cover package selection and exercise the install route with real
bundle files and a conflicting destination. The Editor Guide documents the
visible behavior.
