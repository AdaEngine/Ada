# Medival Metal geometry and scene preparation

- **Result**: in-contract

Release Product Play on M3 Pro at 2048 × 1400 takes about 53 ms per frame in
the Valley siege. The Metal trace shows repeated splits of the same four
color targets plus depth during animated and transparent geometry. This is
a high severity performance regression against the 16.67 ms frame budget.
Keep ordering, shader inputs, depth, blending, target resolution and effects.
Test an ordered group against individual draws on Metal and repeat the same
siege. Track actual completed game frames independently of display presents.
