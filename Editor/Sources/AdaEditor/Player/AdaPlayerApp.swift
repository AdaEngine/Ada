#if canImport(Network) || os(Windows) || ADA_MIRROR
@_spi(AdaEngine) import AdaEngine
import AdaPlayerConnect
import AdaScriptCompilerCore
import Foundation
import Observation
#if canImport(Darwin)
import Darwin
#endif

#if canImport(UIKit)
    import UIKit
#endif

struct AdaPlayerApp: App {
    init() {
        EditorComponentRegistry.registerBuiltIns()
    }

    private var assetBundle: Bundle? {
        #if ADA_MIRROR
        .editor
        #else
        nil
        #endif
    }

    var body: some AppScene {
        WindowGroup(content: {
            AdaPlayerHomeView().theme(.adaEditor)
        }, assetBundle: assetBundle)
            .windowTitle("Ada Mirror")
            .windowMode(.windowed)
            .minimumSize(width: 320, height: 480)
    }
}

@Observable @MainActor
final class AdaPlayerController {
    let host = PlayerHost()
    @ObservationIgnored var onDeploymentChanged: (@MainActor (Session?) -> Void)?

    final class Session {
        let id = UUID()
        let artifact: EditorAdaScriptProjectBuildArtifact
        let directory: URL
        private(set) var view: EditorAdaScriptProjectRuntimeView
        let controls: EditorGameWindowControls?

        @MainActor init(artifact: EditorAdaScriptProjectBuildArtifact, directory: URL) throws {
            #if os(tvOS)
            let size = artifact.window.size
            let controls = EditorGameWindowControls(projectSize: .init(width: Float(size.width), height: Float(size.height)))
            controls.showsSelectionIndicator = false
            self.controls = controls
            #else
            self.controls = nil
            #endif
            view = try EditorAdaScriptProjectRuntimeView(artifact: artifact, controls: controls, showsControls: false)
            self.artifact = artifact
            self.directory = directory
        }

        @MainActor func resetWindowRuntime(onWorldReady: (@MainActor () -> Void)? = nil) throws {
            view = try EditorAdaScriptProjectRuntimeView(
                artifact: artifact, controls: controls, showsControls: false, onWorldReady: onWorldReady
            )
        }

        deinit {
            try? FileManager.default.removeItem(at: directory)
        }
    }
    var runtime: Session?
    private(set) var startupFailed = false
    private(set) var deviceName = "Ada Mirror"
    private(set) var textScale = 1.0
    private(set) var address: String?
    private(set) var offline = false
    private var logTask: Task<Void, Never>?
    private var logCursor = 0
    private var lifecycleTasks: [Task<Void, Never>] = []

    func watchLifecycle() {
        #if ADA_MIRROR
            AndroidStudioHost.mirrorLifecycle = { [weak self] active in
                if active { self?.start() } else { self?.shutdown() }
            }
        #elseif canImport(UIKit)
            guard lifecycleTasks.isEmpty else {
                return
            }
            lifecycleTasks = [
                Task { [weak self] in
                    for await _ in NotificationCenter.default.notifications(named: UIApplication.didEnterBackgroundNotification).map({ _ in true }) {
                        self?.shutdown()
                    }
                },
                Task { [weak self] in
                    for await _ in NotificationCenter.default.notifications(named: UIApplication.willEnterForegroundNotification).map({ _ in true }) {
                        self?.start()
                    }
                },
            ]
        #endif
    }

    func close() {
        #if ADA_MIRROR
        AndroidStudioHost.mirrorLifecycle = nil
        #endif
        lifecycleTasks.forEach { $0.cancel() }
        lifecycleTasks = []
        shutdown()
    }

    func start() {
        guard logTask == nil else {
            return
        }
        #if os(iOS)
        textScale = Double(UIFontMetrics(forTextStyle: .body).scaledValue(for: 14) / 14)
        #elseif ADA_MIRROR
        textScale = (try? AndroidStudioHost.call("accessibility.font-scale").text).flatMap(Double.init) ?? 1
        #endif
        startupFailed = false
        offline = false
        address = nil
        host.onDeploy = { [weak self] snapshot in
            let prepared = try await Self.prepare(snapshot)
            guard let self, !Task.isCancelled else {
                try? FileManager.default.removeItem(at: prepared.directory)
                throw CancellationError()
            }
            do {
                let session = try Session(artifact: prepared.artifact, directory: prepared.directory)
                self.runtime = session
                self.onDeploymentChanged?(session)
            } catch {
                try? FileManager.default.removeItem(at: prepared.directory)
                throw error
            }
        }
        host.onPair = { [weak self] in
            self?.logCursor = RuntimeLogStore.shared.read(after: Int.max, limit: 1).nextCursor
        }
        host.onStop = { [weak self] in self?.stop() }
        do {
            #if ADA_MIRROR
                let activity = try AndroidStudioHost.call("foreground")
                guard activity.flag == true else { return }
                let name = activity.text ?? "Android"
                deviceName = name
                EditorLocalization.shared.preference = activity.language == "ru" ? .russian : .english
                AndroidStudioHost.refreshInsets()
                if let ip = try? AndroidStudioHost.call("mirror.address").text, !ip.isEmpty {
                    address = ip
                } else {
                    offline = true
                    return
                }
            #elseif canImport(UIKit)
                let name = UIDevice.current.name
            #elseif os(Windows)
                let name = ProcessInfo.processInfo.hostName
                address = name
            #else
                let name = Host.current().localizedName ?? "Ada Mirror"
            #endif
            #if canImport(Darwin)
            address = Self.localAddress()
            #endif
            deviceName = name
            try host.start(name: name)
            #if ADA_MIRROR
            if let port = host.port {
                // A failed NSD registration still permits direct connections.
                _ = try? AndroidStudioHost.call("mirror.publish", text: String(port))
            }
            #endif
        } catch {
            startupFailed = true
            return
        }
        RuntimeLogStore.shared.setEnabled(true)
        logTask = Task { [weak self] in
            #if ADA_MIRROR
            var networkCheck = 0
            #endif
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                guard let self else {
                    return
                }
                #if ADA_MIRROR
                networkCheck += 1
                if networkCheck == 12 {
                    networkCheck = 0
                    let current = try? AndroidStudioHost.call("mirror.address").text
                    if current != self.address {
                        self.restart()
                        return
                    }
                }
                #endif
                guard let pairing = self.host.pairingID else { continue }
                let batch = RuntimeLogStore.shared.read(after: self.logCursor, limit: 100)
                self.logCursor = batch.nextCursor
                do {
                    if batch.dropped > 0 {
                        try await self.host.send(PlayerMessage(.log, text: "[warning] \(batch.dropped) log entries dropped."))
                    }
                    for entry in batch.entries {
                        guard self.host.pairingID == pairing else { break }
                        try await self.host.send(PlayerMessage(.log, text: "[\(entry.level)] \(entry.label): \(entry.message)"))
                    }
                } catch {
                    if !Task.isCancelled, self.host.pairingID == pairing { self.host.disconnect() }
                }
            }
        }
    }

    #if canImport(Darwin)
    private static func localAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let head = list else { return nil }
        defer { freeifaddrs(head) }
        for item in sequence(first: head, next: { $0.pointee.ifa_next }) {
            let interface = item.pointee
            guard String(cString: interface.ifa_name).hasPrefix("en"),
                  interface.ifa_flags & UInt32(IFF_UP) != 0,
                  let address = interface.ifa_addr, address.pointee.sa_family == AF_INET else { continue }
            var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(address, socklen_t(address.pointee.sa_len), &buffer, socklen_t(buffer.count),
                           nil, 0, NI_NUMERICHOST) == 0 {
                return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            }
        }
        return nil
    }
    #endif

    func stop() {
        runtime = nil
        onDeploymentChanged?(nil)
    }

    func restart() {
        shutdown()
        start()
    }

    func shutdown() {
        #if ADA_MIRROR
        _ = try? AndroidStudioHost.call("mirror.stop")
        #endif
        logTask?.cancel()
        logTask = nil
        host.shutdown()
        stop()
    }

    @concurrent private static func prepare(_ snapshot: PlayerProjectSnapshot) async throws -> Prepared {
        let cache = FileManager.default.temporaryDirectory.appendingPathComponent("AdaPlayerSessions", isDirectory: true)
        let directory = try snapshot.install(in: cache)
        do {
            try Task.checkCancellation()
            var project = try ProjectSystem.loadProject(at: directory)
            #if ADA_MIRROR
            project.run.destination = .android
            #elseif os(visionOS)
            project.run.destination = .visionOS
            #endif
            #if os(tvOS)
            try EditorPlayerProjectPackager.validate(project, at: directory, platform: "tvOS")
            #else
            try EditorPlayerProjectPackager.validate(project, at: directory, destination: project.run.destination)
            #endif
            #if os(tvOS) || os(visionOS)
            let allowsNativeEntryView = true
            #else
            let allowsNativeEntryView = false
            #endif
            let context = project.scriptContext(platform: .current)
            let artifact = try EditorAdaScriptProjectBuilder().prepare(
                project: project, at: directory, allowsNativeEntryView: allowsNativeEntryView, context: context
            )
            return Prepared(directory: directory, artifact: artifact)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private struct Prepared: Sendable {
        let directory: URL
        let artifact: EditorAdaScriptProjectBuildArtifact
    }
}

private struct AdaPlayerHomeView: View {
    @State private var controller = AdaPlayerController()

    var body: some View {
        ZStack {
            if let runtime = controller.runtime, controller.host.phase == .running {
                runtime.view.id(runtime.id)
                VStack {
                    HStack {
                        Spacer()
                        Button(action: controller.host.disconnect) {
                            Text(L10n.text("Disconnect"))
                                .font(.system(size: 14 * controller.textScale, weight: .semibold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 48)
                        }
                        .buttonStyle(MirrorButtonStyle())
                        .accessibilityIdentifier("AdaPlayer.Disconnect")
                    }
                    Spacer()
                }
                .padding(12)
            } else {
                MirrorConnectionView(controller: controller)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            controller.watchLifecycle()
            controller.start()
        }
        .onDisappear { controller.close() }
    }
}
#endif
