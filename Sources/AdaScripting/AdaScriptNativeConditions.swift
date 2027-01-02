#if canImport(GravityAOT)
import AdaScriptCompilerCore
import GravityAOT

/// Native entry points, including Swift interfaces, share one read-only view of the player.
final class NativeConditions: NativeSuspensionSafeHostObject {
    static let game = NativeConditions(environment: .running())

    let environment: AdaScriptEnvironment

    init(environment: AdaScriptEnvironment) {
        self.environment = environment
    }

    var globals: [String: NativeValue] {
        Dictionary(uniqueKeysWithValues: AdaScriptAvailability.nativeGlobals.map { ($0, .host(self)) })
    }

    func call(_ method: String, arguments: [NativeValue]) throws -> NativeValue? {
        guard case let .string(subject) = arguments.first else {
            return nil
        }
        if method == "__adaOS", arguments.count == 1 {
            return .boolean(environment.platform.rawValue == subject)
        }
        let required = method == "__adaRequireAvailable"
        guard required || method == "__adaAvailable", arguments.count == (required ? 5 : 4),
              case let .integer(major) = arguments[1], let major = UInt32(exactly: major),
              case let .integer(minor) = arguments[2], let minor = UInt32(exactly: minor),
              case let .integer(patch) = arguments[3], let patch = UInt32(exactly: patch) else { return nil }
        let minimum = AdaScriptVersion(major, minor, patch)
        let allowed = environment.isAvailable(subject, minimum: minimum)
        if required, !allowed {
            guard case let .string(name) = arguments[4] else {
                return nil
            }
            throw AdaScriptError.compilation(["\(name) requires \(subject) \(minimum) or later"])
        }
        return .boolean(allowed)
    }
}
#endif
