# Avoid carrying inactive shadow and material paths in Metal forward shading

The regular forward shader includes PCSS blocker search, ray tracing for contact
and distance field shadows, a local shadow atlas lookup, image-based lighting and
parallax mapping. Those paths remain reachable to the compiler when the lighting
uniforms switch them off. In a separate diagnostic player, removing just the
unused paths reduced the main GPU interval without removing the sun, the fill
light or the point lights.

On macOS SAGA Metal, the main render node now selects a specialized variant
only for PCF, no active contact pass, no active distance field, no allocated
local shadow slots and no environment map. The draw must also use a PBR
material without a height texture. Reuse the same distance field data and
environment asset as the uploaded uniforms. Scope the decision to one forward
pass. Motion and other prepasses keep their own configuration. Include the
variant bit in both the normal and shader graph pipeline keys.

The specialization retains the same cascade filter, direct and ambient lighting,
material graph, transparent order, output formats and resolution. A missing
capability or an ineligible draw still uses the general shader. This is an
internal performance fix and introduces no authored setting or workflow change.
The existing user guides need no edits.
