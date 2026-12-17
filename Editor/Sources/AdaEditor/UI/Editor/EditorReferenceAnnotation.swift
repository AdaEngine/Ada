@_spi(AdaEngine) import AdaEngine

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

struct EditorReferenceAnnotationLayout: Layout {
    let placements: [TextEditorLineAnnotationPlacement]

    func sizeThatFits(_ proposal: ProposedViewSize, subviews _: Subviews, cache _: inout Void) -> Size {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: Rect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        for (index, placement) in placements.enumerated() where subviews.indices.contains(index) {
            let frame = placement.bounds
            let point = Point(bounds.minX + frame.minX + 10, bounds.minY + frame.minY + 10)
            var proposal = ProposedViewSize.zero
            proposal.width = frame.width
            proposal.height = frame.height
            subviews[index].place(at: point, anchor: .topLeading, proposal: proposal)
        }
    }
}
