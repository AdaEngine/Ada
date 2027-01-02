@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorStudioPluginButtonStyle: ButtonStyle {
    let theme: Theme
    let primary: Bool

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.editorColors
        let pressed = configuration.isPressed
        let hovered = configuration.isHighlighted
        let focused = configuration.state.contains(.focused)
        let shape = RoundedRectangleShape(cornerRadius: 4)
        let isTouch = EditorStudioToolsPlatform.usesTouchLayout
        let fill = primary ? colors.blue.opacity(isTouch ? (pressed ? 0.74 : 0.94) : (pressed ? 0.8 : hovered ? 0.67 : 0.52))
            : pressed ? colors.border : hovered ? colors.border.opacity(0.74) : colors.surface
        return configuration.label
            .foregroundColor(colors.text)
            .padding(.horizontal, 8)
            .frame(height: isTouch ? 44 : 32)
            .background(shape.fill(fill))
            .overlay { shape.stroke(focused || primary ? colors.blue : colors.border, lineWidth: focused ? 2 : 1).allowsHitTesting(false) }
            .opacity(configuration.state.isEnabled ? 1 : 0.42)
    }
}

struct EditorStudioCollectionCardStyle: ButtonStyle {
    let theme: Theme
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        let colors = theme.editorColors
        let highlighted = configuration.isHighlighted || configuration.isPressed
        let focused = configuration.state.contains(.focused)
        let shape = RoundedRectangleShape(cornerRadius: 6)
        return configuration.label
            .background {
                shape.fill(colors.surface)
                    .overlay {
                        shape.fill(selected ? colors.blue.opacity(highlighted ? 0.24 : 0.13) : colors.text.opacity(highlighted ? 0.08 : 0))
                    }
            }
            .overlay { shape.stroke(selected || focused ? colors.blue : colors.border, lineWidth: focused ? 2 : 1).allowsHitTesting(false) }
    }
}

struct EditorStudioModelPreview: View {
    let file: URL
    let interactive: Bool
    var showsTouchControls = false
    var resourceRoot: URL?
    var capture: ((Image) -> Void)?
    var onFailure: (() -> Void)?
    @State private var model = EditorModelAssetPreviewModel()
    @State private var camera = EditorModelPreviewCamera()
    @State private var delivered = false
    @State private var readback: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            viewport
            if showsTouchControls { touchControls }
        }
        .onAppear {
            camera.showsGrid = interactive
            camera.showsAxes = interactive
            model.load(path: file.path, resourceRoot: resourceRoot ?? file.deletingLastPathComponent())
        }
        .onDisappear {
            model.cancel()
            readback?.cancel()
            readback = nil
        }
        .onChange(of: interactive) { _, interactive in
            camera.showsGrid = interactive
            camera.showsAxes = interactive
        }
        .onChange(of: model.error) { _, error in if error != nil { onFailure?() } }
        .accessibilityIdentifier("studio.model-preview")
    }

    private var viewport: some View {
        GeometryReader { geometry in
            ZStack {
                if model.asset != nil {
                    EditorModelPreviewViewport(model: model, camera: camera, isInteractive: interactive, onFrameRendered: capture == nil ? nil : completed)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                } else if model.error != nil {
                    Text(L10n.text("Preview unavailable"))
                } else {
                    Text(L10n.text("Loading preview…"))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    @Environment(\.theme) private var theme

    private var touchControls: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L10n.text("Drag to orbit · Pinch to zoom"))
                .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            HStack(spacing: 6) {
                cameraButton("Zoom out", id: "zoom-out") { camera.zoom(by: -2.5) }
                cameraButton("Reset view", id: "reset") { camera.reset() }
                cameraButton("Zoom in", id: "zoom-in") { camera.zoom(by: 2.5) }
            }
            .disabled(model.asset == nil)
        }
    }

    private func cameraButton(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n.tr(title)).font(.system(size: 12)).lineLimit(2)
                .frame(minWidth: 28, maxWidth: .infinity)
        }
        .buttonStyle(EditorStudioPluginButtonStyle(theme: theme, primary: false))
        .accessibilityIdentifier("studio.model-preview." + id)
    }

    private func completed(_ texture: Texture2D) {
        // The first frame can belong to the loading label's provisional layout.
        guard !delivered, readback == nil, texture.height >= 100 else {
            return
        }
        readback = Task {
            defer { if !Task.isCancelled { readback = nil } }
            do {
                let image = unsafe try await RenderEngine.shared.renderDevice.readImage(from: texture)
                try Task.checkCancellation()
                delivered = true
                if let image, !image.data.isEmpty {
                    capture?(image)
                } else {
                    onFailure?()
                }
            } catch is CancellationError {
                return
            } catch {
                delivered = true
                onFailure?()
            }
        }
    }
}
