# Opaque graph geometry splits Metal render passes

- **Result**: in-contract

Medival's fixed test siege on an Apple M3 Pro completes about 13–17
frames per second with a 2048 × 1400 game surface. SAGA's indexed
grouping trace shows heavy submissions with 212 indexed draws and 120
render and index-validation encoders, even though 109 of the draws are
already grouped. The main 3D producer excludes all Shader Graph
materials from the existing geometry grouping permission. Medival
uses an opaque, texture-free and time-independent Cel graph on its
architecture and units.

The existing Metal indexed grouping contract preserves draw ordering
and applies the same validation, attachment, and resource checks.
Permit the existing path for opaque graph draws with only fixed
graph uniforms. Keep textured, animated, masked, blended and wireframe
graph materials outside this opt-in. Measure the same 2048 × 1400
siege and compare native encoder counts and output frames.
