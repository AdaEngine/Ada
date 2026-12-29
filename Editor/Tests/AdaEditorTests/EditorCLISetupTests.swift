#if os(macOS) || os(Windows) || os(Linux)
@_spi(AdaEngine) import AdaEngine
@_spi(Internal) import AdaUI
import Foundation
import Math
import Testing

@testable import AdaEditor

@MainActor
struct EditorCLISetupTests {
    @Test func standaloneSettingsExposeCLIWithoutAProject() {
        let settings = EditorSettingsWindowViewModel(editorViewModel: nil, selectedSection: .general)
        let pages = settings.pages(in: .general).map(EditorSettingsPage.title)
        #expect(pages.contains("Ada Studio CLI") == (EditorDistribution.current == .standalone))
    }

    @Test func settingsTreeOpensTheCLIPathField() async throws {
        guard EditorDistribution.current == .standalone else {
            return
        }
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            RenderWorldPlugin().setup(in: AppWorlds(main: World(name: "CLISettings")))
        }
        let settings = EditorSettingsWindowViewModel(editorViewModel: nil, selectedSection: .general)
        let container = UIContainerView(rootView: EditorSettingsWindowView(viewModel: settings).theme(.adaEditor))
        container.frame = Rect(x: 0, y: 0, width: 760, height: 520)
        container.bounds.size = container.frame.size
        container.layoutIfNeeded()

        _ = try container.uiTapNode(matching: .accessibilityIdentifier("AdaEditor.Settings.Page.STUDIO CLI"))
        for _ in 0..<10 {
            await Task.yield()
            container.update(1 / 60)
            container.layoutIfNeeded()
        }
        #expect(settings.selectedPage == EditorSettingsPage.studioCLI)
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Executable"))
        _ = try container.uiNode(matching: .accessibilityIdentifier("AdaEditor.Settings.StudioCLI.Check"))
    }

    @Test func installedCLIHasLowerPriorityThanTheSavedPath() async throws {
        let directories = try makeDirectories()
        defer { try? FileManager.default.removeItem(at: directories.root) }
        let installed = try makeExecutable(in: directories.root, name: commandName)
        let executable = try makeExecutable(in: directories.custom, name: commandName)
        let suite = "CLISetupTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let notifications = EditorNotificationCenter()
        let setup = EditorCLISetup(defaults: defaults, notifications: notifications, discover: { installed })

        await setup.workbenchDidOpen(owner: UUID())
        #expect(setup.availability == .found(installed))
        #expect(notifications.notifications.isEmpty)
        #expect(await setup.save(executable.path))
        #expect(setup.availability == .found(executable))
        #expect(!(await setup.save(directories.custom.path)))
        #expect(!(await setup.save(commandName)))
        #expect(!(await setup.save(executable.path + "\0invalid")))
        #expect(setup.savedPath == executable.path)

        let reopened = EditorCLISetup(defaults: defaults, notifications: notifications, discover: { installed })
        await reopened.workbenchDidOpen(owner: UUID())
        #expect(reopened.availability == .found(executable))
        try FileManager.default.removeItem(at: executable)
        await reopened.refresh()
        #expect(reopened.availability == .unavailableOverride)
        #expect(notifications.notifications.first?.title == "Configured Ada Studio CLI is unavailable")
        #expect(await reopened.save(""))
        #expect(reopened.availability == .found(installed))
        #expect(notifications.notifications.isEmpty)
    }

    @Test func workbenchOffersInstallationOnceAndClearsTheResolvedWarning() async throws {
        let directories = try makeDirectories()
        defer { try? FileManager.default.removeItem(at: directories.root) }
        let suite = "CLISetupTests-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let notifications = EditorNotificationCenter()
        let setup = EditorCLISetup(defaults: defaults, notifications: notifications, discover: {
            EditorCLIExecutable.discover(in: ["relative", directories.custom.path])
        })

        let first = UUID()
        let second = UUID()
        await setup.workbenchDidOpen(owner: first)
        await setup.workbenchDidOpen(owner: second)
        #expect(setup.ownsWarning(first))
        #expect(!setup.ownsWarning(second))
        let warning = try #require(notifications.toasts.first)
        #expect(notifications.notifications.count == 1)
        #expect(warning.title == "Ada Studio CLI is not installed")
        #expect(!warning.requestsSystemDelivery)
        #expect(warning.actions.map(\.destination) == [.cliInstall, .cliSettings])
        notifications.dismiss(warning.id)
        await setup.refresh()
        #expect(notifications.toasts.isEmpty)

        let installed = try makeExecutable(in: directories.custom, name: commandName)
        await setup.refresh()
        #expect(setup.availability == .found(installed))
        #expect(notifications.notifications.isEmpty)
        try FileManager.default.removeItem(at: installed)
        await setup.refresh()
        #expect(notifications.notifications.isEmpty)
    }

    #if !os(Windows)
    @Test func versionCheckRunsTheSelectedFileWithVersionArguments() async throws {
        let directories = try makeDirectories()
        defer { try? FileManager.default.removeItem(at: directories.root) }
        let executable = directories.custom.appendingPathComponent(commandName)
        try writeExecutable("""
            #!/bin/sh
            [ "$#" = 3 ] && [ "$1" = --version ] && [ "$2" = --format ] && [ "$3" = json ] || exit 2
            printf '%s\\n' '{"command":"version","ok":true,"cliVersion":"4.2.0"}'
            """, at: executable)

        #expect(await EditorCLIVersionCheck.run(executable: executable) == .version("4.2.0"))
        try writeExecutable("#!/bin/sh\nprintf '%s\\n' 'unrelated tool'\n", at: executable)
        #expect(await EditorCLIVersionCheck.run(executable: executable) == .invalidResponse)
    }

    @Test func failedShellSetupDoesNotPublishAnInstalledCommand() throws {
        let directories = try makeDirectories()
        defer { try? FileManager.default.removeItem(at: directories.root) }
        let launcher = try makeExecutable(in: directories.custom, name: commandName)
        let profile = directories.root.appendingPathComponent(".profile")
        try (EditorCLIInstallation.marker + "\n").write(to: profile, atomically: true, encoding: .utf8)

        #expect(throws: EditorCLIInstallation.InstallationError.self) {
            try EditorCLIInstallation.installPOSIX(launcher: launcher, home: directories.root, environment: [:])
        }
        let installDirectory = directories.root.appendingPathComponent(".local/bin", isDirectory: true)
        #expect(EditorCLIExecutable.discover(in: [installDirectory.path]) == nil)
    }

    @Test func timeoutStopsALauncherThatIgnoresTermination() async throws {
        let directories = try makeDirectories()
        defer { try? FileManager.default.removeItem(at: directories.root) }
        let executable = directories.custom.appendingPathComponent(commandName)
        let marker = directories.custom.appendingPathComponent("still-running")
        try writeExecutable("""
            #!/bin/sh
            trap '' TERM
            (sleep 2; printf 'alive' > still-running) &
            wait
            """, at: executable)

        #expect(await EditorCLIVersionCheck.run(executable: executable, timeout: .milliseconds(500)) == .timedOut)
        try await Task.sleep(for: .seconds(2))
        #expect(!FileManager.default.fileExists(atPath: marker.path))
    }
    #endif

    private var commandName: String {
        #if os(Windows)
        "adastudio.exe"
        #else
        "adastudio"
        #endif
    }

    private func makeDirectories() throws -> (root: URL, custom: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("cli-setup-\(UUID())", isDirectory: true)
        let custom = root.appendingPathComponent("Studio Tools", isDirectory: true)
        try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
        return (root, custom)
    }

    private func makeExecutable(in directory: URL, name: String) throws -> URL {
        let executable = directory.appendingPathComponent(name)
        #if os(Windows)
        let source = try #require(Bundle.main.executableURL)
        try FileManager.default.copyItem(at: source, to: executable)
        #else
        try writeExecutable("#!/bin/sh\nexit 0\n", at: executable)
        #endif
        return executable
    }

    #if !os(Windows)
    private func writeExecutable(_ script: String, at url: URL) throws {
        try (script + "\n").write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }
    #endif
}
#endif
