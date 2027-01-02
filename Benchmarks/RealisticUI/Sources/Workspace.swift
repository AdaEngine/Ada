import AdaRender
import AdaText
@_spi(AdaEngine) import AdaUI
import AdaUtils
import Math

func rgb(_ value: Int) -> Color {
    Color(red: Float(value >> 16) / 255, green: Float((value >> 8) & 255) / 255, blue: Float(value & 255) / 255)
}

/// Rebuild the updated section while keeping sibling layers mounted.
@MainActor
final class Revisions {
    var editor: Binding<Int>?
    var caret: Binding<Bool>?
    var project: Binding<Int>?
    var chat: Binding<Int>?
    var status: Binding<Int>?
    var popup: Binding<Int>?
    var hoverEvents = 0
    // Installed only during the untimed GPU smoke checks.
    var recordEditorRow: ((Int) -> Void)?

    func disconnect() {
        editor = nil
        caret = nil
        project = nil
        chat = nil
        status = nil
        popup = nil
    }
}

/// Keep the caret in the text's drawing group so overlapping glyphs keep their paint order.
private struct Caret: View {
    let revisions: Revisions
    let activePane: Bool
    @State private var visible: Bool

    init(revisions: Revisions, activePane: Bool, visible: Bool) {
        self.revisions = revisions
        self.activePane = activePane
        _visible = State(initialValue: visible)
    }

    var body: some View {
        if activePane { revisions.caret = $visible }
        return visible ? rgb(0x74ade8) : Color.clear
    }
}

struct UpdatingSection<Content: View>: View {
    let connect: (Binding<Int>) -> Void
    @ViewBuilder let content: () -> Content
    @State private var revision = 0

    var body: some View {
        connect($revision)
        return content()
    }
}

struct HoverTarget<Content: View>: View {
    let revisions: Revisions
    @ViewBuilder let content: () -> Content
    @State private var hovered = false

    var body: some View {
        content().background(hovered ? rgb(0x2f343e) : .clear)
            .onHover { inside in
                revisions.hoverEvents += 1
                hovered = inside
            }.onTapGesture {}
    }
}

struct Workspace: View {
    let state: Session
    let revisions: Revisions
    var assets: Assets { state.assets }
    var dockHeight: Float { state.height - 64 }
    // GPUI's text_sm is 0.875 rem. Its window rem stays at 16 px during zoom.
    var small: Float { 14 }

    func label(_ value: String, _ color: Int = 0xdce0e5, mono: Bool = false, size: Float? = nil) -> Text {
        Text(verbatim: value)
            .font(Font(fontResource: mono ? assets.mono : assets.ui, pointSize: Double(size ?? small)))
            .foregroundColor(rgb(color)).lineLimit(1)
    }

    func code(_ line: Fixture.Line, size: Float, bold: Bool = false, mono: Bool = true) -> some View {
        var base = TextAttributeContainer()
        base.font = Font(fontResource: mono ? assets.mono : assets.ui, pointSize: Double(size))
        base.foregroundColor = rgb(0xdce0e5)
        var value = AttributedText(line.text, attributes: base)
        for span in line.spans where span[0] < span[1] {
            var run = base
            if bold || span[2] == 0xb477cf {
                run.font = Font(fontResource: mono ? assets.bold : assets.semibold, pointSize: Double(size))
            } else if span[2] == 0x5d636f {
                run.font = Font(fontResource: assets.italic, pointSize: Double(size))
            }
            run.foregroundColor = rgb(span[2])
            let start = line.text.index(line.text.startIndex, offsetBy: span[0])
            let end = line.text.index(start, offsetBy: span[1] - span[0])
            value.setAttributes(run, at: start..<end)
        }
        return Text(value).lineLimit(1).fixedSize(horizontal: true, vertical: false)
    }

    func icon(_ key: String, _ color: Int = 0xa9afbc) -> some View {
        let texture = assets.icons[key]
        return Canvas { context, size in
            context.drawRect(Rect(origin: .zero, size: size), texture: texture, color: rgb(color))
        }.frame(width: 14, height: 14)
    }

    func tools(_ keys: [String]) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                HoverTarget(revisions: revisions) { icon(key).frame(width: 24, height: 24) }
            }
        }
    }

    var title: some View {
        HStack(spacing: 12) {
            label("zed")
            icon("git_branch")
            label("gpui-realistic-ui-bench")
            Spacer()
            tools(["magnifying_glass", "sparkle", "settings"])
            label("AE", 0x1e2227, size: 12).frame(width: 22, height: 22)
                .background(rgb(0x74ade8)).mask(Circle())
        }
        .padding(.leading, 80).padding(.trailing, 12)
        .frame(width: state.width, height: 34).background(rgb(0x23272e))
    }

    var status: some View {
        HStack(spacing: 8) {
            tools(["folder", "git_branch", "magnifying_glass", "terminal", "debug"])
            icon("close", 0xd07277)
            label("3")
            icon("warning", 0xd0a666)
            label("12")
            Spacer()
            label("\(state.row + 1):\(state.column + 1)     Rust     LF", 0xa9afbc)
            tools(["ai_zed", "bell"])
        }
        .padding(.horizontal, 4)
        .frame(width: state.width, height: 30).background(rgb(0x23272e))
    }

    var body: some View {
        VStack(spacing: 0) {
            title.drawingGroup()
            HStack(spacing: 0) {
                UpdatingSection(connect: { revisions.project = $0 }) { project.drawingGroup() }
                pane(0)
                pane(1)
                chat.drawingGroup()
            }.frame(width: state.width, height: dockHeight)
            UpdatingSection(connect: { revisions.status = $0 }) { status.drawingGroup() }
        }.frame(width: state.width, height: state.height).background(rgb(0x1e2227))
        .overlay(anchor: .topLeading) {
            if state.scenario == .typing {
                UpdatingSection(connect: { revisions.popup = $0 }) {
                    completions.offset(
                        x: 344 + Float(state.column) * 9,
                        y: 98 + Float(state.row - state.top + 1) * state.lineHeight
                    ).drawingGroup()
                }
            }
        }
    }

    func pane(_ index: Int) -> some View {
        VStack(spacing: 0) {
            tabs(index).drawingGroup()
            HStack(spacing: 0) {
                HStack(spacing: 4) {
                    label("crates › editor › src › element.rs ›", 0xa9afbc)
                    let breadcrumb = Fixture.Line(
                        text: "impl Element for EditorElement",
                        spans: [[0, 4, 0xb477cf], [5, 12, 0x6eb4bf], [17, 30, 0x6eb4bf]],
                        indent: 0
                    )
                    code(breadcrumb, size: small, mono: false)
                }
                .fixedSize().padding(.leading, 8)
                .frame(width: state.paneWidth - 88, height: 32, alignment: .leading).mask(Rectangle())
                tools(["sparkle", "magnifying_glass", "settings"]).frame(width: 88)
            }.frame(width: state.paneWidth, height: 32).drawingGroup()
            UpdatingSection(connect: { if index == 0 { revisions.editor = $0 } }) {
                editor(index).drawingGroup()
            }
        }
        .frame(width: state.paneWidth, height: dockHeight)
        .background(rgb(0x282c34)).border(rgb(0x181a1f))
        .accessibilityIdentifier("pane-\(index)")
    }

    func tabs(_ index: Int) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(0..<7) { tab in
                    HoverTarget(revisions: revisions) {
                        HStack(spacing: 4) {
                            icon(tab.isMultiple(of: 3) ? "file_code" : "file_rust")
                            label(assets.source.tabs[index][tab], tab == 2 ? 0xdce0e5 : 0xa9afbc)
                            icon("close")
                        }.padding(.horizontal, 8).frame(height: 32)
                    }.background(rgb(tab == 2 ? 0x282c34 : 0x23272e)).border(rgb(0x181a1f))
                }
            }.fixedSize().frame(width: state.paneWidth - 88, height: 32, alignment: .leading).mask(Rectangle())
            tools(["plus", "split", "ellipsis"]).frame(width: 88)
        }.frame(width: state.paneWidth, height: 32).background(rgb(0x23272e))
    }

    private struct EditorRow: Equatable {
        let index: Int
        let line: Fixture.Line
        let width: Float
        let fontSize: Float
        let height: Float
        let selected: Bool
        let caretColumn: Int?
    }

    func editor(_ index: Int) -> some View {
        let top = index == 0 ? state.top : 120
        let height = dockHeight - 64
        let width = state.paneWidth
        let cursor = index == 0 ? state.row : 140
        let column = index == 0 ? state.column : 16
        let rows = (top..<(top + state.lineCount)).map { row in
            EditorRow(
                index: row,
                line: index == 0 ? state.first[row] : assets.source.files[1][row],
                width: width,
                fontSize: state.fontSize,
                height: state.lineHeight,
                selected: (cursor - 2..<cursor).contains(row),
                caretColumn: row == cursor ? column : nil
            )
        }
        return ZStack(anchor: .topLeading) {
            LazyVStack(rows, id: \.index, alignment: .leading, spacing: 0, rowHeight: { $0.height }) { row in
                editorLine(row, index)
            }
            .reusingUnchangedRows()
            .frame(width: width, height: height, alignment: .topLeading).mask(Rectangle())
            Canvas { context, size in
                for mark in 0..<24 {
                    let rect = Rect(x: size.width - 6, y: size.height * Float(mark) / 24, width: 4, height: 2)
                    context.drawRect(rect, color: rgb(mark.isMultiple(of: 5) ? 0xd07277 : 0xd0a666))
                }
                let thumb = Rect(x: size.width - 11, y: size.height * Float(top) / 2000, width: 8, height: 48)
                context.drawRect(thumb, color: rgb(0x3a3f4b))
            }.frame(width: width, height: height).allowsHitTesting(false)
        }.frame(width: width, height: height, alignment: .topLeading)
    }

    private func editorLine(_ input: EditorRow, _ pane: Int) -> some View {
        let row = input.index
        revisions.recordEditorRow?(row)
        let line = input.line
        let height = input.height
        let width = input.width - 64
        let active = input.caretColumn != nil
        return HStack(spacing: 0) {
            label("\(row + 1)", active ? 0xdce0e5 : 0x6b717d, mono: true, size: input.fontSize)
                .frame(width: 52, height: height, alignment: .trailing).padding(.trailing, 12)
                .background {
                    if row % 17 == 3 {
                        rgb(0xd0a666).frame(width: 3, height: height).frame(width: 64, alignment: .leading)
                    }
                }
            ZStack(anchor: .leading) {
                if active { rgb(0x23272e).frame(width: width, height: height) }
                if input.selected {
                    rgb(0x3e4451).frame(width: 260, height: height).offset(x: 32)
                }
                ForEach(0..<line.indent) { level in
                    rgb(0x353a44).frame(width: 1, height: height).offset(x: 2 + Float(level) * 36)
                }
                code(line, size: input.fontSize)
                if let column = input.caretColumn {
                    Caret(revisions: revisions, activePane: pane == 0, visible: pane != 0 || state.caret)
                        .frame(width: 2, height: height).offset(x: Float(column) * 9)
                }
            }.frame(width: width, height: height, alignment: .leading)
        }.frame(width: input.width, height: height, alignment: .leading)
    }
}
