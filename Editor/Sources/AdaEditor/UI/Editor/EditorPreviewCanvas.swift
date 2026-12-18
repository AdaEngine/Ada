@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Observation

@MainActor @Observable
final class EditorPreviewCanvas {
    enum Placement { case inline, expanded, detached }

    private(set) var placement = Placement.inline
    private(set) var settings = EditorPreviewControls()
    private(set) var interactiveView: UIView?
    var issue: String? { failure ?? context?.diagnostics.last?.message }
    private var failure: String?
    @ObservationIgnored private var context: UIBindingContext?
    @ObservationIgnored private var snapshot: AdaScriptPreviewSnapshot?
    @ObservationIgnored private var artifact: EditorAdaScriptPreviewArtifact?
    @ObservationIgnored private var project: URL?
    @ObservationIgnored private var documents: [String: EditorPreviewControls] = [:]
    @ObservationIgnored private weak var window: UIWindow?
    @ObservationIgnored private var currentID: String?
    @ObservationIgnored private var previousPlacement = Placement.inline

    func select(_ id: String) {
        guard id != currentID else {
            return
        }
        stop()
        currentID = id
        settings = documents[id] ?? EditorPreviewControls()
        documents[id] = settings
    }

    func stop() {
        dock()
        placement = .inline
        artifact = nil
        snapshot = nil
        project = nil
        currentID = nil
        clear()
    }

    private func clear() {
        context?.invalidate()
        context = nil
        interactiveView = nil
        settings.isInteractive = false
        failure = nil
    }

    func load(_ candidate: EditorAdaScriptPreviewArtifact, in root: URL) throws {
        if settings.isInteractive {
            try replace(candidate, in: root, preserving: true)
        }
        artifact = candidate
        project = root
    }

    func toggleInteraction() {
        if settings.isInteractive {
            clear()
        } else if let artifact, let project {
            do {
                try replace(artifact, in: project, preserving: false)
            } catch {
                failure = String(describing: error)
            }
        } else {
            settings.isInteractive = true
        }
    }

    func reset() {
        guard let artifact, let project, settings.isInteractive else {
            return
        }
        do {
            try replace(artifact, in: project, preserving: false)
        } catch {
            failure = String(describing: error)
        }
    }

    private func replace(_ candidate: EditorAdaScriptPreviewArtifact, in root: URL, preserving: Bool) throws {
        let next = candidate.snapshot
        var restored: UIBindingContext?
        if preserving, let snapshot, let artifact, let context {
            restored = try next.restoredContext(
                from: snapshot, context: context, sources: candidate.sources, previousSources: artifact.sources
            )
        }
        let model = restored ?? UIBindingContext(values: next.values)
        let view = try next.makeView(project: root, sources: candidate.sources, interactive: model)
        context?.invalidate()
        context = model
        snapshot = next
        if restored != nil, let mounted = interactiveView as? UIContainerView<AnyView> {
            mounted.updateRootView(view)
        } else {
            interactiveView = UIContainerView(rootView: view)
        }
        settings.isInteractive = true
        failure = preserving && restored == nil ? L10n.tr("Preview state reset") : nil
    }

    func expand() {
        placement = placement == .expanded ? .inline : .expanded
    }

    @ObservationIgnored private weak var owner: EditorWorkbenchViewModel?

    func detach<Content: View>(owner: EditorWorkbenchViewModel, @ViewBuilder content: () -> Content) {
        #if !os(iOS)
        guard placement != .detached, let manager = UIWindowManager.shared else {
            return
        }
        self.owner = owner
        previousPlacement = placement
        placement = .detached
        let configuration = UIWindow.Configuration(
            title: L10n.tr("Preview"),
            frame: Rect(x: 0, y: 0, width: 900, height: 760),
            minimumSize: Size(width: 320, height: 260),
            mode: .windowed,
            chrome: .standard,
            background: .opaque(EditorThemeColors.dark.background),
            showsImmediately: false,
            isResizable: true
        )
        let panel = content()
        let next = manager.spawnWindow(configuration: configuration) {
            panel.theme(.adaEditor)
        }
        next.allowsDocumentClose = { [weak self] in
            self?.returnToEditor()
            return true
        }
        window = next
        next.showWindow(makeFocused: true)
        #endif
    }

    private func returnToEditor() {
        guard placement == .detached else {
            return
        }
        window = nil
        placement = previousPlacement
        if let owner, let id = owner.loadedPreview?.documentID, owner.activeDocumentID != id, owner.storedDocument(id: id) != nil {
            owner.selectDocument(id: id)
        }
        owner = nil
    }

    func dock() {
        let previous = window
        returnToEditor()
        previous?.close()
    }
}

struct EditorPreviewDeviceBar: View {
    let settings: EditorPreviewControls
    let width: Float
    let available: Size
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                EditorEnumField(
                    cases: EditorPreviewControls.devices,
                    selection: Binding(get: { settings.preset }, set: { settings.choose($0) }),
                    accessibilityID: "AdaEditor.Preview.Device",
                    compact: true,
                    leadingSymbol: settings.phone ? "\u{E32C}" : "\u{E30A}"
                )
                .frame(width: width < 360 ? 112 : 138)
                .editorCommandHelp("Preview Device")
                if width >= 510 { dimensions }
                EditorCanvasButton(symbol: "\u{E1C1}", title: "Rotate preview", action: settings.rotate)
                Spacer(minLength: 0)
                if width >= 360 { zoomTools }
            }
            if width < 360 || (width < 510 && settings.preset == "Custom size") {
                HStack(spacing: 4) {
                    if settings.preset == "Custom size" { dimensions }
                    Spacer(minLength: 0)
                    if width < 360 { zoomTools }
                }
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(theme.editorColors.surface)
    }

    private var dimensions: some View {
        HStack(spacing: 3) {
            dimension(true)
            Text("×").font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
            dimension(false)
        }
    }

    private func dimension(_ horizontal: Bool) -> some View {
        EditorNumericField(
            title: L10n.tr(horizontal ? "Width" : "Height"),
            value: String(Int(horizontal ? settings.device.width : settings.device.height)),
            rule: .init(kind: .integer, minimum: 128, maximum: 8192, step: 1),
            identity: horizontal ? "preview.width" : "preview.height",
            preferredHeight: 28,
            commit: { text in
                guard let value = Float(text), value.isFinite, (128...8192).contains(value) else {
                    throw EditorNumericField.Rejection("128…8192")
                }
                settings.preset = "Custom size"
                if horizontal { settings.device.width = value } else { settings.device.height = value }
                settings.fits = true
            }
        )
        .frame(width: 56, height: 28)
    }

    private var zoomTools: some View {
        let scale = settings.scale(in: available)
        return HStack(spacing: 3) {
            EditorCanvasButton(symbol: "\u{E15B}", title: "Zoom out") { settings.adjust(scale - 0.1) }
                .disabled(scale <= 0.02)
            Button(action: {
                settings.zoom = 1
                settings.fits.toggle()
            }) {
                Text((settings.fits ? L10n.tr("Fit") + " " : "") + "\(Int((scale * 100).rounded()))%")
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .frame(width: 82, height: 26)
            }
            .buttonStyle(EditorFieldButtonStyle(theme: theme))
            .editorCommandHelp(settings.fits ? "Actual size" : "Fit")
            .accessibilityLabel(L10n.tr(settings.fits ? "Actual size" : "Fit"))
            EditorCanvasButton(symbol: "\u{E145}", title: "Zoom in") { settings.adjust(scale + 0.1) }
                .disabled(scale >= 4)
        }
    }
}

struct EditorCanvasButton: View {
    let symbol: String
    let title: String
    var selected = false
    var shortcut: String?
    let action: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Text(verbatim: symbol)
                .font(AdaEditorMaterialSymbolFont.font(size: AdaEngineStyleLayoutSpec.usesCompactWorkspace ? 18 : 16))
                .foregroundColor(selected ? theme.editorColors.controlInfo : theme.editorColors.text)
                .frame(width: 26, height: 26)
                .background(RoundedRectangleShape(cornerRadius: 4).fill(selected ? theme.editorColors.blue.opacity(0.24) : .clear))
        }
        .buttonStyle(EditorFieldButtonStyle(theme: theme))
        .accessibilityLabel(L10n.tr(title))
        .accessibilityIdentifier("AdaEditor.Preview." + title)
        .editorCommandHelp(title, shortcut: shortcut)
    }
}

struct EditorDeviceCanvas: View {
    let canvas: EditorPreviewCanvas
    let view: UIView
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { proxy in
            let settings = canvas.settings
            let width = proxy.size.width
            let wrap = width < 360 || (width < 510 && settings.preset == "Custom size")
            let available = Size(width: width, height: max(1, proxy.size.height - (wrap ? 102 : 70)))
            VStack(spacing: 0) {
                EditorPreviewDeviceBar(settings: settings, width: width, available: available)
                    .frame(height: wrap ? 74 : 42)
                screen(settings, available: available)
                    .frame(width: width, height: available.height)
                    .background(theme.editorColors.surfaceElevated)
                HStack(spacing: 4) {
                    Text(canvas.issue ?? L10n.tr(settings.isInteractive ? "Isolated preview" : "Static preview"))
                        .foregroundColor(canvas.issue == nil ? theme.editorColors.muted : theme.editorColors.controlWarning)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(Int(settings.device.width)) × \(Int(settings.device.height))")
                        .foregroundColor(theme.editorColors.muted)
                }
                .font(.system(size: 11))
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(theme.editorColors.surface)
            }
        }
    }

    private func screen(_ settings: EditorPreviewControls, available: Size) -> some View {
        let zoom = settings.scale(in: available)
        let size = settings.device
        let radius: Float = settings.phone ? 32 * zoom : 5
        let width = size.width * zoom
        let height = size.height * zoom
        return ScrollView([.horizontal, .vertical], showsIndicators: true) {
            EditorPreviewSurface(
                previewView: canvas.interactiveView ?? view,
                zoom: zoom,
                isInteractive: settings.isInteractive,
                contentSize: size
            )
            .frame(width: width, height: height)
            .background(theme.editorColors.background)
            .mask(RoundedRectangleShape(cornerRadius: radius))
            .overlay {
                RoundedRectangleShape(cornerRadius: radius)
                    .stroke(theme.editorColors.border, lineWidth: settings.phone ? 5 : 1)
                    .allowsHitTesting(false)
            }
            .overlay {
                if settings.phone {
                    RectangleShape()
                        .stroke(theme.editorColors.controlInfo.opacity(0.45), lineWidth: 1)
                        .padding(.vertical, 30 * zoom)
                        .allowsHitTesting(false)
                }
            }
            .padding(12)
            .frame(width: max(width + 24, available.width), height: max(height + 24, available.height))
        }
        .mask(RectangleShape())
    }
}
