import AdaUtils
import Foundation

/// Platform integration supplied by the embedding application for text links.
public struct OpenURLAction: Sendable {
    private let handler: @MainActor @Sendable (URL) -> Void
    private var relativeLinkResolver: (@MainActor @Sendable (URL) -> URL?)?

    public init(_ handler: @escaping @MainActor @Sendable (URL) -> Void) { self.handler = handler }

    /// Resolves relative text links using a scope supplied by the embedding view.
    public func resolvingRelativeLinks(_ resolve: @escaping @MainActor @Sendable (URL) -> URL?) -> Self {
        var action = self
        action.relativeLinkResolver = resolve
        return action
    }

    @MainActor public func callAsFunction(_ url: URL) { handler(url) }

    @MainActor func openTextLink(_ destination: String) {
        guard let url = URL(string: destination) else {
            return
        }
        if let scheme = url.scheme?.lowercased() {
            guard ["https", "http", "mailto"].contains(scheme) else {
                return
            }
            handler(url)
        } else if let resolved = relativeLinkResolver?(url) {
            handler(resolved)
        }
    }
}

extension EnvironmentValues {
    @Entry public var openURL: OpenURLAction = OpenURLAction { _ in }
}
