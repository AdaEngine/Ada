@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math

/// Per-mounted-message parsing cache. Parent reconciliation does not reparse history.
@MainActor
final class EditorAgentMarkdownCache {
    private var source: String?
    private var blocks: [TextMarkdownBlock] = []

    func document(_ text: String) -> [TextMarkdownBlock] {
        guard source != text else {
            return blocks
        }
        blocks = TextMarkdownBlock.parse(text, reusing: blocks)
        source = text
        return blocks
    }
}

struct EditorAgentMarkdown: View {
    let source: String
    var fontSize: Double = 14
    var onAddExcerpt: ((String) -> Void)?
    @State private var cache = EditorAgentMarkdownCache()

    var body: some View {
        EditorAgentMarkdownBlocks(blocks: cache.document(source), fontSize: fontSize, onAddExcerpt: onAddExcerpt)
    }

    /// Agent-authored links may open documents and captures inside the active project.
    static func projectFileURL(for link: URL, in projectURL: URL) -> URL? {
        let path = link.path
        guard link.scheme == nil, link.host == nil, link.query == nil, !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\") else {
            return nil
        }
        let root = projectURL.standardizedFileURL.resolvingSymlinksInPath()
        let file = root.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
        guard file.pathComponents.count > root.pathComponents.count,
              file.pathComponents.starts(with: root.pathComponents),
              ["gif", "jpg", "jpeg", "md", "markdown", "pdf", "png", "txt", "webp"].contains(file.pathExtension.lowercased()),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
            return nil
        }
        return file
    }
}

private struct EditorAgentMarkdownBlocks: View {
    let blocks: [TextMarkdownBlock]
    let fontSize: Double
    let onAddExcerpt: ((String) -> Void)?
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block.content)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ content: TextMarkdownBlock.Content) -> some View {
        switch content {
        case let .text(text):
            styledText(text, excerptAction: onAddExcerpt)
        case let .code(code, language):
            VStack(alignment: .leading, spacing: 6) {
                if let language, !language.isEmpty {
                    Text(verbatim: language)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(theme.editorColors.muted)
                }
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(verbatim: code.hasSuffix("\n") ? String(code.dropLast()) : code)
                        .font(Font.system(size: fontSize - 1).applyingTraits(.code))
                        .foregroundColor(theme.editorColors.text)
                        .textSelection(.enabled)
                        .lineLimit(nil)
                        .fixedSize(horizontal: true, vertical: true)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.background))
            .accessibilityIdentifier("AdaEditor.Agent.Markdown.Code")
        case let .quote(children):
            HStack(alignment: .top, spacing: 10) {
                RectangleShape().fill(theme.editorColors.blue.opacity(0.5)).frame(width: 3)
                AnyView(Self(blocks: children, fontSize: fontSize, onAddExcerpt: onAddExcerpt))
            }
            .accessibilityIdentifier("AdaEditor.Agent.Markdown.Quote")
        case let .table(header, rows):
            let tableRows = [header] + rows
            let columnCount = header.count
            ScrollView(.horizontal, showsIndicators: true) {
                EditorAgentMarkdownTableLayout(columns: max(1, columnCount)) {
                    // Give the layout one subview per cell in row-major order.
                    ForEach(0..<(tableRows.count * columnCount), id: \.self) { index in
                        let rowIndex = index / columnCount
                        let column = index % columnCount
                        let row = tableRows[rowIndex]
                        styledText(column < row.count ? row[column] : AttributedText(""))
                            .padding(8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(rowIndex == 0 ? theme.editorColors.surface : .clear)
                            .overlay { RectangleShape().stroke(theme.editorColors.border, lineWidth: 1) }
                    }
                }
            }
            .accessibilityIdentifier("AdaEditor.Agent.Markdown.Table")
        case .divider:
            RectangleShape().fill(theme.editorColors.border).frame(height: 1)
        }
    }

    private func styledText(_ text: AttributedText, excerptAction: ((String) -> Void)? = nil) -> some View {
        Text(text)
            .font(.system(size: fontSize))
            .foregroundColor(theme.editorColors.text)
            .textSelection(.enabled)
            .textSelectionAction(L10n.text("Add to chat"), perform: excerptAction)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Share each measured row height across columns, including wrapped multi-line cells.
private struct EditorAgentMarkdownTableLayout: Layout {
    let columns: Int
    private let columnWidth: Float = 180

    func sizeThatFits(_ proposal: ProposedViewSize, subviews: Subviews, cache _: inout Void) -> Size {
        Size(width: columnWidth * Float(columns), height: rowHeights(subviews).reduce(0, +))
    }

    func placeSubviews(in bounds: Rect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout Void) {
        let heights = rowHeights(subviews)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for column in 0..<columns {
                let index = row * columns + column
                guard index < subviews.count else { break }
                var cellProposal = ProposedViewSize.unspecified
                cellProposal.width = columnWidth
                cellProposal.height = height
                subviews[index].place(
                    at: Point(bounds.minX + Float(column) * columnWidth, y),
                    anchor: .topLeading,
                    proposal: cellProposal
                )
            }
            y += height
        }
    }

    private func rowHeights(_ subviews: Subviews) -> [Float] {
        var heights: [Float] = []
        for (index, view) in subviews.enumerated() {
            if index % columns == 0 { heights.append(0) }
            var proposal = ProposedViewSize.unspecified
            proposal.width = columnWidth
            heights[index / columns] = max(heights[index / columns], view.sizeThatFits(proposal).height)
        }
        return heights
    }
}
