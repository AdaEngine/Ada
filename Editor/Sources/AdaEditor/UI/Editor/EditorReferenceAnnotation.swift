@_spi(AdaEngine) import AdaEngine
@_spi(AdaEngine) import AdaUI
import Observation

struct EditorReferenceAnnotation: View {
    let group: EditorReferenceGroup
    let showsName: Bool
    let font: Font
    let open: (EditorSourceReference) -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        if group.locations.isEmpty {
            label.allowsHitTesting(false)
        } else {
            ContextMenuButton(items: items) { label }
                .buttonStyle(EditorPickerRowButtonStyle(theme: theme, cornerRadius: 3))
                .accessibilityIdentifier("AdaEditor.ReferenceCount.\(group.name)")
        }
    }

    private var label: some View {
        Text(showsName ? "\(group.name) · \(countLabel)" : countLabel)
            .font(font)
            .foregroundColor(theme.editorColors.muted)
            .lineLimit(1)
            .padding(.horizontal, 3)
    }

    private var countLabel: String {
        let count = group.locations.count
        if EditorLocalization.shared.language == .russian {
            let last = count % 10
            let lastTwo = count % 100
            if (11...14).contains(lastTwo) {
                return L10n.text("\(count) references")
            }
            if last == 1 {
                return L10n.text("\(count) reference")
            }
            if (2...4).contains(last) {
                return L10n.text("\(count) references (few)")
            }
        } else if count == 1 {
            return L10n.text("\(count) reference")
        }
        return L10n.text("\(count) references")
    }

    private var items: [ContextMenuCommand] {
        let groups = Dictionary(grouping: group.locations) { $0.projectPath ?? $0.filePath }
        var result: [ContextMenuCommand] = [
            .init(title: "\(group.name) · \(countLabel)", isHeading: true)
        ]
        for path in groups.keys.sorted() {
            result.append(.init(title: path, isHeading: true))
            let locations = groups[path, default: []].sorted {
                ($0.range.start.line, $0.range.start.character) < ($1.range.start.line, $1.range.start.character)
            }
            for location in locations {
                let display = Self.display(location)
                result.append(.init(
                    title: display.title, font: font, highlightedText: display.highlight, action: { open(location) }
                ))
            }
        }
        return result
    }

    private static func display(_ reference: EditorSourceReference) -> (title: String, highlight: Range<Int>?) {
        let position = reference.range.start
        let prefix = "\(position.line + 1):\(position.character + 1)  "
        guard let line = reference.sourceLine else {
            return (prefix, nil)
        }
        let characters = Array(line)
        let start = min(characters.count, max(0, position.character))
        let end = max(start, min(characters.count, reference.range.end.character))
        var excerptStart = max(0, start - 10)
        while excerptStart < start, characters[excerptStart].isWhitespace { excerptStart += 1 }
        let excerptEnd = min(characters.count, max(end, start + 18))
        let leading = excerptStart > 0 && !characters[..<excerptStart].allSatisfy(\.isWhitespace) ? "…" : ""
        let trailing = excerptEnd < characters.count ? "…" : ""
        let offset = prefix.count + leading.count + start - excerptStart
        return (prefix + leading + String(characters[excerptStart..<excerptEnd]) + trailing, offset..<(offset + end - start))
    }
}

/// Keep menus alive while only the placement rectangles change. Scrolling
/// across a row boundary changes the visible IDs and updates the list.
@MainActor
@Observable
final class EditorReferencePositions {
    let invalidation = LayoutInvalidation()
    private(set) var visibleIDs: [Int] = []
    @ObservationIgnored private(set) var frames: [Int: Rect] = [:]

    func update(_ placements: [TextEditorLineAnnotationPlacement]) {
        frames.removeAll(keepingCapacity: true)
        var ids: [Int] = []
        ids.reserveCapacity(placements.count)
        for placement in placements where placement.isFullyVisible {
            frames[placement.id] = placement.bounds
            ids.append(placement.id)
        }
        if ids != visibleIDs { visibleIDs = ids }
        invalidation.invalidateGeometry()
    }
}

struct EditorReferenceAnnotations: View {
    let groups: [EditorReferenceGroup]
    let positions: EditorReferencePositions
    let font: Font
    let open: (EditorSourceReference) -> Void

    private let sharedLines: Set<Int>

    init(groups: [EditorReferenceGroup], positions: EditorReferencePositions, font: Font, open: @escaping (EditorSourceReference) -> Void) {
        self.groups = groups
        self.positions = positions
        self.font = font
        self.open = open
        var seen: Set<Int> = []
        var shared: Set<Int> = []
        for group in groups {
            let line = group.declaration.start.line
            if !seen.insert(line).inserted { shared.insert(line) }
        }
        sharedLines = shared
    }

    var body: some View {
        let ids = positions.visibleIDs.filter { groups.indices.contains($0) }
        EditorReferenceAnnotationLayout(positions: positions, ids: ids)(invalidation: positions.invalidation) {
            ForEach(ids, id: \.self) { id in
                let group = groups[id]
                EditorReferenceAnnotation(
                    group: group,
                    showsName: sharedLines.contains(group.declaration.start.line),
                    font: font,
                    open: open
                )
            }
        }
    }
}

private struct EditorReferenceAnnotationLayout: Layout {
    let positions: EditorReferencePositions
    let ids: [Int]

    func sizeThatFits(_ proposal: ProposedViewSize, subviews _: Subviews, cache _: inout Void) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        for (index, id) in ids.enumerated() where subviews.indices.contains(index) {
            guard let frame = positions.frames[id] else { continue }
            let point = Point(bounds.minX + frame.minX + 10, bounds.minY + frame.minY + 10)
            var proposal = ProposedViewSize.zero
            proposal.width = min(frame.width, max(0, bounds.width - 20 - frame.minX))
            proposal.height = frame.height
            subviews[index].place(at: point, anchor: .topLeading, proposal: proposal)
        }
    }
}
