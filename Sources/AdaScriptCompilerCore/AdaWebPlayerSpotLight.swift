import Foundation

/// Validated payload of the `AdaScene.SpotLightComponent` scene component, the cone light Ada Studio authors.
///
/// Validation lives here, apart from the renderer, so an invalid scene is rejected before anything is spawned.
/// Angles are half-angles in degrees, as in Studio.
public struct AdaWebPlayerSpotLight: Equatable, Sendable {
    /// Largest accepted range in meters, inclusive.
    public static let maximumRange = 100_000.0
    /// Largest accepted half-angle in degrees, inclusive.
    public static let maximumConeAngle = 90.0

    public let radiance: [Double]
    public let intensity: Double
    public let range: Double
    public let innerConeAngle: Double
    public let outerConeAngle: Double

    /// - Parameters mirror Studio's payload; every `nil` uses Studio's default.
    /// - Throws: ``AdaWebPlayerProjectError`` for a radiance that is not three finite non-negative numbers, a negative or
    ///   non-finite intensity, a range outside `(0, maximumRange]`, or cone angles that are not finite or violate
    ///   `0 <= inner <= outer`, `0 < outer <= maximumConeAngle`.
    public init(radiance: [Double]?, intensity: Double?, range: Double?, innerConeAngle: Double?, outerConeAngle: Double?) throws {
        let radiance = radiance ?? [1, 1, 1]
        guard radiance.count == 3, radiance.allSatisfy({ $0.isFinite && $0 >= 0 }) else {
            throw AdaWebPlayerProjectError.invalid("Spot light radiance must be three finite non-negative numbers.")
        }
        let intensity = intensity ?? 1
        guard intensity.isFinite, intensity >= 0 else {
            throw AdaWebPlayerProjectError.invalid("Spot light intensity must be finite and not negative.")
        }
        let range = range ?? 10
        guard range.isFinite, range > 0, range <= Self.maximumRange else {
            throw AdaWebPlayerProjectError.invalid("Spot light range must be finite, positive and at most \(Int(Self.maximumRange)).")
        }
        let inner = innerConeAngle ?? 20, outer = outerConeAngle ?? 35
        guard inner.isFinite, outer.isFinite, inner >= 0, outer > 0, outer <= Self.maximumConeAngle, inner <= outer else {
            throw AdaWebPlayerProjectError.invalid(
                "Spot light cone angles must satisfy 0 <= inner <= outer <= \(Int(Self.maximumConeAngle)) degrees, with outer above 0."
            )
        }
        self.radiance = radiance
        self.intensity = intensity
        self.range = range
        self.innerConeAngle = inner
        self.outerConeAngle = outer
    }
}
