#if canImport(Network)
import Foundation
import Network
import Observation

@Observable @MainActor
public final class PlayerBrowser {
    public struct Device: Identifiable {
        public let id: String
        public let name: String
        public let endpoint: NWEndpoint
    }
    public private(set) var devices: [Device] = []
    public private(set) var status = "Looking for Ada Mirror on this network…"
    @ObservationIgnored private var browser: NWBrowser?
    public init() {}

    public func start() {
        guard browser == nil else { return }
        status = "Looking for Ada Mirror on this network…"
        let browser = NWBrowser(for: .bonjour(type: PlayerConnection.serviceType, domain: nil), using: .tcp)
        self.browser = browser
        browser.browseResultsChangedHandler = { [weak self, weak browser] results, _ in
            Task { @MainActor in
                guard let self, let browser, self.browser === browser else { return }
                self.devices = results.compactMap { result in
                    guard case .service(let name, _, _, _) = result.endpoint else { return nil }
                    return Device(id: String(describing: result.endpoint), name: name, endpoint: result.endpoint)
                }.sorted { $0.id < $1.id }
            }
        }
        browser.stateUpdateHandler = { [weak self, weak browser] state in
            if case .failed = state {
                Task { @MainActor in
                    guard let self, let browser, self.browser === browser else { return }
                    self.status = "Discovery is unavailable. Connect with the device address and port."
                }
            }
        }
        browser.start(queue: .main)
    }

    public func stop() { browser?.cancel(); browser = nil; devices = [] }
}
#endif
