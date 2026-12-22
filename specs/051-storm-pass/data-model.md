# Data model

Shot.interval uses seconds in [0,15), [15,60) or [0,60). Timeline.time wraps for playback. Absolute captures reject out-of-range values. Valley.height is metres relative to the river. Rover pose, tyre contact and camera derive from the same time and valley. Run.frames counts complete frames. Run.duration includes queue drain and must be positive. The immutable capture destination must be new.

FilmFrame carries a contact vector with precipitation, wetness, hull visibility and light visibility. The ship is fixed in valley coordinates. Tyre compression comes from the signed distance behind each axle and the local bed.

The capture clock determines flock pose, wheel emission, old dirt, new dirt and wet streaking. Static particle seeds and bird geometry survive loops. Dirt coordinates are local to the panel or rotating wheel and restored at every seek.
