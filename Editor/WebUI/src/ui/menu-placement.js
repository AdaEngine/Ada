/**
 * Where a popup goes. The side depends only on the room around its button, so
 * the popup neither leaves the window nor jumps when its content loads.
 */
export function menuPlacement(anchor, width, align, viewport) {
  const below = viewport.height - anchor.bottom - 14;
  const above = anchor.top - 14;
  const up = below < 320 && above > below;
  const left = align === "end" ? anchor.right - width : anchor.left;
  return {
    left: Math.max(8, Math.min(left, viewport.width - width - 8)),
    maxHeight: up ? above : below,
    ...(up
      ? { bottom: viewport.height - anchor.top + 6 }
      : { top: anchor.bottom + 6 }),
  };
}
