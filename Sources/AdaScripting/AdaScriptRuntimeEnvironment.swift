import AdaScriptCompilerCore
import Foundation

/// A snapshot belongs to the executing process. A game launched by Studio still has a game host.
extension AdaScriptEnvironment {
    public static func running(host: AdaScriptHost = .game) -> Self {
        #if canImport(Darwin)
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let actual = AdaScriptVersion(
            UInt32(clamping: version.majorVersion), UInt32(clamping: version.minorVersion), UInt32(clamping: version.patchVersion)
        )
        return Self(osVersion: actual, host: host)
        #else
        return Self(host: host)
        #endif
    }
}

extension AdaScriptBuildContext {
    /// Tools and commands compile for the process that runs them, regardless of the game's target.
    public static func studio(version: AdaScriptVersion?) -> Self {
        Self(target: .running(host: .studio(version: version)))
    }

    /// Entering Play or a test session always drops any enclosing editor identity.
    var forGameplay: Self {
        guard target.host != .game else {
            return self
        }
        return Self(
            configuration: configuration,
            defines: Array(defines),
            target: .init(platform: target.platform, osVersion: target.osVersion, engineVersion: target.engineVersion)
        )
    }
}
