import Foundation
import Gravity
import Synchronization
#if canImport(GravityAOT)
import GravityAOT
#endif

enum SteamworksAchievementStatus: String {
    case idle
    case pending
    case confirmed
    case unavailable
    case failed
}

/// The script-facing mailbox detaches requests from the VM and serializes
/// access across gameplay workers, reloads and the platform callback loop.
final class SteamworksAchievementClient: Sendable {
    private struct State {
        var active = false
        var waitingForLateResult = false
        var requests: [String] = []
        var statuses: [String: SteamworksAchievementStatus] = [:]
    }

    static let process = SteamworksAchievementClient()
    private let state = Mutex(State())

    var isAvailable: Bool { state.withLock { $0.active } }

    func activate() {
        state.withLock { $0 = State(active: true) }
    }

    func deactivate() {
        state.withLock { $0 = State() }
    }

    func request(_ name: String) -> SteamworksAchievementStatus {
        state.withLock { state in
            guard state.active else {
                return .unavailable
            }
            guard Self.isValidName(name) else {
                return .failed
            }
            if let status = state.statuses[name], status == .pending || status == .confirmed {
                return status
            }
            guard !state.waitingForLateResult else {
                state.statuses[name] = .failed
                return .failed
            }
            state.statuses[name] = .pending
            state.requests.append(name)
            return .pending
        }
    }

    func status(_ name: String) -> SteamworksAchievementStatus {
        state.withLock { state in
            guard state.active else {
                return .unavailable
            }
            guard Self.isValidName(name) else {
                return .failed
            }
            return state.statuses[name] ?? .idle
        }
    }

    func takeRequests() -> [String] {
        state.withLock { state in
            let requests = state.requests
            state.requests.removeAll(keepingCapacity: true)
            return requests
        }
    }

    func complete(_ names: [String], with outcome: SteamworksAchievementStatus) {
        state.withLock { state in
            for name in names { state.statuses[name] = outcome }
        }
    }

    func timeOut(_ names: [String]) {
        state.withLock { state in
            state.waitingForLateResult = true
            for name in names { state.statuses[name] = .failed }
            for name in state.requests { state.statuses[name] = .failed }
            state.requests.removeAll(keepingCapacity: true)
        }
    }

    func resumeAfterLateResult() {
        state.withLock { $0.waitingForLateResult = false }
    }

    private static func isValidName(_ name: String) -> Bool {
        !name.isEmpty && name.utf8.count < 128 && !name.utf8.contains(0)
    }
}

@MainActor
protocol SteamworksGameDriver {
    func setAchievement(_ name: String) -> Bool
    func storeStats() -> Bool
    func dispatchStatsResults(_ receive: (UInt64, Bool) -> Void)
    func shutdown()
}

/// Owns the client integration for one native game process. Initialize and
/// shut it down on the main actor around the game loop.
@MainActor
public final class AdaScriptSteamworksSession {
    private struct StoreRequest {
        let names: [String]
        let deadline: ContinuousClock.Instant
    }

    private let appID: UInt32
    private let client: SteamworksAchievementClient
    private let driver: any SteamworksGameDriver
    private var pumpTask: Task<Void, Never>?
    private var storeRequest: StoreRequest?
    private var awaitingLateResult = false
    private var isRunning = true

    /// Validates the selected DLL without loading or executing its code.
    nonisolated public static func validateLibrary(at libraryURL: URL) throws {
        #if os(Windows) && arch(x86_64)
        try SteamworksWindowsDriver.validateLibrary(at: libraryURL)
        #else
        throw SteamworksClientError.unsupportedPlatform
        #endif
    }

    nonisolated public static func validateLibrary(_ bytes: Data) throws {
        #if os(Windows) && arch(x86_64)
        try SteamworksWindowsDriver.validateLibrary(bytes)
        #else
        throw SteamworksClientError.unsupportedPlatform
        #endif
    }

    /// Loads the Valve library from an explicit path and checks Steam's active
    /// app against the project. The caller supplies Steam's launch context.
    public static func start(appID: UInt32, libraryURL: URL) throws -> AdaScriptSteamworksSession {
        #if os(Windows) && arch(x86_64)
        let client = SteamworksAchievementClient.process
        guard !client.isAvailable else { throw SteamworksClientError.sessionAlreadyActive }
        guard appID > 0 else { throw SteamworksClientError.invalidAppID }
        try validateLibrary(at: libraryURL)
        let driver = try SteamworksWindowsDriver(appID: appID, libraryURL: libraryURL)
        let session = AdaScriptSteamworksSession(appID: appID, client: client, driver: driver)
        session.pumpTask = Task { @MainActor [weak session] in
            while !Task.isCancelled {
                guard session?.isRunning == true else {
                    return
                }
                session?.pump(at: .now)
                try? await Task.sleep(for: .milliseconds(32))
            }
        }
        return session
        #else
        throw SteamworksClientError.unsupportedPlatform
        #endif
    }

    init(appID: UInt32, client: SteamworksAchievementClient, driver: any SteamworksGameDriver) {
        self.appID = appID
        self.client = client
        self.driver = driver
        client.activate()
    }

    isolated deinit {
        shutdown()
    }

    /// Stops callback delivery and releases Steam's client interfaces.
    public func shutdown() {
        guard isRunning else {
            return
        }
        isRunning = false
        pumpTask?.cancel()
        pumpTask = nil
        storeRequest = nil
        client.deactivate()
        driver.shutdown()
    }

    func pump(at now: ContinuousClock.Instant) {
        guard isRunning else {
            return
        }
        driver.dispatchStatsResults { gameID, succeeded in
            receiveStatsResult(gameID: gameID, succeeded: succeeded)
        }
        if let storeRequest {
            if now >= storeRequest.deadline {
                client.timeOut(storeRequest.names)
                self.storeRequest = nil
                // StoreStats has no call handle. Consume the outstanding result
                // before issuing another store it could be mistaken for.
                awaitingLateResult = true
            }
            return
        }
        guard !awaitingLateResult else {
            return
        }
        let requests = client.takeRequests()
        guard !requests.isEmpty else {
            return
        }
        var accepted: [String] = []
        var rejected: [String] = []
        for name in requests {
            if driver.setAchievement(name) {
                accepted.append(name)
            } else {
                rejected.append(name)
            }
        }
        client.complete(rejected, with: .failed)
        guard !accepted.isEmpty else {
            return
        }
        guard driver.storeStats() else {
            client.complete(accepted, with: .failed)
            return
        }
        storeRequest = StoreRequest(names: accepted, deadline: now + .seconds(15))
    }

    private func receiveStatsResult(gameID: UInt64, succeeded: Bool) {
        guard gameID == UInt64(appID) else {
            return
        }
        if awaitingLateResult {
            awaitingLateResult = false
            client.resumeAfterLateResult()
            return
        }
        guard let request = storeRequest else {
            return
        }
        storeRequest = nil
        client.complete(request.names, with: succeeded ? .confirmed : .failed)
    }
}

enum SteamworksClientError: LocalizedError {
    case unsupportedPlatform
    case libraryMissing
    case wrongArchitecture
    case incompatibleLibrary
    case libraryLoadFailed
    case initializationFailed(Int32)
    case invalidAppID
    case unexpectedAppID
    case sessionAlreadyActive

    var errorDescription: String? {
        switch self {
        case .unsupportedPlatform: "Steamworks for AdaScript requires Windows x64."
        case .libraryMissing: "Select the official Steamworks SDK containing redistributable_bin/win64/steam_api64.dll."
        case .wrongArchitecture: "Select Valve’s 64-bit Windows Steamworks library (steam_api64.dll)."
        case .incompatibleLibrary: "Select a Steamworks SDK compatible with the 1.64 client ABI."
        case .libraryLoadFailed: "Windows could not load steam_api64.dll. Check the selected Steamworks SDK folder."
        case .initializationFailed(2): "Start Steam and sign in to an account with access to this game."
        case .initializationFailed(3): "Update the Steam client and check the selected Steamworks SDK."
        case .initializationFailed: "Steamworks could not connect. Check the App ID, the Steam account’s access to the game, and launch through Steam or Ada Studio."
        case .invalidAppID: "Enter the game’s Steam App ID in the project settings."
        case .unexpectedAppID: "Steam launched a different App ID. Check the game’s App ID and launch settings."
        case .sessionAlreadyActive: "Steamworks is already active in this game process."
        }
    }
}

@GSExportable("AdaSteamworks")
final class AdaScriptSteamworks: Sendable {
    func isAvailable() -> Bool { SteamworksAchievementClient.process.isAvailable }

    func unlockAchievement(_ name: String) -> String {
        SteamworksAchievementClient.process.request(name).rawValue
    }

    func achievementStatus(_ name: String) -> String {
        SteamworksAchievementClient.process.status(name).rawValue
    }

    @GSExportableIgnore
    static func bind(to virtualMachine: GravityVirtualMachine, module: ResolvedGravityScriptModule) throws -> String {
        guard !module.declaresSteamworks else {
            return ""
        }
        try virtualMachine.bindClass(with: AdaScriptSteamworks.self)
        virtualMachine.setValue(AdaScriptSteamworks(), forKey: "Steamworks")
        return "extern var Steamworks;\n"
    }
}

#if canImport(GravityAOT)
final class NativeSteamworksHost: NativeSuspensionSafeHostObject {
    private let bridge = AdaScriptSteamworks()

    func call(_ method: String, arguments: [NativeValue]) throws -> NativeValue? {
        if method == "isAvailable", arguments.isEmpty {
            return .boolean(bridge.isAvailable())
        }
        guard arguments.count == 1, case .string(let name) = arguments[0] else {
            return nil
        }
        switch method {
        case "unlockAchievement": return .string(bridge.unlockAchievement(name))
        case "achievementStatus": return .string(bridge.achievementStatus(name))
        default: return nil
        }
    }
}
#endif
