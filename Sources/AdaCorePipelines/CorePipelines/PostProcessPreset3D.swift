/// Named sets of post-process values for a camera's overall look.
///
/// A preset is applied by copying its values into a ``PostProcess3D``. Scenes store
/// the resulting values, never the preset name. A preset owns the tone mapper,
/// exposure, auto exposure, bloom and vignette; applying it leaves color grading,
/// depth of field, lens and motion blur unchanged.
public enum PostProcessPreset3D: String, Codable, Sendable, CaseIterable {
    /// The engine defaults: ACES tone mapping, every other effect off.
    case neutral
    /// Eye adaptation, soft bloom, a light vignette and ACES tone mapping.
    case filmic

    /// The preset values on top of the engine defaults.
    public var settings: PostProcess3D {
        self.applied(to: PostProcess3D())
    }

    /// Returns `settings` with every preset-owned field replaced by this preset's value.
    public func applied(to settings: PostProcess3D) -> PostProcess3D {
        var result = settings
        let defaults = PostProcess3D()
        switch self {
        case .neutral:
            result.exposureEV = defaults.exposureEV
            result.toneMapper = defaults.toneMapper
            result.autoExposure = defaults.autoExposure
            result.bloom = defaults.bloom
            result.vignette = defaults.vignette
        case .filmic:
            result.exposureEV = 0
            result.toneMapper = .aces
            result.autoExposure = AutoExposure3D(isEnabled: true, minimumEV: -3, maximumEV: 3, speedUp: 1, speedDown: 3)
            result.bloom = Bloom3D(isEnabled: true, intensity: 0.3, threshold: 0.8, softKnee: 0.5, scatter: 0.7)
            result.vignette = Vignette3D(intensity: 0.4, radius: 0.75, smoothness: 0.4)
        }
        return result
    }

    /// The preset whose values `settings` equals in every preset-owned field, or `nil`.
    public static func matching(_ settings: PostProcess3D) -> PostProcessPreset3D? {
        allCases.first { $0.applied(to: settings) == settings }
    }
}
