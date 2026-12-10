# Starter facing turns over multiple frames

The controller keeps an independent facing angle and steps it along the
shortest arc at up to 10 radians per second. It keeps translation and
camera-relative input responsive and leaves the in-place jog playing while
the body turns. An initial heading comes from the authored rotation.
The starter asset URL advances to prevent cached copies of the previous
controller in newly created projects.
