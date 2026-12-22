# Tests — screen-probe sky visibility on Metal

- **Result**: verified

The unchanged Metal tests reproduced 0.68235296 of sky on the underside of
the ball (limit 0.2) and 0.8846721 of final sky after six frames of temporal
upscaling (minimum 0.9). A focused run with both fixes passed those two tests
and the coarse open wall, thin slats and opening-edge stability tests. The
unchanged original two tests also passed when run on their own with both
revised shaders. The tests, thresholds and reference images are unchanged.
