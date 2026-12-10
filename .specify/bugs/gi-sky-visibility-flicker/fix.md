# Sky visibility flicker fix

The screen-probe resolve blends compatible sky samples with a smaller current-frame weight. Dark regions have a small absolute history-clamp margin in harmonic coefficients so near-zero estimates can still accumulate. The resolve evaluates the sky coefficients along the surface normal and returns to the regular update weight when the change reaches three levels of the linear Sky Visibility view. Out-of-range and invalid history continue through the existing clamp and rejection paths. Bounced RGB keeps its original filter.

The GPU regression constructs Hall A's wall, ceiling and skylight geometry at a fixed camera pose. It checks that dynamic GI is active and that the dark crop contains a sky signal. It counts differences of one displayed level over consecutive frames after settling. The threshold is 1.5% of the compared pixel pairs.
