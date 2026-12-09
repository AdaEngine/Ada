import Foundation

/// Validated payload of the `AdaScene.ModelAnimationPlayback3DComponent` scene component.
///
/// The clip name is not checked against the model here: a missing clip is a runtime condition the engine ignores,
/// not an invalid scene.
public struct AdaWebPlayerModelAnimationPlayback: Equatable, Sendable {
    /// Largest accepted transition duration in seconds, inclusive.
    public static let maximumTransitionDuration = 3_600.0

    public let clip: String
    public let speed: Double
    public let transitionDuration: Double

    /// - Throws: ``AdaWebPlayerProjectError`` for a speed that is not finite, or a transition duration that is not
    ///   finite, negative, or above ``maximumTransitionDuration``.
    public init(clip: String?, speed: Double?, transitionDuration: Double?) throws {
        let speed = speed ?? 1
        guard speed.isFinite else { throw AdaWebPlayerProjectError.invalid("Model animation speed must be finite.") }
        let transition = transitionDuration ?? 0.22
        guard transition.isFinite, transition >= 0, transition <= Self.maximumTransitionDuration else {
            throw AdaWebPlayerProjectError.invalid(
                "Model animation transition duration must be finite, not negative and at most \(Int(Self.maximumTransitionDuration)) seconds."
            )
        }
        self.clip = clip ?? ""
        self.speed = speed
        self.transitionDuration = transition
    }
}
