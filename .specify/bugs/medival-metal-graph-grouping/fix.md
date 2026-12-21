# Opaque graph geometry grouping

`Model3DDrawPass` now marks opaque shader graphs that use only uniforms and
have no time input as eligible for geometry grouping. The backend still
checks attachment compatibility, resource aliases and each indexed draw.
The producer keeps the separate-encoder path for wireframe, animated,
textured, masked and blended graphs.

The Medival comparison uses the unmodified Valley scene and its fixed
siege scenario. Both Release builds render into a 2048 × 1400 game surface.
