import AdaEngineEmbeddable
import SwiftUI

@main
struct StudioSpatialGame: App {
    @State private var autoOpen = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    @State private var presentation = Presentation()

    var body: some SwiftUI.Scene {
        WindowGroup(id: "home") { Launcher(autoOpen: $autoOpen, presentation: presentation) }
            .windowResizability(.contentSize)
        spatialScene(presentation).visionOSScene { error in
            presentation.issue = String(describing: error)
            presentation.leave(presentation.generation)
        }
    }
}

@MainActor @Observable
final class Presentation {
    var issue: String?
    private(set) var generation = 0
    private(set) var waiting = false
    private var dismissHome: () -> Void = {}
    private var close: () -> Void = {}

    func begin(ready: @escaping () -> Void, exit: @escaping () -> Void) -> Int {
        generation += 1
        issue = nil
        waiting = true
        dismissHome = ready
        close = exit
        return generation
    }

    func ready(_ token: Int) {
        guard token == generation, waiting else {
            return
        }
        waiting = false
        dismissHome()
    }

    func leave(_ token: Int) {
        guard token == generation else {
            return
        }
        close()
        finish(token)
    }

    func finish(_ token: Int) {
        guard token == generation else {
            return
        }
        generation += 1
        waiting = false
        dismissHome = {}
        close = {}
    }
}

struct Launcher: View {
    @Environment(\.openWindow) private var openHome
    @Environment(\.dismissImmersiveSpace) private var closeSpace
    @Binding var autoOpen: Bool
    let presentation: Presentation
    @Environment(\.openImmersiveSpace) private var open
    @Environment(\.dismissWindow) private var dismiss
    @State private var failed = false

    var body: some View {
        VStack(spacing: 20) {
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Game")
                .font(.largeTitle)
            if let issue = presentation.issue { Text(issue).foregroundStyle(.orange).frame(maxWidth: 500) }
            if failed { Text("Could not open the immersive space").foregroundStyle(.orange) }
            if presentation.waiting {
                ProgressView("Loading…")
                Button("Cancel") {
                    presentation.finish(presentation.generation)
                    Task { await closeSpace() }
                }
            } else {
                Button("Play") { Task { await enter() } }
            }
        }
        .padding(44)
        .task { if autoOpen { autoOpen = false; await enter() } }
    }

    private func enter() async {
        guard !presentation.waiting else {
            return
        }
        failed = false
        let token = presentation.begin(ready: { [dismiss] in dismiss(id: "home") }) { [openHome, closeSpace] in
            Task { @MainActor in
                openHome(id: "home")
                await closeSpace()
            }
        }
        let result = await open(id: "game")
        guard token == presentation.generation else {
            return
        }
        switch result {
        case .opened: return
        case .error: failed = true
        default: break
        }
        presentation.finish(token)
    }
}
