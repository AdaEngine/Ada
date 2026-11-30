import AdaInput
import AdaText
import AdaUtils
import Math

extension TextViewNode {
    func link(at point: Point) -> String? {
        for line in selectionLayout.textLines {
            for run in line {
                for glyph in run {
                    guard let destination = glyph.attributes.link else { continue }
                    let size = Float(glyph.attributes.font.pointSize)
                    let top = -glyph.penOrigin.y - size * 0.9
                    let left = min(glyph.penOrigin.x, glyph.advanceX)
                    let right = max(glyph.penOrigin.x, glyph.advanceX)
                    if point.x >= left, point.x < right, point.y >= top, point.y < top + size * 1.25 {
                        return destination
                    }
                }
            }
        }
        return nil
    }
    var selectedSourceRange: Range<String.Index>? {
        guard let anchor = selectionAnchor, let head = selectionHead, anchor != head else { return nil }
        return min(anchor, head)..<max(anchor, head)
    }

    func drawSelection(in context: inout UIGraphicsContext) {
        guard selectionEnabled, selectionIsFocused, let range = selectedSourceRange else { return }
        for line in selectionLayout.textLines {
            for run in line {
                for glyph in run {
                    guard let source = glyph.sourceRange, source.overlaps(range) else { continue }
                    let size = Float(glyph.attributes.font.pointSize)
                    context.drawRect(Rect(x: min(glyph.penOrigin.x, glyph.advanceX), y: -glyph.penOrigin.y - size * 0.9,
                        width: max(1, abs(glyph.advanceX - glyph.penOrigin.x)), height: size * 1.25),
                        color: environment.accentColor.opacity(0.28))
                }
            }
        }
    }

    func selectionPointFromRoot(_ point: Point) -> Point {
        let container = owner?.containerView
        let rootPoint = container?.convert(point, from: container?.window) ?? point
        let local = rootPoint - visualAbsoluteFrame().origin
        return Point(x: local.x - drawnTextOffset.x, y: local.y + drawnTextOffset.y)
    }

    func selectionGeometry(for range: Range<String.Index>) -> (bounds: Rect, head: Rect)? {
        let origin = visualAbsoluteFrame().origin + Point(drawnTextOffset.x, -drawnTextOffset.y)
        let extendsForward = selectionHead == range.upperBound
        var bounds: Rect?
        var head: Rect?
        for line in selectionLayout.textLines {
            for run in line {
                for glyph in run {
                    guard let source = glyph.sourceRange, source.overlaps(range) else { continue }
                    let size = Float(glyph.attributes.font.pointSize)
                    let rect = Rect(
                        x: origin.x + min(glyph.penOrigin.x, glyph.advanceX),
                        y: origin.y - glyph.penOrigin.y - size * 0.9,
                        width: max(1, abs(glyph.penOrigin.x - glyph.advanceX)),
                        height: size * 1.25
                    )
                    bounds = bounds?.union(rect) ?? rect
                    if head == nil || extendsForward { head = rect }
                }
            }
        }
        guard let bounds, let head else {
            return nil
        }
        return (bounds, head)
    }

    func closestTextIndex(to point: Point) -> String.Index {
        selectionLayout.fitToSize(frame.size)
        var nearest = selectableText.startIndex
        var bestDistance = (vertical: Float.infinity, horizontal: Float.infinity)
        var rowBaseline: Float?
        var rowDistance: Float = .infinity
        for line in selectionLayout.textLines {
            for run in line {
                for glyph in run {
                    guard let range = glyph.sourceRange else { continue }
                    // Hit the visual row before picking a caret. A short row must
                    // own the blank space to its right.
                    if rowBaseline != glyph.penOrigin.y {
                        rowBaseline = glyph.penOrigin.y
                        let center = -glyph.penOrigin.y - Float(glyph.attributes.font.pointSize) * 0.275
                        rowDistance = abs(point.y - center)
                    }
                    for (x, index) in [(glyph.penOrigin.x, range.lowerBound), (glyph.advanceX, range.upperBound)] {
                        let distance = (rowDistance, abs(point.x - x))
                        if distance < bestDistance {
                            nearest = index
                            bestDistance = distance
                        }
                    }
                }
            }
        }
        return nearest
    }

    func invalidateSelection() {
        invalidateNearestLayer()
        owner?.containerView?.setNeedsDisplay(in: visualAbsoluteFrame())
    }
}
