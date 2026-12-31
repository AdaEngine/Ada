#if canImport(Network) || os(Windows)
@_spi(AdaEngine) import AdaEngine
import AdaPlayerConnect
import Foundation
#if canImport(Network)
import Network
#endif
import Observation

@Observable @MainActor
final class EditorPlayerSession {
    let browser = PlayerBrowser()
    var code = ""
    var address = ""
    var status = "Choose a device and enter its code."
    private(set) var connected = false
    private(set) var isBusy = false
    private(set) var isRunning = false
    private var stopRequested = false
    private var snapshotSent = false
    var onOutput: ((String) -> Void)?
    var onState: ((Bool) -> Void)?
    var onConnected: (() -> Void)?
    @ObservationIgnored private var channel: PlayerConnection?
    @ObservationIgnored private var receiver: Task<Void, Never>?
    @ObservationIgnored private var operation: Task<Void, Never>?
    @ObservationIgnored private var timeout: Task<Void, Never>?

    func connect(to endpoint: PlayerEndpoint, project: URL) {
        guard !isBusy else {
            return
        }
        disconnect()
        isBusy = true
        status = "Connecting…"
        let channel = PlayerConnection(endpoint: endpoint)
        self.channel = channel
        channel.start()
        timeout = Task { [weak self, weak channel] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self, self.channel === channel, !self.connected else {
                return
            }
            self.fail("Connection timed out. Check Wi-Fi and Local Network access.")
        }
        receiver = Task { [weak self] in
            do {
                guard let self else {
                    return
                }
                try await channel.send(PlayerMessage(.pair, text: self.code.trimmingCharacters(in: .whitespacesAndNewlines)))
                let reply = try await channel.receive(maximumBytes: 4096)
                guard reply.kind == .paired else {
                    throw PlayerConnectError.invalid(reply.text ?? "Pairing failed.")
                }
                guard self.channel === channel else {
                    return
                }
                self.timeout?.cancel()
                self.connected = true
                self.isBusy = false
                self.code = ""
                self.browser.stop()
                self.onConnected?()
                self.deploy(project)
                while !Task.isCancelled {
                    let message = try await channel.receive(maximumBytes: 64 * 1024)
                    guard self.channel === channel else {
                        return
                    }
                    switch message.kind {
                    case .log: self.onOutput?(message.text ?? "")
                    case .status:
                        self.isRunning = message.text == "running"
                        if self.isRunning && self.stopRequested { continue }
                        self.isBusy = false
                        self.stopRequested = false
                        self.snapshotSent = false
                        self.status = self.isRunning ? "Running on Ada Mirror" : "Stopped"
                        self.onOutput?(L10n.tr(self.status))
                        self.onState?(self.isRunning)
                    case .failure:
                        self.isBusy = false
                        self.isRunning = false
                        self.stopRequested = false
                        self.snapshotSent = false
                        self.onState?(false)
                        self.status = L10n.tr("Could not start the game.") + " " + L10n.tr(message.text ?? "Device error")
                        self.onOutput?(L10n.tr(self.status))
                    default: throw PlayerConnectError.invalid("Unexpected device response.")
                    }
                }
            } catch {
                guard let self, self.channel === channel else {
                    return
                }
                self.fail(error.localizedDescription)
            }
        }
    }

    func deploy(_ project: URL) {
        guard connected, !isBusy, let channel else {
            return
        }
        isBusy = true
        snapshotSent = false
        status = "Preparing device preview…"
        onOutput?(L10n.tr(status))
        operation = Task { [weak self] in
            do {
                let snapshot = try await EditorPlayerProjectPackager.prepare(at: project)
                try Task.checkCancellation()
                try await channel.send(PlayerMessage(.deploy, project: snapshot))
                guard let self, self.channel === channel, self.isBusy else { return }
                self.snapshotSent = true
                if self.stopRequested {
                    try await channel.send(PlayerMessage(.stop))
                } else {
                    self.status = "Launching on device…"
                }
            } catch {
                guard let self, self.channel === channel else {
                    return
                }
                self.isBusy = false
                if self.stopRequested {
                    self.stopRequested = false
                    self.stop()
                }
                self.status = L10n.tr("Could not start the game.") + " " + L10n.tr(error.localizedDescription)
                self.onOutput?(L10n.tr(self.status))
            }
        }
    }

    func stop() {
        guard connected else {
            disconnect()
            return
        }
        guard !stopRequested, let channel else { return }
        stopRequested = true
        // Wait for the send, rather than the running response, so Stop follows the snapshot
        // on the wire and the receiver can cancel preparation.
        if isBusy && !snapshotSent { return }
        isBusy = true
        operation = Task { [weak self] in
            do {
                try await channel.send(PlayerMessage(.stop))
            } catch {
                if let self, self.channel === channel { self.fail(error.localizedDescription) }
            }
        }
    }

    func disconnect() {
        operation?.cancel()
        operation = nil
        receiver?.cancel()
        receiver = nil
        timeout?.cancel()
        timeout = nil
        channel?.cancel()
        channel = nil
        status = "Choose a device and enter its code."
        connected = false
        stopRequested = false
        snapshotSent = false
        isRunning = false
        isBusy = false
        browser.stop()
        onState?(false)
    }

    private func fail(_ message: String) {
        disconnect()
        status = message
        onOutput?(L10n.tr(message))
        browser.start()
    }
}

struct EditorPlayerPairingView: View {
    let session: EditorPlayerSession
    let project: URL

    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            pairingForm
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundColor(theme.editorColors.text)
        .background(theme.editorColors.background)
        .onAppear { session.browser.start() }
        .onDisappear { session.browser.stop() }
    }

    private var pairingForm: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                Text(L10n.text("Connect Ada Mirror"))
                    .font(.system(size: 20, weight: .bold))
                Text(L10n.text("Open Ada Mirror on the same trusted Wi-Fi network. Projects and logs are sent without encryption."))
                    .font(.system(size: 13))
                    .foregroundColor(theme.editorColors.muted)
                codeField
                Text(L10n.text("Direct address (optional)"))
                    .font(.system(size: 12, weight: .semibold))
                TextField(L10n.text("Device IP or hostname:port"), text: Binding(get: { session.address }, set: { session.address = $0 }))
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 13))
                    .padding(10)
                    .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
                    .overlay {
                        RoundedRectangleShape(cornerRadius: 6).stroke(theme.editorColors.border, lineWidth: 1)
                            .allowsHitTesting(false)
                    }
                    .accessibilityIdentifier("AdaPlayer.Editor.Address")
                Text(L10n.tr(session.status))
                    .font(.system(size: 12))
                    .foregroundColor(theme.editorColors.muted)
                if session.browser.devices.isEmpty {
                    Text(L10n.tr(session.browser.status))
                        .font(.system(size: 12))
                        .foregroundColor(theme.editorColors.muted)
                }
            }
            .padding(.all, 24)

            actionPanel
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var codeField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.text("Pairing code"))
                .font(.system(size: 12, weight: .semibold))
            TextField(
                L10n.text("Six-digit code"),
                text: Binding(
                    get: { session.code },
                    set: { session.code = String($0.filter(\.isNumber).prefix(6)) }
                )
            )
            .textFieldStyle(PlainTextFieldStyle())
            .font(.system(size: 16))
            .foregroundColor(theme.editorColors.text)
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(RoundedRectangleShape(cornerRadius: 6).fill(theme.editorColors.surfaceElevated))
            .overlay {
                RoundedRectangleShape(cornerRadius: 6)
                    .stroke(theme.editorColors.border, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .accessibilityIdentifier("AdaPlayer.Editor.Code")
        }
    }

    private var actionPanel: some View {
        VStack(spacing: 0) {
            theme.editorColors.border.frame(height: 1)
            VStack(spacing: 10) {
                Button(L10n.text("Connect to address")) {
                    let value = session.address.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard let separator = value.lastIndex(of: ":"),
                          let port = UInt16(value[value.index(after: separator)...]), port > 0 else {
                        session.status = "Enter a device address and port, for example 192.168.1.20:51881."
                        return
                    }
                    let host = String(value[..<separator]).trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
                    guard !host.isEmpty, !host.contains(where: \.isWhitespace) else {
                        session.status = "Enter a device address and port, for example 192.168.1.20:51881."
                        return
                    }
                    session.connect(to: PlayerEndpoint(host: host, port: port), project: project)
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
                .disabled(session.code.count != 6 || session.isBusy || session.address.isEmpty)
                .accessibilityIdentifier("AdaPlayer.Editor.ConnectAddress")
                ForEach(session.browser.devices) { device in
                    Button(action: { session.connect(to: device.endpoint, project: project) }) {
                        VStack(spacing: 3) {
                            Text(L10n.text("Connect and Run on \(device.name)")).lineLimit(1)
                            if session.browser.devices.filter({ $0.name == device.name }).count > 1 {
                                Text(device.id).font(.system(size: 11)).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(MirrorButtonStyle())
                    .opacity(session.code.count != 6 || session.isBusy ? 0.38 : 1)
                    .disabled(session.code.count != 6 || session.isBusy)
                }
                Button(action: {
                    session.browser.stop()
                    session.browser.start()
                }) {
                    Text(L10n.text("Search again")).frame(maxWidth: .infinity)
                }
                .buttonStyle(EditorUIDesignerButtonStyle(colors: theme.editorColors, bordered: true))
                .accessibilityIdentifier("AdaPlayer.Editor.SearchAgain")
            }
            .padding(.all, 16)
        }
        .background(theme.editorColors.surface)
        .accessibilityIdentifier("AdaPlayer.Editor.Actions")
    }
}
#endif
