# Terrain palette consistency

- **Slug**: terrain-palette-consistency
- **Assessment**: ./assessment.md
- **Result**: applied

Both inspector and terrain dock now use Meshes for generic scene and file models. Textures shares the compact palette and top brush controls. Preview identity includes the resolved folder. Loading, cancellation and empty palettes cannot paint an invalid layer or overwrite an existing one through automatic setup.
