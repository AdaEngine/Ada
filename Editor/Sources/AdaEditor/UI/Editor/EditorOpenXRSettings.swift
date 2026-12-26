@_spi(AdaEngine) import AdaEngine

struct EditorOpenXRSettings: View {
    let model: EditorViewModel
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            option("VR on Android", "Run the project in a headset with OpenXR.", \.enabled, "Enabled")
            HStack(spacing: 12) {
                Text(L10n.text("Headset profile")).font(.system(size: 12)).foregroundColor(theme.editorColors.text)
                Spacer()
                EditorEnumField(
                    cases: ProjectOpenXR.Profile.allCases.map(\.rawValue),
                    selection: Binding(get: { model.projectXR.profile.rawValue }, set: {
                        if let profile = ProjectOpenXR.Profile(rawValue: $0) { model.projectXR.profile = profile }
                    }),
                    accessibilityID: "AdaEditor.OpenXR.Profile",
                    labels: ["quest": "Meta Quest 3 / 3S", "pico": "PICO 4"], localizesValues: false
                )
                .frame(width: 176)
            }
            .padding(.horizontal, 12)
            .disabled(!model.projectXR.enabled)
            option("Hand tracking", "Use hand and finger poses. Pick up controllers to switch back.", \.handTracking, "Hands")
            option("Hand grab", "Grab objects with a pinch or a fist.", \.handGrab, "Grab")
            option("Controller vibration", "Allow the game to send haptic feedback.", \.haptics, "Haptics")
            Text(L10n.text("Changes apply to the next build."))
                .font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                .padding(.horizontal, 12)
        }
    }

    private func option(_ title: String, _ detail: String, _ key: WritableKeyPath<ProjectOpenXR, Bool>, _ id: String) -> some View {
        let available = key == \.enabled || (model.projectXR.enabled && (key != \.handGrab || model.projectXR.handTracking))
        return VStack(alignment: .leading, spacing: 5) {
            Toggle(L10n.tr(title), isOn: Binding(
                get: { available && model.projectXR[keyPath: key] },
                set: { if available { model.projectXR[keyPath: key] = $0 } }
            ))
            .toggleStyle(.editorSettings(colors: theme.editorColors))
            .accessibilityIdentifier("AdaEditor.OpenXR." + id)
            Text(L10n.tr(detail)).font(.system(size: 11)).foregroundColor(theme.editorColors.muted)
                .padding(.horizontal, 12)
        }
        .disabled(!available)
        .opacity(available ? 1 : 0.6)
    }
}
