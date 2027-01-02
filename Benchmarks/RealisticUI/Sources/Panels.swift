import AdaText
@_spi(AdaEngine) import AdaUI
import AdaUtils
import Foundation

extension Workspace {
    // The file list and its styling are immutable for the life of a workspace.
    private struct FileRow: Equatable {
        let index: Int
        let selected: Bool
    }

    var project: some View {
        let list = assets.source.entries
        let centered = Float(state.selected) * 26 + 13 - dockHeight / 2
        let scroll = state.step > 0 && state.scenario == .navigate
            ? min(max(0, centered), Float(list.count) * 26 - dockHeight) : 0
        let start = Int(scroll / 26)
        let end = min(list.count, Int(ceil((scroll + dockHeight) / 26)))
        let rows = (start..<end).map { FileRow(index: $0, selected: $0 == state.selected) }
        return LazyVStack(rows, id: \.index, alignment: .leading, spacing: 0, rowHeight: { _ in 26 }) { row in
            entry(list[row.index], selected: row.selected)
        }
        .reusingUnchangedRows()
        .frame(width: 280, height: Float(rows.count) * 26).offset(y: Float(start) * 26 - scroll)
        .frame(width: 280, height: dockHeight, alignment: .topLeading)
        .background(rgb(0x23272e)).mask(Rectangle()).accessibilityIdentifier("project")
    }

    private func entry(_ item: Fixture.Entry, selected: Bool) -> some View {
        let inset = 8 + Float(item.depth) * 16
        let color = item.status == 0 ? 0xa1c181 : (item.status <= 2 ? 0xd0a666 : 0xdce0e5)
        return HoverTarget(revisions: revisions) {
            HStack(spacing: 4) {
                if item.folder { icon("chevron_down") } else { Color.clear.frame(width: 14) }
                icon(item.folder ? "folder" : "file_rust")
                label(item.name, color).fixedSize()
                    .frame(width: 236 - inset - (item.error ? 18 : 0), alignment: .leading).mask(Rectangle())
                if item.error { icon("warning", 0xd07277) }
            }
            .padding(.leading, inset).frame(width: 280, height: 26, alignment: .leading)
        }
        .background(selected ? rgb(0x2c3a52) : .clear)
        .border(selected ? rgb(0x74ade8) : .clear)
    }

    var completions: some View {
        VStack(spacing: 0) {
            ForEach(0..<8) { index in
                let pair = assets.source.completions[index]
                let range = [0, min(state.query.count, pair[0].count), 0x74ade8]
                HoverTarget(revisions: revisions) {
                    HStack(spacing: 8) {
                        code(.init(text: pair[0], spans: [range], indent: 0), size: 14, bold: true)
                        Spacer()
                        label(pair[1], 0x6b717d, mono: true, size: 14)
                    }.padding(.horizontal, 8).frame(width: 412, height: 24).mask(Rectangle())
                }.background(index == 0 ? rgb(0x2c3a52) : .clear)
            }
        }
        .padding(4).background(rgb(0x2c313a)).border(rgb(0x3a3f4b))
        .mask(RoundedRectangle(cornerRadius: 6))
        .shadow(color: .black.opacity(0.55), radius: 12, y: 6)
        .accessibilityIdentifier("completions")
    }

    var chat: some View {
        let width = state.chatWidth
        let height = dockHeight - 154
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                label("Refactor layout cache invalidation")
                Spacer()
                tools(["plus", "ellipsis", "settings"])
            }
            .padding(.horizontal, 8).frame(width: width, height: 40).border(rgb(0x181a1f))
            // The final four messages cover this viewport and its overscan at every tested size.
            VStack(spacing: 0) {
                ForEach((state.messages.count - 4)..<state.messages.count) { index in
                    message(at: index, width: width - 24)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, height: height, alignment: .bottomLeading).mask(Rectangle())
            VStack(spacing: 8) {
                label("Message the agent — @ to include context", 0x6b717d)
                    .frame(width: width - 32, height: 48, alignment: .topLeading)
                HStack(spacing: 8) {
                    icon("ai_zed")
                    label("Claude Opus")
                    Spacer()
                    tools(["arrow_up"])
                }.frame(width: width - 32, height: 26)
            }
            .padding(8).background(rgb(0x282c34)).border(rgb(0x3a3f4b))
            .mask(RoundedRectangle(cornerRadius: 6)).padding(8)
        }
        .frame(width: width, height: dockHeight).background(rgb(0x23272e))
        .mask(Rectangle()).accessibilityIdentifier("chat")
    }

    private func paragraph(_ text: String, width: Float) -> some View {
        label(text).lineLimit(nil).lineBreakMode(.byWordWrapping)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
    }

    private func message(at position: Int, width: Float) -> some View {
        let message = state.messages[position]
        let inset: Float = message.user ? 8 : 0
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<message.paragraphs.count) { index in
                    if position == state.messages.count - 1 && index == message.paragraphs.count - 1 {
                        UpdatingSection(connect: { revisions.chat = $0 }) {
                            paragraph(state.messages[position].paragraphs[index], width: width - 2 * inset)
                        }
                    } else {
                        paragraph(message.paragraphs[index], width: width - 2 * inset)
                    }
                }
            }
            .padding(inset).background(message.user ? rgb(0x2c313a) : .clear)
            .border(message.user ? rgb(0x3a3f4b) : .clear)
            if let tool = message.tool {
                HStack(spacing: 6) {
                    icon("tool_terminal")
                    label(tool, 0xa9afbc)
                    Spacer()
                    icon("check", 0xa1c181)
                    icon("chevron_right")
                }.padding(.horizontal, 8).frame(width: width, height: 30).border(rgb(0x3a3f4b))
            }
            if !message.code.isEmpty {
                VStack(spacing: 0) {
                    HStack {
                        label("rust", 0xa9afbc, size: 12)
                        Spacer()
                        tools(["copy"])
                    }.padding(.horizontal, 8).frame(width: width, height: 28).background(rgb(0x23272e))
                    VStack(spacing: 0) {
                        ForEach(0..<message.code.count) { index in
                            code(message.code[index], size: 13).frame(width: width - 16, height: 20, alignment: .leading)
                        }
                    }.padding(8)
                }.background(rgb(0x282c34)).border(rgb(0x3a3f4b)).mask(RoundedRectangle(cornerRadius: 6))
            }
        }.frame(width: width).padding(.vertical, 8).padding(.horizontal, 12)
    }
}
