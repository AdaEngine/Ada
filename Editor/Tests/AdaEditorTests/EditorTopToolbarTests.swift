@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@Suite("Editor top toolbar")
struct EditorTopToolbarTests {
    @Test("account control stays clear of project search", arguments: [Float(620), 820, 1_024, 1_280, 1_728])
    @MainActor
    func accountControlDoesNotOverlapSearch(width: Float) async throws {
        #if os(macOS) && canImport(SAGAMetal)
        let capture = EditorUISnapshot.enabled ? try EditorUISnapshotRenderer() : nil
        #endif
        prepareRendererIfNeeded()
        let size = Size(width: width, height: AdaEngineStyleLayoutSpec.topToolbarHeight)
        let accountModel = EditorCloudAccount()
        accountModel.accountID = nil
        let container = UIContainerView(
            rootView: EditorTopToolbar(
                project: EditorProjectReference(name: "Example", path: "/tmp/Example"),
                isProjectSwitcherPresented: false,
                isRunDestinationMenuPresented: false,
                viewModel: EditorToolbarViewModel(),
                runDestination: .macOS,
                isRunEnabled: true,
                isStopEnabled: false,
                onToggleRunDestinationMenu: {},
                onToggleProjectSwitcher: {},
                onRun: {},
                onStop: {},
                onDebug: {},
                cloudAccount: accountModel,
                interface: EditorInterfaceState(projectPath: "/tmp/ToolbarLayoutTest"),
                buildTargets: EditorBuildTargetsModel(),
                onOpenCinematic: {},
                onMovieSettings: {}
            )
            .environment(\.metrics, AdaEngineStyleLayoutMetrics(size: size))
        )
        container.frame = Rect(origin: .zero, size: size)
        container.bounds.size = size
        container.layoutIfNeeded()

        let search = try container.uiNode(matching: .accessibilityIdentifier(EditorTopToolbar.searchAccessibilityIdentifier))
        let account = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Toolbar.Account"))
        let interface = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.InterfaceMode"))
        if width >= 1_280 {
            #expect(abs(search.absoluteFrame.midX - width / 2) < 0.5)
        }
        if width < EditorTopToolbar.overflowBreakpoint {
            _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Toolbar.More"))
        }
        #expect(search.absoluteFrame.width >= 120)
        #expect(search.absoluteFrame.maxX + 8 <= account.absoluteFrame.minX)
        #expect(interface.absoluteFrame.maxX + 8 <= search.absoluteFrame.minX)
        #if os(macOS) && canImport(SAGAMetal)
        if let capture, width == 1_280, let output = ProcessInfo.processInfo.environment["ADAEDITOR_CHAT_SNAPSHOTS_OUTPUT"] {
            let directory = URL(fileURLWithPath: output, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try await capture.render(container).writePNG(to: directory.appendingPathComponent("project-toolbar.png"))
        }
        #endif
    }

    @Test("run destination uses a dropdown menu")
    @MainActor
    func runDestinationMenuSelectsDestination() throws {
        prepareRendererIfNeeded()
        var selectedDestination: EditorRunDestination?
        let size = Size(width: 640, height: 320)
        let container = UIContainerView(
            rootView: EditorRunDestinationOverlay(
                isPresented: true,
                selectedDestination: .macOS,
                toolbarHeight: AdaEngineStyleLayoutSpec.topToolbarHeight,
                onDismiss: {},
                onSelect: { selectedDestination = $0 }
            )
        )
        container.frame = Rect(origin: .zero, size: size)
        container.bounds.size = size
        container.layoutIfNeeded()

        #if os(Windows)
        let destination = EditorRunDestination.windows
        #else
        let destination = EditorRunDestination.iPadOS
        #endif
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.RunDestination.\(destination.rawValue)"))
        #expect(selectedDestination == destination)
    }

    @Test("run and stop are compact icon controls")
    @MainActor
    func runAndStopUseCompactIconFrames() throws {
        prepareRendererIfNeeded()
        let size = Size(width: 1_280, height: AdaEngineStyleLayoutSpec.topToolbarHeight)
        let metrics = AdaEngineStyleLayoutMetrics(size: size)
        let container = UIContainerView(
            rootView: EditorTopToolbar(
                project: EditorProjectReference(name: "Example", path: "/tmp/Example"),
                isProjectSwitcherPresented: false,
                isRunDestinationMenuPresented: false,
                viewModel: EditorToolbarViewModel(),
                runDestination: .iPadOS,
                isRunEnabled: true,
                isStopEnabled: false,
                onToggleRunDestinationMenu: {},
                onToggleProjectSwitcher: {},
                onRun: {},
                onStop: {}
            )
            .environment(\.metrics, metrics)
        )
        container.frame = Rect(origin: .zero, size: size)
        container.bounds.size = size
        container.layoutIfNeeded()

        let destination = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.RunDestination.Button"))
        let run = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Toolbar.Run"))
        let stop = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Toolbar.Stop"))
        let projectSwitcher = try container.uiNode(matching: .accessibilityIdentifier(EditorTopToolbar.projectSwitcherAccessibilityIdentifier))
        let projectIcon = try container.uiNode(matching: .accessibilityIdentifier(EditorTopToolbar.projectSwitcherIconAccessibilityIdentifier))

        #expect(destination.absoluteFrame.width == metrics.toolbarRunDestinationWidth)
        let expectedButtonWidth: Float = 30
        #expect(run.absoluteFrame.width == expectedButtonWidth)
        #expect(stop.absoluteFrame.width == expectedButtonWidth)
        #expect(projectIcon.absoluteFrame.minX - projectSwitcher.absoluteFrame.minX <= 12)
        #if os(Windows)
        #expect(projectSwitcher.absoluteFrame.minX == 0)
        #elseif os(macOS)
        #expect(projectSwitcher.absoluteFrame.minX >= metrics.toolbarWindowControlClearance + 8)
        #endif
        #expect(!AdaEngineStyleContent.topToolbarLabels.contains("Hot Reload"))
    }

    #if os(macOS)
        @Test("available updates fit beside the run controls")
        @MainActor
        func updateButtonFitsToolbar() throws {
            prepareRendererIfNeeded()
            EditorUpdateCenter.shared.start()
            NotificationCenter.default.post(name: EditorUpdateBridge.stateChanged, object: nil, userInfo: ["version": "2.0"])
            defer { NotificationCenter.default.post(name: EditorUpdateBridge.stateChanged, object: nil) }
            let size = Size(width: 1_280, height: AdaEngineStyleLayoutSpec.topToolbarHeight)
            let container = UIContainerView(
                rootView: EditorTopToolbar(
                    project: nil,
                    isProjectSwitcherPresented: false,
                    isRunDestinationMenuPresented: false,
                    viewModel: EditorToolbarViewModel(),
                    runDestination: .macOS,
                    isRunEnabled: true,
                    isStopEnabled: false,
                    onToggleRunDestinationMenu: {},
                    onToggleProjectSwitcher: {},
                    onRun: {},
                    onStop: {}
                )
                .environment(\.metrics, AdaEngineStyleLayoutMetrics(size: size))
            )
            container.frame = Rect(origin: .zero, size: size)
            container.bounds.size = size
            container.layoutIfNeeded()
            let update = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Update"))
            let destination = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.RunDestination.Button"))
            #expect(update.absoluteFrame.width > 40)
            #expect(update.absoluteFrame.height == 28)
            #expect(update.absoluteFrame.maxX <= destination.absoluteFrame.minX)
        }
    #endif

    #if os(macOS)
    @Test("Android device and AVD rows have distinct frames and select their own destinations")
    @MainActor
    func androidRowsDoNotOverlap() throws {
        prepareRendererIfNeeded()
        let avd = EditorAndroidTarget(id: "avd:Pixel", name: "Pixel", kind: .emulator, serial: nil, avd: "Pixel", state: "stopped")
        let phone = EditorAndroidTarget(id: "device:USB1", name: "Phone", kind: .device, serial: "USB1", avd: nil, state: "device")
        var selected: String?
        let container = UIContainerView(
            rootView: EditorRunDestinationMenu(
                selectedDestination: .android,
                onSelect: { _ in },
                androidTargets: [avd, phone],
                onSelectAndroid: { selected = $0.id }
            )
        )
        container.frame = Rect(x: 0, y: 0, width: 308, height: 500)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()
        let first = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Android.Target.avd:Pixel"))
        let second = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Android.Target.device:USB1"))
        #expect(first.absoluteFrame.maxY <= second.absoluteFrame.minY)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Android.Target.avd:Pixel"))
        #expect(selected == avd.id)
        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Android.Target.device:USB1"))
        #expect(selected == phone.id)
    }
    #endif

    @MainActor
    private func prepareRendererIfNeeded() {
        guard unsafe RenderEngine.shared == nil else {
            return
        }
        unsafe RenderEngine.configurations.preferredBackend = .headless
        let app = AppWorlds(main: World(name: "EditorTopToolbarTests"))
        RenderWorldPlugin().setup(in: app)
    }
}
