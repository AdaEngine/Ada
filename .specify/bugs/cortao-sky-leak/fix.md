# CORTAO sky-visibility fix

The main 3D pass records each view that samples the resolved dynamic GI. The composite applies scalar CORTAO to the existing indirect light for those views, preserving the main pass's blocked sky and bounced light. Views with ordinary image-based lighting still use bent normals. The view markers reset each frame alongside the retained sky resources.

The `cortaoPreservesDynamicSkyOcclusion` regression renders a closed room with dynamic GI and CORTAO active. Its unoccluded reference and the CORTAO output check distinguish a working fix from disabled lighting. The original GIWalk light settings were restored before comparison.
