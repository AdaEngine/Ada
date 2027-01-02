import AdaCorePipelines
import AdaRender
import AdaText
import Math

/// Rectangularly clipped labels interleaved with background quads and separators.
/// Geometry is appended once, in source order. The regular scissor order remains
/// available to render targets other than the original device-pixel view.
final class UIClippedRows: Sendable {
    struct Slice: Sendable {
        var quads: Range<Int>
        var lines: Range<Int>
        var glyphs: Range<Int>
        var label: Rect
    }

    let original: [Slice]
    let grouped: [Slice]

    private init(original: [Slice], grouped: [Slice]) {
        self.original = original
        self.grouped = grouped
    }

    /// The builder records ranges into a single draw. It is only fed plain
    /// quads, independent line segments and unclipped four-vertex glyphs.
    struct Builder {
        private var original: [Slice] = []
        private var grouped: [Slice] = []
        private var run = Run()

        mutating func finishLabel(_ clip: Rect, in item: borrowing UIDrawData) {
            let slice = Slice(
                quads: (original.last?.quads.upperBound ?? 0)..<item.quadIndexBuffer.count,
                lines: (original.last?.lines.upperBound ?? 0)..<item.lineIndexBuffer.count,
                glyphs: (original.last?.glyphs.upperBound ?? 0)..<item.glyphIndexBuffer.count,
                label: clip
            )
            if slice.quads.isEmpty && slice.lines.isEmpty && slice.glyphs.isEmpty {
                return
            }
            original.append(slice)
            if !run.include(slice, in: item) {
                run.flush(to: &grouped)
                if !run.include(slice, in: item) {
                    // A decorative slice or an empty label still paints its
                    // background and border at the original position.
                    grouped.append(slice)
                }
            }
        }

        mutating func finish(in item: borrowing UIDrawData) -> UIClippedRows? {
            guard item.fontAtlases.count == 1, original.count >= 2 else {
                return nil
            }
            finishLabel(.zero, in: item)
            run.flush(to: &grouped)
            return UIClippedRows(original: original, grouped: grouped)
        }
    }

    /// Match outward rounding in UIDrawPass. Horizontal or vertical limits
    /// may be relaxed only where no glyph reaches the corresponding edge.
    private struct Label {
        let slice: Slice
        let pixels: Rect
        let fitsHeight: Bool
        let fitsLeft: Bool

        init(_ slice: Slice, in item: borrowing UIDrawData) {
            self.slice = slice
            let clip = slice.label
            let x = clip.minX.rounded(.down)
            let y = clip.minY.rounded(.down)
            let endY = clip.maxY.rounded(.up)
            pixels = Rect(x: x, y: y, width: clip.maxX.rounded(.up) - x, height: endY - y)
            var vertical = true
            var left = true
            for index in (slice.glyphs.lowerBound / 6 * 4)..<(slice.glyphs.upperBound / 6 * 4) {
                let p = item.glyphVertexBuffer[index].position
                vertical = vertical && p.w == 1 && -p.y > y + 0.02 && -p.y < endY - 0.02
                left = left && p.x > x + 0.02
            }
            fitsHeight = vertical
            fitsLeft = left
        }
    }

    private struct Run {
        var labels: [Label] = []
        var nextQuadLimit = -Float.infinity

        mutating func include(_ slice: Slice, in item: borrowing UIDrawData) -> Bool {
            let clip = slice.label
            guard labels.count < 64, !slice.quads.isEmpty, !slice.glyphs.isEmpty,
                  let outer = item.clipRect, clip.minX >= outer.minX, clip.maxX <= outer.maxX,
                  clip.minY >= outer.minY, clip.maxY <= outer.maxY,
                  outer.minX >= 0, outer.minY >= 0, outer.maxX <= 65_536, outer.maxY <= 65_536,
                  clip.minY.rounded(.down) >= (labels.last?.pixels.maxY ?? 0),
                  let bottom = orderedBottom(of: slice, in: item) else {
                return false
            }
            let label = Label(slice, in: item)
            labels.append(label)
            nextQuadLimit = max(nextQuadLimit, max(bottom + 1.5, label.pixels.maxY + 0.25))
            return true
        }

        // Quads move past earlier lines and labels. Lines only cross earlier
        // labels. Test the latter segment by segment so an empty border can
        // surround a label without ever painting over it.
        func orderedBottom(of slice: Slice, in item: borrowing UIDrawData) -> Float? {
            for index in (slice.quads.lowerBound / 6 * 4)..<(slice.quads.upperBound / 6 * 4) {
                let p = item.quadVertexBuffer[index].position
                guard p.w == 1, p.x.isFinite, p.y.isFinite, -p.y > nextQuadLimit else {
                    return nil
                }
            }
            var bottom = -Float.infinity
            for i in stride(from: slice.lines.lowerBound, to: slice.lines.upperBound, by: 2) {
                let a = item.lineVertexBuffer[Int(item.lineIndexBuffer[i])]
                let b = item.lineVertexBuffer[Int(item.lineIndexBuffer[i + 1])]
                guard a.lineWidth <= 1, b.lineWidth <= 1,
                      a.position.x.isFinite, a.position.y.isFinite,
                      b.position.x.isFinite, b.position.y.isFinite else {
                    return nil
                }
                let y = min(-a.position.y, -b.position.y)
                let endY = max(-a.position.y, -b.position.y)
                bottom = max(bottom, endY)
                for label in labels.reversed() {
                    let rect = label.pixels
                    if y > rect.maxY + 1.5 { break }
                    guard endY < rect.minY - 1.5 || max(a.position.x, b.position.x) < rect.minX - 1.5
                        || min(a.position.x, b.position.x) > rect.maxX + 1.5 else {
                        return nil
                    }
                }
            }
            return bottom
        }

        mutating func flush(to grouped: inout [Slice]) {
            guard let first = labels.first?.slice, let last = labels.last?.slice else {
                return
            }
            let start = grouped.count
            var fitsHeight = false
            var fitsLeft = false
            for label in labels {
                if let previous = grouped.last, fitsHeight, label.fitsHeight,
                   previous.label.maxX == label.pixels.maxX,
                   previous.label.minX == label.pixels.minX || (fitsLeft && label.fitsLeft) {
                    let index = grouped.count - 1
                    grouped[index].label = previous.label.union(label.pixels)
                    grouped[index].glyphs = previous.glyphs.lowerBound..<label.slice.glyphs.upperBound
                    fitsLeft = fitsLeft && label.fitsLeft
                } else {
                    grouped.append(Slice(quads: 0..<0, lines: 0..<0, glyphs: label.slice.glyphs, label: label.pixels))
                    fitsHeight = label.fitsHeight
                    fitsLeft = label.fitsLeft
                }
            }
            grouped[start].quads = first.quads.lowerBound..<last.quads.upperBound
            grouped[start].lines = first.lines.lowerBound..<last.lines.upperBound
            labels.removeAll(keepingCapacity: true)
            nextQuadLimit = -Float.infinity
        }
    }
}
