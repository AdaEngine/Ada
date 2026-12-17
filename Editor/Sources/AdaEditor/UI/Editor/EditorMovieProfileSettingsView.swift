@_spi(AdaEngine) import AdaEngine
import Foundation

struct EditorMovieProfileSettingsView: View {
    typealias Preset = EditorMovieProfiles.Preset
    typealias Profile = EditorMovieProfiles.Profile

    let viewModel: EditorViewModel
    @State private var profiles = EditorMovieProfiles()
    @State private var selected = "final"
    @State private var width = "3840"
    @State private var height = "2160"
    @State private var fps = "60"
    @State private var message = ""
    @State private var failed = false
    @Environment(\.theme) private var theme

    private var preset: Preset { Preset(rawValue: selected) ?? .final }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            row("Movie profile") {
                EditorEnumField(cases: Preset.allCases.map(\.rawValue), selection: Binding(get: { selected }, set: select),
                                accessibilityID: "AdaEditor.MovieProfile.Preset", labels: ["draft": "Draft", "final": "Final"])
            }
            row("Output format") {
                EditorEnumField(cases: Profile.Format.allCases.map(\.rawValue), selection: value(\.format),
                                accessibilityID: "AdaEditor.MovieProfile.Format",
                                labels: Dictionary(uniqueKeysWithValues: Profile.Format.allCases.map { ($0.rawValue, $0.title) }),
                                localizesValues: false)
            }
            row("Width") { field("Width", $width) }
            row("Height") { field("Height", $height) }
            row("Frame rate") { field("Frame rate", $fps) }
            if profiles[preset].format != .png {
                row("Video quality") {
                    EditorEnumField(cases: Profile.Quality.allCases.map(\.rawValue), selection: value(\.quality),
                                    accessibilityID: "AdaEditor.MovieProfile.Quality", labels: ["standard": "Standard", "high": "High"])
                }
                Toggle(L10n.tr("Keep PNG and WAV files"), isOn: profile(\.keepFrames))
            }
            Toggle(L10n.tr("Record game audio"), isOn: profile(\.audio))
            row("Output folder") { field("Output folder", profile(\.outputFolder)) }
            if profiles[preset].format != .png {
                Text(L10n.tr("Install FFmpeg and ffprobe on PATH, or choose PNG + WAV."))
                    .font(.system(size: 12)).foregroundColor(theme.editorColors.muted)
            }
            Button(action: save) {
                Text(L10n.tr("Save Movie Settings")).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 10).frame(height: 32)
            }.buttonStyle(EditorFieldButtonStyle(theme: theme))
            if !message.isEmpty {
                Text(message).font(.system(size: 12)).foregroundColor(failed ? theme.editorColors.danger : theme.editorColors.text)
            }
        }
        .onAppear {
            do {
                guard let root = viewModel.projectURL else { throw EditorMovieMakerError.noProject }
                profiles = EditorMovieProfiles.resolve(try ProjectSystem.loadProject(at: root), at: root)
                loadNumbers()
            } catch { show(error) }
        }
    }

    private func row<Content: View>(_ label: String, @ViewBuilder control: @escaping () -> Content) -> some View {
        HStack(spacing: 12) {
            Text(L10n.tr(label)).font(.system(size: 13)).foregroundColor(theme.editorColors.text)
            Spacer()
            control().frame(width: 188)
        }
    }

    private func field(_ label: String, _ binding: Binding<String>) -> some View {
        TextField(L10n.tr(label), text: binding)
            .textFieldStyle(PlainTextFieldStyle())
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 6).frame(height: 30)
            .background { RoundedRectangleShape(cornerRadius: 4).fill(theme.editorColors.surfaceElevated) }
            .overlay { adaEditorPanelBorder(theme: theme, cornerRadius: 4) }
    }

    private func profile<T>(_ path: WritableKeyPath<Profile, T>) -> Binding<T> {
        Binding(get: { profiles[preset][keyPath: path] }, set: { profiles[preset][keyPath: path] = $0 })
    }

    private func value<T: RawRepresentable>(_ path: WritableKeyPath<Profile, T>) -> Binding<String> where T.RawValue == String {
        Binding(get: { profiles[preset][keyPath: path].rawValue }, set: {
            if let next = T(rawValue: $0) { profiles[preset][keyPath: path] = next }
        })
    }

    private func loadNumbers() {
        width = String(profiles[preset].width)
        height = String(profiles[preset].height)
        fps = String(profiles[preset].fps)
    }

    private func commitNumbers() throws {
        guard let width = Int(width), let height = Int(height) else { throw EditorMovieMakerError.invalidResolution }
        guard let fps = Int(fps), (1...1000).contains(fps) else { throw EditorMovieMakerError.invalidFPS }
        profiles[preset].width = width
        profiles[preset].height = height
        profiles[preset].fps = fps
    }

    private func select(_ raw: String) {
        do {
            try commitNumbers()
            selected = raw
            loadNumbers()
            message = ""
        } catch { show(error) }
    }

    private func save() {
        do {
            try commitNumbers()
            guard let root = viewModel.projectURL else { throw EditorMovieMakerError.noProject }
            for preset in Preset.allCases { _ = try profiles[preset].configuration(in: root, name: "take", duration: 1) }
            var project = try ProjectSystem.loadProject(at: root)
            project.editor.movieProfiles = profiles
            try ProjectSystem.saveProject(project, at: root)
            failed = false
            message = L10n.tr("Movie settings saved")
        } catch { show(error) }
    }

    private func show(_ error: any Error) {
        failed = true
        message = (error as? EditorMovieMakerError)?.message ?? error.localizedDescription
    }
}
