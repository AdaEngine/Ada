# Mado frame wakeup repair

- **Slug** mado-frame-wake
- **Assessment** [Frame wakeups](assessment.md)
- **Status**: applied

The Windows frame wait now tracks native events handled during or after the previous
update. The Windows timer still determines the deadline when there is no native work.
The Linux loop uses the same distinction and preserves Wayland's compositor redraw
permission. Linux queries Mado for its native fullscreen and maximized states.

The browser requests frames while Mado has a drawable. When a canvas is suspended,
a visibility or input event can still wake the update loop. If a canvas remounts while
GPU retirement is underway, drawable recovery requests the next animation frame.
The Mado loop uses the same browser fallback frame-rate policy as the existing host.

The Windows test posts a key event to an HWND created through Ada and Mado with a
1 Hz pacing policy. The browser test takes the real canvas host off the page, checks
for idle frame callbacks, remounts it, and compares a newly presented frame with the
existing reference image.
