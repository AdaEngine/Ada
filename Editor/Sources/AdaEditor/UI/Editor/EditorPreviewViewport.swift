@_spi(AdaEngine) import AdaEngine
import Observation

@MainActor
@Observable
final class EditorPreviewControls {
    var zoom: Float = 1
    var isInteractive = false
    static let devices = ["Desktop", "Wide screen", "Tablet", "Phone", "Custom size"]
    var preset = "Desktop"
    var device = Size(width: 1280, height: 720)
    var fits = true
    var phone: Bool { preset == "Phone" }
    let split = EditorPreviewResizeState()

    func choose(_ value: String) {
        preset = value
        switch value {
        case "Desktop": device = Size(width: 1280, height: 720)
        case "Wide screen": device = Size(width: 1920, height: 810)
        case "Tablet": device = Size(width: 1024, height: 768)
        case "Phone": device = Size(width: 390, height: 844)
        default: break
        }
        fits = true
    }

    func rotate() {
        device = Size(width: device.height, height: device.width)
        fits = true
    }

    func scale(in available: Size) -> Float {
        guard fits else { return zoom }
        return max(0.02, min(4, (available.width - 32) / device.width, (available.height - 32) / device.height))
    }

    func adjust(_ value: Float) {
        fits = false
        zoom = min(max(value, 0.02), 4)
    }
}

struct EditorPreviewViewport: View {
    let previewView: UIView

    @Environment(\.theme) private var theme
    var settings = EditorPreviewControls()

    var body: some View {
        EditorPreviewSurface(
            previewView: previewView,
            zoom: settings.zoom,
            isInteractive: settings.isInteractive
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .mask(RectangleShape())
        .overlay(anchor: .bottom) {
            controls
                .padding(.bottom, 12)
        }
        .background(theme.editorColors.background)
        .accessibilityIdentifier("AdaEditor.PreviewViewport")
    }

    private var controls: some View {
        HStack(spacing: 2) {
            Button(action: { adjustZoom(by: -0.25) }) {
                Text("\u{E15B}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 15))
                    .frame(width: 26, height: 26)
            }
            .disabled(settings.zoom <= 0.25)
            .accessibilityIdentifier("AdaEditor.PreviewViewport.ZoomOut")

            Button(action: { settings.zoom = 1 }) {
                Text(zoomLabel)
                    .font(.system(size: 10))
                    .frame(width: 46, height: 26)
            }
            .accessibilityIdentifier("AdaEditor.PreviewViewport.ZoomReset")

            Button(action: { adjustZoom(by: 0.25) }) {
                Text("\u{E145}")
                    .font(AdaEditorMaterialSymbolFont.font(size: 15))
                    .frame(width: 26, height: 26)
            }
            .disabled(settings.zoom >= 3)
            .accessibilityIdentifier("AdaEditor.PreviewViewport.ZoomIn")

            Button(action: { settings.isInteractive.toggle() }) {
                Text(settings.isInteractive ? L10n.text("Interactive") : L10n.text("Static"))
                    .font(.system(size: 10, weight: settings.isInteractive ? .bold : .regular))
                    .frame(width: 62, height: 26)
            }
            .accessibilityIdentifier("AdaEditor.PreviewViewport.Interactive")
        }
        .foregroundColor(theme.editorColors.text)
        .padding(.horizontal, 6)
        .frame(height: 32)
        .background(Capsule().fill(theme.editorColors.surfaceElevated.opacity(0.96)))
        .overlay {
            Capsule()
                .stroke(theme.editorColors.border.opacity(0.9), lineWidth: 1)
        }
        .accessibilityIdentifier("AdaEditor.PreviewViewport.Controls")
    }

    private var zoomLabel: String {
        "\(Int((settings.zoom * 100).rounded()))%"
    }

    private func adjustZoom(by delta: Float) {
        let steppedZoom = (settings.zoom * 4 + delta * 4).rounded() / 4
        settings.zoom = min(max(steppedZoom, 0.25), 3)
    }
}
