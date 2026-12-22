#if os(iOS) || os(Android)
@_spi(AdaEngine) import AdaEngine
import Foundation
#if os(iOS)
import UIKit
#endif

struct MobileChatGPTPlanSettings: View {
    private enum Connection: String {
        case disconnected, connected, declined, limited
    }

    let chooseModel: () -> Void

    @Environment(\.theme) private var theme
    @State private var connection: Connection?
    @State private var label: String?
    @State private var issue: String?
    @State private var operation: Task<Void, Never>?
    @State private var authorizing = false
    @State private var firstConnection = false
    @State private var operationID = UUID()
    private let cloud = EditorCloudAccount.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let connection {
                Text(L10n.text("ChatGPT plan")).font(MobileEditorFont.navigationFont(size: 20))
                if let label {
                    Text(label).font(MobileEditorFont.font(size: 13))
                }
                Text(L10n.tr(issue ?? description(for: connection)))
                    .font(MobileEditorFont.font(size: 13))
                    .foregroundColor(theme.editorColors.muted)
                if connection == .disconnected || connection == .declined {
                    MobileEditorPrimaryButton(title: "Continue with ChatGPT") { startAuthorization() }
                        .disabled(operation != nil)
                }
                if firstConnection {
                    Text(L10n.text("Your ChatGPT plan is connected. Select a model to use it for eligible requests."))
                        .font(MobileEditorFont.font(size: 13))
                    Button(L10n.text("Got it")) { firstConnection = false }
                        .frame(minHeight: 44)
                }
                if connection == .connected {
                    MobileEditorPrimaryButton(title: "Choose ChatGPT plan model", action: chooseModel)
                        .disabled(operation != nil)
                }
                if connection == .connected || connection == .limited {
                    Button(L10n.text("Change ChatGPT account")) { startAuthorization() }
                        .frame(minHeight: 44)
                        .disabled(operation != nil)
                }
                if authorizing {
                    MobileEditorPrimaryButton(title: "Cancel") { operation?.cancel() }
                }
                if connection == .connected || connection == .limited {
                    MobileEditorPrimaryButton(title: "Manage usage") {
                        MobileChatGPTPlanUsage.open()
                    }
                }
                if connection != .disconnected {
                    MobileEditorPrimaryButton(title: "Disconnect") {
                        run {
                            _ = try await cloud.request(EditorChatGPTPlanAuthorization.endpoint, method: "DELETE")
                            try Task.checkCancellation()
                            firstConnection = false
                            self.connection = .disconnected
                            label = nil
                            try await load()
                        }
                    }.disabled(operation != nil)
                }
            }
        }
        .foregroundColor(theme.editorColors.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { reload() }
        .onChange(of: cloud.accountID) { _, _ in reload() }
        .onChange(of: cloud.server) { _, _ in reload() }
        .onDisappear { operation?.cancel() }
    }

    private func description(for connection: Connection) -> String {
        if authorizing {
            return "Waiting for ChatGPT…"
        }
        switch connection {
        case .disconnected: return "Use your ChatGPT plan for eligible agent requests."
        case .connected: return "ChatGPT plan usage is enabled."
        case .declined: return "Plan usage is disabled. Reconnect to grant permission."
        case .limited: return "This app reached a ChatGPT usage limit."
        }
    }

    private func reload() {
        operation?.cancel()
        operationID = UUID()
        operation = nil
        authorizing = false
        firstConnection = false
        connection = nil
        label = nil
        guard cloud.accountID != nil else {
            return
        }
        run { try await load() }
    }

    private func load() async throws {
        let value = try await cloud.request(EditorChatGPTPlanAuthorization.endpoint)
        try Task.checkCancellation()
        connection = Connection(rawValue: value["status"].string ?? "")
        label = value["account"].string
    }

    private func startAuthorization() {
        let wasConnected = connection == .connected || connection == .limited
        run(authorization: true) {
            try await cloud.authorizeChatGPTPlan()
            try await load()
            firstConnection = !wasConnected && connection == .connected
        }
    }

    private func run(authorization: Bool = false, _ action: @escaping @MainActor () async throws -> Void) {
        guard operation == nil else {
            return
        }
        issue = nil
        authorizing = authorization
        let id = UUID()
        operationID = id
        operation = Task { @MainActor in
            defer {
                if operationID == id {
                    operation = nil
                    authorizing = false
                }
            }
            do {
                try await action()
            } catch {
                if operationID == id && !Task.isCancelled { issue = "ChatGPT plan is unavailable. Try again." }
            }
        }
    }
}

struct MobileChatGPTPlanUsage: View {
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Text(L10n.text("ChatGPT plan"))
                .foregroundColor(theme.editorColors.muted)
            Button(L10n.text("Manage usage"), action: Self.open)
                .foregroundColor(theme.editorColors.text)
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
        }
        .font(MobileEditorFont.font(size: 12))
    }

    static func open() {
        guard let url = URL(string: "https://chatgpt.com/settings/usage") else {
            return
        }
        #if os(Android)
        _ = try? AndroidStudioHost.call("open.url", text: url.absoluteString)
        #else
        UIApplication.shared.open(url)
        #endif
    }
}
#endif
