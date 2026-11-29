import Foundation

/// Errors delivered to plugin UI keep their translation key and arguments, so values such as a
/// host name or an HTTP status stay out of translation keys.
protocol EditorStudioLocalizedError: Error {
    var studioMessage: EditorLocalizedMessage { get }
}

extension EditorLocalizedMessage {
    /// The translatable message for an error crossing the plugin boundary.
    static func studio(_ error: any Error) -> EditorLocalizedMessage {
        if let error = error as? any EditorStudioLocalizedError {
            return error.studioMessage
        }
        return EditorLocalizedMessage(stringLiteral: String(error.localizedDescription.prefix(512)))
    }
}

extension EditorStudioNetworkPolicy.Failure: EditorStudioLocalizedError {
    var studioMessage: EditorLocalizedMessage {
        switch self {
        case .pattern: "Invalid Studio plugin network URL rule."
        case let .denied(host, operation): "Studio plugin network access denied for \(host) (\(operation.rawValue))."
        }
    }
}

extension EditorStudioNetworkService.Failure: EditorStudioLocalizedError {
    var studioMessage: EditorLocalizedMessage {
        switch self {
        case .invalidRequest: "Invalid Studio plugin network request."
        case .invalidResponse: "The server returned an invalid response."
        case .invalidRange: "The server returned an invalid download range."
        case .invalidFile: "The downloaded file failed validation."
        case .busy: "This download is already running."
        case .unavailable: "The Studio plugin network request was interrupted."
        case .limit: "The Studio plugin network limit was exceeded."
        case let .http(status): "The server returned HTTP \(status)."
        }
    }
}

extension EditorStudioPluginCredentials.Failure: EditorStudioLocalizedError {
    var studioMessage: EditorLocalizedMessage {
        switch self {
        case .signedOut: "Sign in again to continue."
        case .code: "Paste the authorization code shown after sign-in."
        case let .provider(message): "The sign-in service rejected the request: \(message)"
        case .storage: "Secure credential storage is unavailable on this platform."
        case .network: "The sign-in service could not be reached. Try again."
        }
    }
}

extension EditorStudioPluginArchive.Failure: EditorStudioLocalizedError {
    var studioMessage: EditorLocalizedMessage {
        switch self {
        case .archive: "The downloaded archive is invalid or unsupported."
        case .model: "The download does not contain a supported GLB model."
        }
    }
}

extension EditorStudioPluginLibrary.Failure: EditorStudioLocalizedError {
    var studioMessage: EditorLocalizedMessage {
        switch self {
        case .listing: "The Studio plugin action is unavailable."
        case .name: "Enter an asset name between 1 and 120 characters."
        case .unavailable: "This asset is no longer available in the library."
        case .file: "Choose a supported local asset file."
        case .location: "The external asset library location is unavailable."
        case .choose: "Choose which model to import from the download."
        }
    }
}
