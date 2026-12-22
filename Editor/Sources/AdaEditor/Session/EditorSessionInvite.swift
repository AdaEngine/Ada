//
//  EditorSessionInvite.swift
//  AdaEditor
//

import Foundation

/// `adaeditor://session/join?code=XXXX-XXXX`
///
/// A link carries only the code. Studio joins on the Cloud server it is already
/// configured for, so a link can never send the account elsewhere.
struct EditorSessionInvite: Equatable, Sendable {
    let code: String

    init?(code: String) {
        let compact = code.filter { !$0.isWhitespace && $0 != "-" }.uppercased()
        let alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
        guard compact.count == 8, compact.allSatisfy({ alphabet.contains($0) }) else {
            return nil
        }
        self.code = compact
    }

    init?(url: URL) {
        guard Self.isSessionLink(url), url.path == "/join", url.user == nil, url.password == nil,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let code = items.first(where: { $0.name == "code" })?.value else {
            return nil
        }
        self.init(code: code)
    }

    static func isSessionLink(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "adaeditor" && url.host?.lowercased() == "session"
    }

    static func fromLaunchArguments(_ arguments: [String]) -> Self? {
        let callback = "--cloud-callback="
        for argument in arguments {
            let address = argument.hasPrefix(callback) ? String(argument.dropFirst(callback.count)) : argument
            if let url = URL(string: address), let invite = Self(url: url) {
                return invite
            }
        }
        return nil
    }

    var formattedCode: String {
        "\(code.prefix(4))-\(code.suffix(4))"
    }
}
