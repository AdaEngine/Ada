#if canImport(AuthenticationServices) && !os(tvOS)
import AuthenticationServices
#endif
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Observation
#if canImport(Security)
import Security
#endif
#if canImport(StoreKit)
import StoreKit
#endif

#if os(macOS)
    import AppKit
#elseif os(iOS) || os(visionOS)
    import UIKit
#endif

@MainActor
@Observable
final class EditorCloudAccount: NSObject {
    static let shared = EditorCloudAccount()
    static var supportsSignIn: Bool {
        #if (canImport(AuthenticationServices) && canImport(Security) && !os(tvOS)) || os(Windows) || os(Android) || os(Linux)
        true
        #else
        false
        #endif
    }
    static var configuredServer: String {
        EditorCloudConfiguration.server(
            environment: ProcessInfo.processInfo.environment["ADA_CLOUD_API_URL"],
            saved: UserDefaults.standard.string(forKey: "AdaEditor.cloud.server"),
            bundled: Bundle.main.object(forInfoDictionaryKey: "AdaCloudAPIURL") as? String
        )
    }

    var server = EditorCloudAccount.configuredServer {
        didSet { if server != oldValue { invalidateAISession() } }
    }
    var status = ""
    var busy = false
    var accountID: String? {
        didSet { if accountID != oldValue { invalidateAISession() } }
    }
    let aiCredits = EditorAICreditsModel()
    var pro = false
    var cloudServicesAvailable = false
    var billingAvailable = false
    private var availability: EditorCloudValue = [:]
    var publicationURL: String?
    var expiresAt: Date?
    var applySettings: ((EditorCloudValue) -> Void)?
    @ObservationIgnored private var credentials: EditorCloudValue = [:]
    #if canImport(AuthenticationServices) && !os(tvOS)
    @ObservationIgnored private var authentication: ASWebAuthenticationSession?
    #endif
    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private var transactionLoop: Task<Void, Never>?
    @ObservationIgnored private var applying = false
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var refreshTask: Task<EditorCloudValue, Error>?
    @ObservationIgnored private var sessionRevision = UUID()
    #if os(Windows) || os(Linux)
    @ObservationIgnored private var browserAuthentication: Task<URL, Error>?
    #endif
    static let settingKeys = ["appearance.agentActivityGlowEnabled", "appearance.agentGlowAccent", "appearance.agentGlowRadius", "appearance.agentGlowOpacity", "editor.fontSize"]

    override init() {
        super.init()
        if let value = try? profiles.selected() {
            credentials = value
            accountID = value["accountId"].string
        }
        aiCredits.reset(signedIn: accountID != nil)
    }
    func start() {
        guard loop == nil else {
            return
        }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? self?.synchronizeSelectedProfile()
                if let self, self.accountID != nil {
                    await self.refreshAICredits()
                    do { try await self.sync() } catch { self.status = "Settings saved locally. Sync will retry: \(error.localizedDescription)" }
                }
                try? await Task.sleep(for: .seconds(10))
            }
        }
        #if canImport(StoreKit)
        transactionLoop = Task { [weak self] in
            for await update in Transaction.updates {
                guard let self, self.accountID != nil else {
                    continue
                }
                do { try await self.acceptPurchase(update) } catch { self.status = "Purchase verification will retry: \(error.localizedDescription)" }
            }
        }
        #endif
    }
    func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else {
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do { try await work() } catch { status = error.localizedDescription }
        }
    }
    func signInOnWebsite() async throws {
        #if (canImport(AuthenticationServices) && canImport(Security) && !os(tvOS)) || os(Windows) || os(Android) || os(Linux)
        guard let endpoint = URL(string: server), Self.isAllowedCloudURL(endpoint) else {
            throw CloudError.message("Cloud sign-in is not configured for this build.")
        }
        if credentials["server"].string != nil && credentials["server"].string != server {
            try applySession(nil)
        }
        let verifier = Self.base64URL(Data((0..<32).map { _ in UInt8.random(in: 0...255) }))
        let state = Self.base64URL(Data((0..<32).map { _ in UInt8.random(in: 0...255) }))
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let request = try await self.request("/auth/desktop/start", method: "POST", body: ["challenge": .string(challenge), "state": .string(state)], authenticated: false)
        guard
            let address = request["authorizeURL"].string, let authorizeURL = URL(string: address),
            Self.isAllowedCloudURL(authorizeURL), authorizeURL.host == endpoint.host,
            authorizeURL.port == endpoint.port, authorizeURL.scheme == endpoint.scheme
        else {
            throw CloudError.message("Unexpected sign-in website")
        }
        status = "Complete sign-in on the Ada Cloud website."
        let authenticationServer = server
        #if os(Android)
        let callback = try await AndroidStudioHost.authenticate(authorizeURL)
        #elseif os(Windows) || os(Linux)
        guard browserAuthentication == nil else { throw CloudError.message("A browser sign-in is already in progress.") }
        #if os(Linux)
        let task = Task { try await EditorLinuxCloudAuthentication.authenticate(url: authorizeURL, state: state) }
        #else
        let task = Task { try await EditorWindowsCloudAuthentication.authenticate(url: authorizeURL, state: state) }
        #endif
        browserAuthentication = task
        defer { browserAuthentication = nil }
        let callback = try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
        #else
        guard authentication == nil else { throw CloudError.message("A browser sign-in is already in progress.") }
        defer { authentication = nil }
        let callback = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
            let session = ASWebAuthenticationSession(url: authorizeURL, callbackURLScheme: "adaeditor") { url, error in
                if let url {
                    continuation.resume(returning: url)
                } else {
                    continuation.resume(throwing: error ?? CloudError.message("Sign-in cancelled"))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = true
            authentication = session
            if !session.start() {
                continuation.resume(throwing: CloudError.message("Unable to open the sign-in website"))
            }
        }
        #endif
        try Task.checkCancellation()
        guard server == authenticationServer else { throw EditorAIError.sessionChanged }
        let code = try Self.exchangeCode(from: callback, expectedState: state)
        try await saveSession(try await self.request("/auth/exchange", method: "POST", body: ["code": .string(code), "verifier": .string(verifier)], authenticated: false))
        #else
        throw CloudError.message("Ada Cloud sign-in is currently available on Apple platforms.")
        #endif
    }
    #if os(iOS) || os(Android)
    func authorizeChatGPTPlan() async throws {
        guard accountID != nil else { throw EditorAIError.sessionChanged }
        let revision = sessionRevision
        let origin = server
        #if os(iOS)
        guard authentication == nil else { throw EditorChatGPTPlanAuthorization.Failure.invalidResponse }
        let platform: EditorCloudValue = "ios"
        #else
        let platform: EditorCloudValue = "android"
        #endif
        let endpoint = EditorChatGPTPlanAuthorization.endpoint
        let response = try await request(endpoint + "/attempts", method: "POST", body: ["platform": platform])
        guard let id = response["id"].string, let address = response["authorizationURL"].string,
              let url = URL(string: address)
        else { throw EditorChatGPTPlanAuthorization.Failure.invalidResponse }
        let attempt = try EditorChatGPTPlanAuthorization(id: id, authorizationURL: url, origin: origin)
        do {
            try Task.checkCancellation()
            guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
            #if os(iOS)
            let callback = try await chatGPTPlanBrowserCallback(attempt)
            #else
            let callback = try await AndroidStudioHost.authenticate(attempt.authorizationURL, chatGPTPlan: true)
            #endif
            try Task.checkCancellation()
            guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
            let code = try attempt.returnCode(from: callback)
            _ = try await request(attempt.attemptPath + "/redeem", method: "POST", body: ["code": .string(code)])
        } catch {
            // Cancel via a new task because the browser operation may have been cancelled.
            let cleanup = Task { @MainActor in
                guard sessionRevision == revision else {
                    return
                }
                _ = try? await request(attempt.attemptPath, method: "DELETE")
            }
            await cleanup.value
            throw error
        }
    }
    #endif

    #if os(iOS)
    private func chatGPTPlanBrowserCallback(_ attempt: EditorChatGPTPlanAuthorization) async throws -> URL {
        guard authentication == nil else { throw EditorChatGPTPlanAuthorization.Failure.invalidResponse }
        defer { authentication = nil }
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<URL, Error>) in
                let session = ASWebAuthenticationSession(
                    url: attempt.authorizationURL,
                    callback: .https(host: attempt.host, path: EditorChatGPTPlanAuthorization.returnPath)
                ) { url, error in
                    if let url {
                        continuation.resume(returning: url)
                    } else {
                        continuation.resume(throwing: error ?? EditorChatGPTPlanAuthorization.Failure.invalidResponse)
                    }
                }
                session.presentationContextProvider = self
                authentication = session
                if !session.start() { continuation.resume(throwing: EditorChatGPTPlanAuthorization.Failure.invalidResponse) }
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.authentication?.cancel() }
        }
    }
    #endif

    func cancelBrowserSignIn() {
        #if os(Android)
        _ = try? AndroidStudioHost.call("auth.cancel")
        #elseif os(Windows) || os(Linux)
        browserAuthentication?.cancel()
        #elseif canImport(AuthenticationServices) && !os(tvOS)
        authentication?.cancel()
        #endif
    }
    static func isAllowedCloudURL(_ url: URL) -> Bool {
        guard url.host != nil, url.user == nil, url.password == nil else {
            return false
        }
        if url.scheme == "https" {
            return true
        }
        #if DEBUG
            return url.scheme == "http" && ["localhost", "127.0.0.1", "::1"].contains(url.host ?? "")
        #else
            return false
        #endif
    }
    static func exchangeCode(from url: URL, expectedState: String) throws -> String {
        guard
            url.scheme == "adaeditor", url.host == "cloud", url.path == "/callback", url.fragment == nil,
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false), let items = parts.queryItems,
            items.filter({ $0.name == "state" }).count == 1,
            items.first(where: { $0.name == "state" })?.value == expectedState,
            items.filter({ $0.name == "code" }).count == 1,
            let code = items.first(where: { $0.name == "code" })?.value,
            code.count == 43, code.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
        else {
            throw CloudError.message("Invalid sign-in callback. Please start sign-in again.")
        }
        return code
    }
    private func saveSession(_ value: EditorCloudValue) async throws {
        var session = value
        session["server"] = .string(server)
        try withProfileLock { try profiles.save(session) }
        try applySession(session)
        try await refreshPlan()
        if cloudServicesAvailable {
            try await sync()
            status = "Signed in. Settings synced."
        } else {
            status = "Signed in. Cloud Services will open soon."
        }
        start()
    }
    private func applySession(_ session: EditorCloudValue?) throws {
        let owner = session?["accountId"].string
        if owner == accountID, credentials["server"].string == session?["server"].string {
            credentials = session ?? [:]
            return
        }
        let defaults = UserDefaults.standard
        let neutralKey = "AdaEditor.cloud.neutralSettings"
        if owner != nil, defaults.data(forKey: neutralKey) == nil {
            defaults.set(try JSONEncoder().encode(localSettings()), forKey: neutralKey)
        }
        let existing = owner.flatMap { defaults.data(forKey: "AdaEditor.cloud.sync." + $0) }
            .flatMap { try? JSONDecoder().decode(EditorCloudValue.self, from: $0) }?["baseline"]
        let neutral = defaults.data(forKey: neutralKey).flatMap { try? JSONDecoder().decode(EditorCloudValue.self, from: $0) }
        if let baseline = existing ?? neutral { try applyLocal(baseline) }
        invalidateAISession()
        credentials = session ?? [:]
        accountID = owner
        pro = false
        publicationURL = nil
        expiresAt = nil
        cloudServicesAvailable = false
        billingAvailable = false
        availability = [:]
    }

    private var profiles: EditorCloudProfiles { profiles(for: server) }

    private func profiles(for origin: String) -> EditorCloudProfiles {
        let scope = Self.base64URL(Data(SHA256.hash(data: Data(origin.utf8))))
        return EditorCloudProfiles(read: Self.keychainRead, write: Self.keychainWrite, delete: Self.keychainDelete, scope: scope, server: origin)
    }

    private struct ProfileStorageBusy: LocalizedError {
        var errorDescription: String? { "Ada Cloud credentials are being updated. Retry shortly." }
    }

    private func withProfileLock<T>(_ operation: () throws -> T) throws -> T {
        #if os(macOS) || os(Windows) || os(Linux)
        let lockURL = EditorProjectStore.defaultStorageURL().deletingLastPathComponent().appendingPathComponent("CloudProfiles.lock")
        let lock = try EditorCLIBuildLock(at: lockURL, purpose: "Ada Cloud credentials", contentionError: ProfileStorageBusy())
        defer { lock.release() }
        #endif
        return try operation()
    }

    func synchronizeSelectedProfile() throws {
        try applySession(profiles.selected())
    }

    func savedProfiles() throws -> EditorCloudProfiles.Index {
        try profiles.index()
    }

    func selectProfile(_ requested: UUID?) throws {
        let selected = try withProfileLock {
            guard let id = try requested ?? profiles.index().preferred else {
                throw CloudError.message("Set a default Ada Cloud account or specify its UUID.")
            }
            return try profiles.select(id)
        }
        try applySession(selected)
    }

    func preferProfile(_ id: UUID) throws {
        try withProfileLock { try profiles.setDefault(id) }
    }
    func refreshPlan() async throws {
        let plan = try await request("/billing")
        pro = plan["pro"].bool ?? false
        applyAvailability(plan["availability"])
        expiresAt = plan["expiresAt"].seconds > 0 ? Date(timeIntervalSince1970: plan["expiresAt"].seconds) : nil
        await refreshAICredits(force: true)
    }
    private func applyAvailability(_ value: EditorCloudValue) {
        availability = value
        cloudServicesAvailable = value["cloudServicesAvailable"].bool == true
        billingAvailable = value["billingAvailable"].bool == true
    }
    private func refreshAvailability() async throws {
        cloudServicesAvailable = false
        billingAvailable = false
        applyAvailability(try await request("/availability"))
    }
    func signOut() async throws {
        _ = try await signOutWithRevocation()
    }

    func signOutWithRevocation() async throws -> Bool {
        let owner = accountID
        let origin = server
        try? await sync()
        guard accountID == owner, server == origin else { throw EditorAIError.sessionChanged }
        let revoked: Bool
        do {
            _ = try await request("/auth/logout", method: "POST", body: [:])
            revoked = true
        } catch CloudError.http(401, _) {
            revoked = false
        }
        guard accountID == owner, server == origin else { throw EditorAIError.sessionChanged }
        try withProfileLock { try profiles.signOut(credentials) }
        try synchronizeSelectedProfile()
        status = revoked ? "Signed out on all devices." : "Removed the expired local session."
        return revoked
    }
    private func localSettings() -> EditorCloudValue {
        var result: EditorCloudValue = [:]
        for key in Self.settingKeys {
            if let raw = UserDefaults.standard.object(forKey: "AdaEditor." + key), let data = try? JSONSerialization.data(withJSONObject: raw, options: .fragmentsAllowed),
                let value = try? JSONDecoder().decode(EditorCloudValue.self, from: data) {
                result[key] = value
            } else {
                result[key] = .null
            }
        }
        return result
    }
    private func applyLocal(_ values: EditorCloudValue) throws {
        for key in Self.settingKeys {
            if values[key] == .null {
                UserDefaults.standard.removeObject(forKey: "AdaEditor." + key)
            } else {
                UserDefaults.standard.set(try JSONSerialization.jsonObject(with: JSONEncoder().encode(values[key]), options: .fragmentsAllowed), forKey: "AdaEditor." + key)
            }
        }
        applySettings?(values)
    }
    func sync() async throws {
        guard let owner = accountID, !applying, !syncing else {
            return
        }
        syncing = true
        defer { syncing = false }
        try await refreshAvailability()
        guard cloudServicesAvailable else {
            status = "Cloud Services will open soon."
            return
        }
        let key = "AdaEditor.cloud.sync." + owner
        var state = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(EditorCloudValue.self, from: $0) } ?? [:]
        var local: EditorCloudValue = [:]
        for setting in Self.settingKeys {
            if let value = UserDefaults.standard.object(forKey: "AdaEditor." + setting), let bytes = try? JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed),
                let json = try? JSONDecoder().decode(EditorCloudValue.self, from: bytes) {
                local[setting] = json
            } else {
                local[setting] = .null
            }
        }
        let previous = state["baseline"]
        if previous != .null {
            var changes: EditorCloudValue = [:]
            for setting in Self.settingKeys where local[setting] != previous[setting] { changes[setting] = local[setting] }
            if !changes.object.isEmpty {
                var queue = state["queue"].array
                queue.append(["operationId": .string(UUID().uuidString), "changes": changes])
                state["queue"] = .array(queue)
                state["baseline"] = local
                UserDefaults.standard.set(try JSONEncoder().encode(state), forKey: key)
            }
        }
        // Retried mutations keep their operation IDs and never replay a whole stale snapshot.
        for operation in state["queue"].array {
            guard accountID == owner else {
                return
            }
            _ = try await request("/settings", method: "PATCH", body: operation)
            var queue = state["queue"].array
            if !queue.isEmpty {
                queue.removeFirst()
            }
            state["queue"] = .array(queue)
            UserDefaults.standard.set(try JSONEncoder().encode(state), forKey: key)
        }
        if previous == .null {
            _ = try await request("/settings", method: "PATCH", body: ["operationId": .string(UUID().uuidString), "changes": local, "onlyMissing": true])
        }
        let snapshot = try await request("/settings")
        guard accountID == owner else {
            return
        }
        let currentLocal = localSettings()
        var visibleValues = snapshot["values"]
        for setting in Self.settingKeys where currentLocal[setting] != local[setting] { visibleValues[setting] = currentLocal[setting] }
        applying = true
        defer { applying = false }
        for setting in Self.settingKeys {
            let value = visibleValues[setting]
            if value == .null {
                UserDefaults.standard.removeObject(forKey: "AdaEditor." + setting)
            } else {
                let bytes = try JSONEncoder().encode(value)
                UserDefaults.standard.set(try JSONSerialization.jsonObject(with: bytes, options: .fragmentsAllowed), forKey: "AdaEditor." + setting)
            }
        }
        state["baseline"] = snapshot["values"]
        UserDefaults.standard.set(try JSONEncoder().encode(state), forKey: key)
        applySettings?(visibleValues)
    }
    func buyPro() async throws {
        #if canImport(StoreKit)
        guard let owner = accountID.flatMap(UUID.init(uuidString:)) else {
            throw CloudError.message("Sign in before purchasing Pro.")
        }
        try await refreshAvailability()
        guard billingAvailable, cloudServicesAvailable else {
            throw CloudError.message("Cloud Services will open soon.")
        }
        if availability["mode"].string != "worldwide" {
            guard
                let storefront = await Storefront.current,
                availability["allowedAppleStorefronts"].array.contains(where: { $0.string == storefront.countryCode })
            else {
                throw CloudError.message("Cloud Services will open soon in your App Store region.")
            }
        }
        guard let id = Bundle.main.object(forInfoDictionaryKey: "AdaCloudProProductID") as? String, !id.isEmpty else {
            throw CloudError.message("App Store Pro is not configured for this build.")
        }
        guard let product = try await Product.products(for: [id]).first else {
            throw CloudError.message("Pro is unavailable in this storefront.")
        }
        #if os(visionOS)
            guard let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) else {
                throw CloudError.message("Open a Studio window before purchasing Pro.")
            }
            let result = try await product.purchase(confirmIn: scene, options: [.appAccountToken(owner)])
        #else
            let result = try await product.purchase(options: [.appAccountToken(owner)])
        #endif
        switch result {
        case let .success(verification): try await acceptPurchase(verification)
        case .pending: status = "Purchase is awaiting approval."
        case .userCancelled: status = "Purchase cancelled."
        @unknown default: status = "Purchase status is unavailable."
        }
        #else
        throw CloudError.message("App Store purchases are unavailable on this platform.")
        #endif
    }
    #if canImport(StoreKit)
    private func acceptPurchase(_ result: VerificationResult<Transaction>) async throws {
        guard case let .verified(transaction) = result else {
            throw CloudError.message("Unverified App Store transaction")
        }
        _ = try await request("/billing/apple/transaction", method: "POST", body: ["signedTransaction": .string(result.jwsRepresentation)])
        await transaction.finish()
        try await refreshPlan()
    }
    #endif
    func restorePurchases() async throws {
        #if canImport(StoreKit)
        guard accountID != nil else {
            throw CloudError.message("Sign in before restoring purchases.")
        }
        try await AppStore.sync()
        for await result in Transaction.currentEntitlements { try await acceptPurchase(result) }
        try await refreshPlan()
        status = "Purchases restored."
        #elseif os(Android)
        try await refreshPlan()
        status = "Subscription refreshed."
        #else
        throw CloudError.message("App Store purchases are unavailable on this platform.")
        #endif
    }
    @discardableResult
    func publish(zip: URL, mode: String = "invite", pageID: String? = nil) async throws -> EditorCloudValue {
        guard let owner = accountID else {
            throw CloudError.message("Sign in first.")
        }
        try await refreshAvailability()
        guard cloudServicesAvailable else {
            throw CloudError.message("Cloud Services will open soon.")
        }
        guard accountID == owner else { throw EditorAIError.sessionChanged }
        #if canImport(Darwin)
        let scoped = zip.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                zip.stopAccessingSecurityScopedResource()
            }
        }
        #endif
        let attributes = try FileManager.default.attributesOfItem(atPath: zip.path)
        guard let bytes = attributes[.size] as? Int64, bytes > 0, bytes <= 300_000_000 else {
            throw CloudError.message("Choose a ZIP up to 300 MB.")
        }
        let origin = server
        let fingerprint = origin + owner + EditorCommunityPackageManifest.digest(try Data(contentsOf: zip)) + mode + (pageID ?? "")
        let operationKey = "AdaEditor.cloud.upload." + Self.base64URL(Data(SHA256.hash(data: Data(fingerprint.utf8))))
        let operation = UserDefaults.standard.string(forKey: operationKey) ?? UUID().uuidString
        UserDefaults.standard.set(operation, forKey: operationKey)
        var upload = try await request(
            "/uploads",
            method: "POST",
            body: ["operationId": .string(operation), "bytes": .integer(bytes), "mode": .string(mode), "pageId": pageID.map(EditorCloudValue.string) ?? .null]
        )
        guard let id = upload["id"].string else {
            throw CloudError.message("Invalid upload response")
        }
        if upload["status"].string == "created" {
            guard let value = upload["uploadURL"].string, let url = URL(string: value), url.scheme == "https" else {
                throw CloudError.message("Upload endpoint must use HTTPS")
            }
            var put = URLRequest(url: url)
            put.httpMethod = "PUT"
            put.timeoutInterval = 600
            status = mode == "ugc" ? "Uploading app…" : "Uploading web build…"
            let (_, response) = try await URLSession.shared.upload(for: put, fromFile: zip)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw CloudError.message("Upload interrupted. Retry to resume the same upload.")
            }
            guard accountID == owner, server == origin else { throw EditorAIError.sessionChanged }
            upload = try await request("/uploads/" + id + "/complete", method: "POST", body: [:])
        }
        let deadline = Date().addingTimeInterval(1800)
        while ["queued", "processing"].contains(upload["status"].string ?? ""), Date() < deadline {
            guard accountID == owner, server == origin else { throw EditorAIError.sessionChanged }
            status = mode == "ugc" ? "Checking app package…" : "Checking web build…"
            try await Task.sleep(for: .seconds(2))
            upload = try await request("/uploads/" + id)
        }
        guard ["ready", "published", "submitted"].contains(upload["status"].string ?? "") else {
            throw CloudError.message(upload["error"].string ?? "Build is not ready; retry later.")
        }
        guard accountID == owner, server == origin else { throw EditorAIError.sessionChanged }
        let published = try await request("/uploads/" + id + "/publish", method: "POST", body: [:])
        publicationURL = published["url"].string
        UserDefaults.standard.removeObject(forKey: operationKey)
        status = mode == "ugc" ? "Submitted for review." : "Published until " + Date(timeIntervalSince1970: published["expiresAt"].seconds).formatted()
        return published
    }
    func uploadPublicationImage(_ data: Data) async throws -> EditorCloudValue {
        guard !data.isEmpty, data.count <= 5_000_000 else { throw CloudError.message("Choose an image up to 5 MB.") }
        return try await request("/media", method: "POST", rawBody: data)
    }

    func createMultiplayerRoom() async throws -> EditorCloudValue {
        guard accountID != nil else {
            throw CloudError.message("Sign in to AdaEngine Cloud before hosting a Web multiplayer room.")
        }
        return try await request("/multiplayer/sessions", method: "POST", body: [:])
    }

    #if os(macOS) || os(Windows) || os(Linux)
    func storePublisher() throws -> EditorAssetStorePublishing {
        try synchronizeSelectedProfile()
        let origin = try EditorStoreOrigin(server: server)
        let revision = sessionRevision
        guard let owner = accountID, credentials["server"].string == server, credentials["accessToken"].string != nil else {
            throw EditorCLIError.environment("Sign in first with 'adastudio auth login'.")
        }
        return EditorAssetStorePublishing(origin: origin) { [self] path, method, body, bytes in
            try synchronizeSelectedProfile()
            guard revision == sessionRevision, accountID == owner else { throw EditorAIError.sessionChanged }
            return try await self.request(path, method: method, body: body, retry: method == "GET", rawBody: bytes)
        }
    }
    #endif

    func request(
        _ path: String,
        method: String = "GET",
        body: EditorCloudValue? = nil,
        authenticated: Bool = true,
        retry: Bool = true,
        rawBody: Data? = nil
    ) async throws -> EditorCloudValue {
        if authenticated {
            let previous = accountID
            let credentialServer = credentials["server"].string
            try synchronizeSelectedProfile()
            guard accountID == previous, credentials["server"].string == credentialServer else {
                throw EditorAIError.sessionChanged
            }
        }
        let revision = sessionRevision
        let origin = server
        let initialCredentials = credentials
        guard let base = URL(string: server), Self.isAllowedCloudURL(base), let url = URL(string: server.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/v1" + path) else {
            throw CloudError.message("Cloud server is not configured.")
        }
        if authenticated, credentials["server"].string != server {
            throw CloudError.message("Sign in to this server first.")
        }
        var request = URLRequest(url: url)
        #if os(macOS) || os(Windows) || os(Linux)
        if path.hasPrefix("/store/") {
            let store = try EditorStoreOrigin(server: origin)
            guard let endpoint = URL(string: store.base + "/v1" + path) else {
                throw EditorCLIError.environment("Invalid Store endpoint.")
            }
            request.url = endpoint
        }
        #endif
        request.httpMethod = method
        request.timeoutInterval = path.hasPrefix("/store/") ? 180 : 30
        request.setValue(rawBody == nil ? "application/json" : "application/octet-stream", forHTTPHeaderField: "Content-Type")
        if authenticated, let token = credentials["accessToken"].string {
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        }
        if let rawBody { request.httpBody = rawBody } else if let body {
            request.httpBody = try JSONEncoder().encode(body)
        }
        let data: Data
        let response: URLResponse
        if path.hasPrefix("/store/") {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpCookieStorage = nil
            configuration.urlCredentialStorage = nil
            (data, response) = try await EditorBoundedHTTPTransfer.load(
                request, configuration: configuration, maximumBytes: 4_000_000, followRedirects: false
            )
        } else {
            (data, response) = try await URLSession.shared.data(for: request)
        }
        guard server == origin, sessionRevision == revision else { throw EditorAIError.sessionChanged }
        guard let http = response as? HTTPURLResponse else {
            throw CloudError.message("Invalid server response")
        }
        let result = (try? JSONDecoder().decode(EditorCloudValue.self, from: data)) ?? [:]
        if http.statusCode == 401, authenticated, retry, initialCredentials["refreshToken"].string != nil {
            try synchronizeSelectedProfile()
            guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
            if credentials["refreshToken"] != initialCredentials["refreshToken"] {
                return try await self.request(path, method: method, body: body, authenticated: authenticated, retry: false, rawBody: rawBody)
            }
            if refreshTask == nil {
                refreshTask = Task { try await self.refreshStoredProfile(initialCredentials, origin: origin) }
            }
            guard let task = refreshTask else {
                throw CloudError.message("Unable to refresh session")
            }
            defer { if sessionRevision == revision { refreshTask = nil } }
            do {
                _ = try await task.value
            } catch {
                guard server == origin, let selected = try profiles.selected(),
                      selected["accountId"] == initialCredentials["accountId"],
                      selected["refreshToken"] != initialCredentials["refreshToken"] else { throw error }
            }
            guard server == origin, sessionRevision == revision else { throw EditorAIError.sessionChanged }
            try synchronizeSelectedProfile()
            guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
            return try await self.request(path, method: method, body: body, authenticated: authenticated, retry: false, rawBody: rawBody)
        }
        guard (200..<300).contains(http.statusCode) else {
            throw CloudError.http(http.statusCode, result["error"]["message"].string ?? "Cloud request failed (\(http.statusCode))")
        }
        return result
    }
    /// The server consumes a refresh token once. Finish saving its replacement even if another account is selected.
    private func refreshStoredProfile(_ previous: EditorCloudValue, origin: String) async throws -> EditorCloudValue {
        guard let base = URL(string: origin), Self.isAllowedCloudURL(base),
              let refresh = previous["refreshToken"].string else { throw EditorAIError.sessionChanged }
        var request = URLRequest(url: base.appendingPathComponent("v1/auth/refresh"), timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["refreshToken": refresh])
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CloudError.message("Invalid server response") }
        let result = (try? JSONDecoder().decode(EditorCloudValue.self, from: data)) ?? [:]
        guard (200..<300).contains(http.statusCode) else {
            throw CloudError.http(http.statusCode, result["error"]["message"].string ?? "Cloud request failed (\(http.statusCode))")
        }
        guard let access = result["accessToken"].string, let refresh = result["refreshToken"].string else {
            throw CloudError.message("Cloud returned invalid refreshed credentials.")
        }
        var updated = previous
        updated["accessToken"] = .string(access)
        updated["refreshToken"] = .string(refresh)
        let vault = profiles(for: origin)
        for _ in 0..<20 {
            do {
                _ = try withProfileLock { try vault.rotate(updated, replacing: previous) }
                return updated
            } catch is ProfileStorageBusy {
                try await Task.sleep(for: .milliseconds(50))
            }
        }
        throw ProfileStorageBusy()
    }

    /// A turn-scoped transport: switching accounts or servers invalidates every later tool round.
    func hostedAIGenerator() async throws -> EditorCloudAIConnection {
        let revision = sessionRevision
        guard accountID != nil else { throw CloudError.message("Sign in to Ada Cloud to use AI credits.") }
        let catalog = try await aiCatalog()
        guard catalog.enabled, catalog.capabilities.contains("llm") else { throw CloudError.message("Ada AI is not available on this server yet.") }
        let providers = try await request("/ai/providers")
        guard let provider = providers.array.first(where: { $0["id"].string == "openrouter" && $0["hosted"].bool == true }) else {
            throw CloudError.message("Ada AI is not available on this server yet.")
        }
        let balance = try await aiClient().balance()
        guard !balance.suspended, !balance.closed else { throw CloudError.message("Ada AI is unavailable for this account.") }
        guard balance.allowance > 0 else { throw CloudError.message("Cloud Pro includes 500 AI credits per month. Subscribe to use Ada AI.") }
        guard balance.available > 0 else { throw CloudError.message("Your AI credits are used up. They renew with your monthly Cloud Pro allowance.") }
        guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
        let supportsExternalTools = provider["toolContracts"].array.contains(.integer(Int64(EditorCloudToolCatalog.externalVersion)))
        let supportsStudioPluginTools = provider["toolContracts"].array.contains(.integer(Int64(EditorCloudToolCatalog.pluginVersion)))
        let supportsAssetStoreTools = provider["toolContracts"].array.contains(.integer(Int64(EditorCloudToolCatalog.storeVersion)))
        let supportsRankedAssetStore = provider["toolContracts"].array.contains(.integer(Int64(EditorCloudToolCatalog.rankedStoreVersion)))
        return EditorCloudAIConnection(
            toolContract: provider["toolContract"].int,
            supportsDrafts: provider["toolContracts"].array.contains(.integer(Int64(EditorCloudToolCatalog.draftVersion))),
            supportsExternalTools: supportsExternalTools,
            supportsStudioPluginTools: supportsStudioPluginTools,
            supportsAssetStoreTools: supportsAssetStoreTools,
            supportsRankedAssetStore: supportsRankedAssetStore
        ) { [weak self] input, receive in
            guard let self else { throw EditorAIError.sessionChanged }
            try await self.generateHostedAI(input, revision: revision, receive: receive)
        }
    }

    #if os(iOS) || os(Android)
    private func chatGPTPlanProvider() async throws -> (provider: EditorCloudValue, connectionID: String) {
        let connection = try await request(EditorChatGPTPlanAuthorization.endpoint)
        guard connection["status"].string == "connected",
              let connectionID = connection["connectionID"].string,
              EditorChatGPTPlanAuthorization.validIdentifier(connectionID) else {
            throw CloudError.message("Connect your ChatGPT plan before sending a request.")
        }
        let providers = try await request("/ai/providers").array
        guard let provider = providers.first(where: { $0["transport"].string == "chatgpt-plan" && $0["hosted"].bool == true }),
              let id = provider["id"].string, !id.isEmpty else {
            throw CloudError.message("ChatGPT plan is unavailable. Try again.")
        }
        return (provider, connectionID)
    }

    private static func planModels(from provider: EditorCloudValue) -> [EditorProviderModel] {
        provider["models"].array.compactMap { model in
            guard model["tools"].bool == true, let id = model["id"].string, !id.isEmpty else {
                return nil
            }
            return EditorProviderModel(id: id, title: model["title"].string ?? id)
        }
    }

    func chatGPTPlanModels() async throws -> [EditorProviderModel] {
        Self.planModels(from: try await chatGPTPlanProvider().provider)
    }

    func chatGPTPlanGenerator(model: String) async throws -> EditorCloudAIConnection {
        let revision = sessionRevision
        let (provider, connectionID) = try await chatGPTPlanProvider()
        guard sessionRevision == revision, let providerID = provider["id"].string,
              Self.planModels(from: provider).contains(where: { $0.id == model }) else {
            throw CloudError.message("ChatGPT plan is unavailable. Try again.")
        }
        return EditorCloudAIConnection(toolContract: provider["toolContract"].int) { [weak self] input, receive in
            guard let self else { throw EditorAIError.sessionChanged }
            var planInput = input
            planInput["providerID"] = .string(providerID)
            planInput["model"] = .string(model)
            planInput["billingMode"] = "chatgpt-plan"
            planInput["connectionID"] = .string(connectionID)
            try await self.generateHostedAI(planInput, revision: revision, chatGPTPlan: true, receive: receive)
        }
    }
    #endif

    private func generateHostedAI(
        _ input: EditorCloudValue,
        revision: UUID,
        chatGPTPlan: Bool = false,
        receive: @escaping @Sendable (EditorCloudValue) async throws -> Void
    ) async throws {
        guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
        // Refresh authentication through a read-only call. Never automatically retry a paid submission.
        let admission = try await request(chatGPTPlan ? "/ai/chatgpt-plan" : "/ai/providers")
        if chatGPTPlan {
            guard admission["status"].string == "connected", admission["connectionID"].string == input["connectionID"].string else {
                throw CloudError.message("Connect your ChatGPT plan before sending a request.")
            }
        }
        let path = chatGPTPlan ? "/v1/ai/chatgpt-plan/generate" : "/v1/ai/native/generate"
        guard sessionRevision == revision, let token = credentials["accessToken"].string,
              let base = URL(string: server), Self.isAllowedCloudURL(base),
              let url = URL(string: server.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) else {
            throw EditorAIError.sessionChanged
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(input)
        var parser = EditorCloudAIStream(chatGPTPlan: chatGPTPlan)
        do {
            #if canImport(FoundationNetworking)
            let (data, response) = try await URLSession.shared.data(for: request)
            try Self.validateAIHTTP(response, data: data, chatGPTPlan: chatGPTPlan)
            guard let text = String(bytes: data, encoding: .utf8) else { throw EditorAIError.invalidResponse }
            for line in text.components(separatedBy: .newlines) {
                try Task.checkCancellation()
                guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
                if let event = try parser.event(line: line) { try await receive(event) }
            }
            #else
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            try Self.validateAIHTTP(response, chatGPTPlan: chatGPTPlan)
            for try await line in bytes.lines {
                try Task.checkCancellation()
                guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
                if let event = try parser.event(line: line) { try await receive(event) }
            }
            #endif
            try parser.finish()
        } catch {
            if !chatGPTPlan, sessionRevision == revision { await refreshAICredits(force: true) }
            throw error
        }
        guard sessionRevision == revision else { throw EditorAIError.sessionChanged }
        if !chatGPTPlan { await refreshAICredits(force: true) }
    }

    private static func validateAIHTTP(_ response: URLResponse, data: Data? = nil, chatGPTPlan: Bool = false) throws {
        guard let http = response as? HTTPURLResponse else { throw EditorAIError.invalidResponse }
        guard http.statusCode == 200 else {
            if chatGPTPlan {
                throw CloudError.http(http.statusCode, http.statusCode == 429
                    ? "This app reached a ChatGPT usage limit." : "ChatGPT plan is unavailable. Try again.")
            }
            let message: String
            switch http.statusCode {
            case 401: message = "Sign in to Ada Cloud to use AI credits."
            case 402: message = "Not enough AI credits for this request. Check your balance in Cloud settings."
            case 403: message = "Ada AI is unavailable for this account."
            case 429: message = "Too many AI requests. Please wait and try again."
            default: message = "Ada AI is not available on this server yet."
            }
            throw CloudError.http(http.statusCode, message)
        }
        guard http.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("text/event-stream") == true else { throw EditorAIError.invalidResponse }
    }

    private func invalidateAISession() {
        sessionRevision = UUID()
        refreshTask = nil
        aiCredits.reset(signedIn: accountID != nil && credentials["server"].string == server)
    }

    private func aiClient() throws -> EditorCloudAIClient {
        guard let owner = accountID, let identity = UUID(uuidString: owner),
              credentials["accountId"].string.flatMap(UUID.init(uuidString:)) == identity,
              credentials["server"].string == server else {
            throw CloudError.message("Sign in to Ada Cloud to use AI credits.")
        }
        let revision = sessionRevision
        return EditorCloudAIClient(owner: owner) { [weak self] path, method, body in
            guard let self, self.sessionRevision == revision else { throw EditorAIError.sessionChanged }
            let response = try await self.request(path, method: method, body: body)
            guard self.sessionRevision == revision else { throw EditorAIError.sessionChanged }
            return response
        }
    }

    func refreshAICredits(force: Bool = false) async {
        guard let client = try? aiClient() else {
            aiCredits.reset(signedIn: false)
            return
        }
        await aiCredits.refresh(client: client, force: force)
    }

    func loadAIUsage(restart: Bool = false) async {
        guard let client = try? aiClient() else {
            return
        }
        await aiCredits.loadHistory(client: client, restart: restart)
    }

    func aiCatalog() async throws -> EditorAICatalog { try await aiClient().catalog() }
    func aiQuote(_ input: EditorAIQuoteRequest) async throws -> EditorAIQuote { try await aiClient().quote(input) }
    func aiReservation(id: String) async throws -> EditorAIReservation { try await aiClient().reservation(id: id) }

    func aiReserve(quoteID: String) async throws -> EditorAIReservation {
        do {
            let result = try await aiClient().reserve(quoteID: quoteID)
            await refreshAICredits(force: true)
            return result
        } catch {
            await refreshAICredits(force: true)
            throw error
        }
    }

    func aiCancel(id: String) async throws -> EditorAIReservation {
        do {
            let result = try await aiClient().cancel(id: id)
            await refreshAICredits(force: true)
            return result
        } catch {
            await refreshAICredits(force: true)
            throw error
        }
    }

    #if canImport(AuthenticationServices) && !os(tvOS)
    func presentationAnchor(for _: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(macOS)
            NSApplication.shared.keyWindow ?? ASPresentationAnchor()
        #else
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
        #endif
    }
    #endif
    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
    #if canImport(Security)
    private static func keychainQuery(_ slot: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "org.adaengine.cloud", kSecAttrAccount as String: slot]
    }
    private static func keychainRead(_ slot: String) throws -> Data? {
        var query = keychainQuery(slot)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let result = SecItemCopyMatching(query as CFDictionary, &value)
        guard result == errSecSuccess || result == errSecItemNotFound else {
            throw CloudError.message("Keychain unavailable (\(result))")
        }
        return value as? Data
    }
    private static func keychainWrite(_ data: Data, _ slot: String) throws {
        let result = SecItemUpdate(keychainQuery(slot) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if result == errSecItemNotFound {
            var query = keychainQuery(slot)
            query[kSecValueData as String] = data
            query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
                throw CloudError.message("Unable to save session in Keychain")
            }
        } else if result != errSecSuccess {
            throw CloudError.message("Unable to update Keychain")
        }
    }
    private static func keychainDelete(_ slot: String) { SecItemDelete(keychainQuery(slot) as CFDictionary) }
    #elseif os(Android)
    private static func keychainRead(_ slot: String) throws -> Data? { AndroidStudioCredentials.load(key: "org.adaengine.cloud:" + slot) }
    private static func keychainWrite(_ data: Data, _ slot: String) throws { try AndroidStudioCredentials.save(data, key: "org.adaengine.cloud:" + slot) }
    private static func keychainDelete(_ slot: String) { try? AndroidStudioCredentials.delete(key: "org.adaengine.cloud:" + slot) }
    #elseif os(Linux)
    private static func keychainRead(_ slot: String) throws -> Data? {
        try EditorLinuxCloudAuthentication.read(slot)
    }
    private static func keychainWrite(_ data: Data, _ slot: String) throws {
        try EditorLinuxCloudAuthentication.write(data, slot: slot)
    }
    private static func keychainDelete(_ slot: String) { try? EditorLinuxCloudAuthentication.remove(slot) }
    #elseif os(Windows)
    private static func keychainRead(_ slot: String) throws -> Data? { try EditorWindowsCloudCredentials.read(target: "org.adaengine.cloud/" + slot) }
    private static func keychainWrite(_ data: Data, _ slot: String) throws { try EditorWindowsCloudCredentials.write(data, target: "org.adaengine.cloud/" + slot) }
    private static func keychainDelete(_ slot: String) { EditorWindowsCloudCredentials.delete(target: "org.adaengine.cloud/" + slot) }
    #else
    private static func keychainRead(_ slot: String) throws -> Data? { nil }
    private static func keychainWrite(_ data: Data, _ slot: String) throws {
        throw CloudError.message("Ada Cloud credential storage is unavailable on this platform.")
    }
    private static func keychainDelete(_ slot: String) {}
    #endif
    enum CloudError: LocalizedError {
        case message(String)
        case http(Int, String)
        var errorDescription: String? {
            switch self {
            case let .message(message), let .http(_, message): message
            }
        }
    }
}

#if canImport(AuthenticationServices) && !os(tvOS)
extension EditorCloudAccount: ASWebAuthenticationPresentationContextProviding {}
#endif
