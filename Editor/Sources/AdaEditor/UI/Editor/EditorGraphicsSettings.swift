@_spi(AdaEngine) import AdaEngine

struct EditorGraphicsSettings: View {
    let model: EditorSettingsWindowViewModel
    @Environment(\.theme) private var theme

    @State private var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.text("3D Scene Quality")).font(.system(size: 13, weight: .bold))
            GeometryReader { frame in
                if frame.size.width >= 520 {
                    HStack(alignment: .top, spacing: 32) {
                        mode.frame(width: 254)
                        VStack(alignment: .leading, spacing: 16) {
                            target.frame(width: 144)
                            details
                        }.frame(width: frame.size.width - 286, alignment: .leading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        mode.frame(width: min(254, frame.size.width))
                        target.frame(width: min(144, frame.size.width))
                        details
                    }
                }
            }
            .frame(height: 285)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .overlay(anchor: .topLeading) {
            if let hovered {
                Text(L10n.tr(hovered))
                    .font(.system(size: 11))
                    .foregroundColor(theme.editorColors.text)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surface))
                    .overlay { RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border, lineWidth: 1) }
                    .offset(x: 0, y: -16)
                    .allowsHitTesting(false)
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.tr(explanation)).font(.system(size: 12))
            Text(L10n.text("This only affects editing. Play and exports use project settings."))
                .font(.system(size: 12))
                .foregroundColor(theme.editorColors.muted)
        }
    }

    private var mode: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("Editing quality")).font(.system(size: 12))
            EditorEnumField(
                cases: SceneViewQuality.Mode.allCases.map(\.rawValue),
                selection: Binding(get: { model.graphics.mode.rawValue }, set: { value in
                    guard let mode = SceneViewQuality.Mode(rawValue: value) else { return }
                    model.graphics.mode = mode
                    model.generalSettingsStatusMessage = ""
                }),
                accessibilityID: "AdaEditor.Graphics.Mode",
                labels: [
                    "Auto": L10n.tr("Auto") + "   " + String(model.graphics.target) + " FPS",
                    "Performance": L10n.tr("Performance") + "   120 FPS",
                    "Balanced": L10n.tr("Balanced") + "   60–90 FPS",
                    "Cinematic": L10n.tr("Cinematic") + "   100%"
                ],
                localizesValues: false
            )
            .frame(maxWidth: .infinity)
            .onHover { hovered = $0 ? "This only affects editing. Play and exports use project settings." : nil }
        }
    }

    private var target: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("Target FPS")).font(.system(size: 12))
            EditorEnumField(
                cases: ["60", "90", "120"],
                selection: Binding(get: { String(model.graphics.target) }, set: { value in
                    if let rate = Int(value), model.graphics.mode == .auto {
                        model.graphics.target = rate
                        model.generalSettingsStatusMessage = ""
                    }
                }),
                accessibilityID: "AdaEditor.Graphics.Target",
                localizesValues: false
            )
            .frame(maxWidth: .infinity)
            .disabled(model.graphics.mode != .auto)
        }
        .onHover { hovered = $0 ? explanation : nil }
    }

    private var explanation: String {
        switch model.graphics.mode {
        case .auto: "Auto adjusts resolution during navigation and restores full detail when you stop."
        case .balanced: "Balanced targets 60–90 FPS at 75–100% resolution. Choose Auto to adjust the target."
        case .performance: "Performance targets 120 FPS at 50–75% resolution. Choose Auto to adjust the target."
        case .cinematic: "Cinematic keeps full resolution even in motion. Choose Auto to adjust the target."
        }
    }
}
