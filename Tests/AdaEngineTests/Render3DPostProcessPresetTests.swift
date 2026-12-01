#if os(macOS) || os(Windows) || os(Linux)
import AdaAssets
import Foundation
import Testing

@testable import AdaCorePipelines

/// Look presets copy exposure, bloom and vignette values without touching other post-process settings.
@Suite("3D post-process look presets")
struct Render3DPostProcessPresetTests {
    @Test func neutralPresetEqualsEngineDefaults() {
        #expect(PostProcessPreset3D.neutral.settings == PostProcess3D())
    }

    @Test func filmicPresetEnablesExposureBloomAndVignette() {
        let settings = PostProcessPreset3D.filmic.settings
        #expect(settings.toneMapper == .aces)
        #expect(settings.exposureEV == 0)
        #expect(settings.autoExposure.isEnabled)
        #expect(settings.autoExposure.speedUp == 1)
        #expect(settings.autoExposure.speedDown == 3)
        #expect(settings.bloom.isEnabled)
        #expect(settings.vignette.intensity == 0.4)
        #expect(!settings.depthOfField.isEnabled)
        #expect(!settings.motionBlur.isEnabled)
    }

    @Test func applyingPreservesSettingsThePresetDoesNotOwn() {
        var settings = PostProcess3D()
        settings.colorGrading.saturation = 1.3
        settings.depthOfField = DepthOfField3D(isEnabled: true, focusDistance: 7)
        settings.lens.filmGrain = 0.05
        settings.motionBlur.isEnabled = true

        let applied = PostProcessPreset3D.filmic.applied(to: settings)

        #expect(applied.colorGrading == settings.colorGrading)
        #expect(applied.depthOfField == settings.depthOfField)
        #expect(applied.lens == settings.lens)
        #expect(applied.motionBlur == settings.motionBlur)
        #expect(applied.bloom == PostProcessPreset3D.filmic.settings.bloom)
        #expect(applied.autoExposure == PostProcessPreset3D.filmic.settings.autoExposure)
    }

    @Test func matchingFindsTheAppliedPresetAndIgnoresUnownedSettings() {
        var settings = PostProcessPreset3D.filmic.applied(to: PostProcess3D())
        settings.depthOfField.isEnabled = true
        #expect(PostProcessPreset3D.matching(settings) == .filmic)
        #expect(PostProcessPreset3D.matching(PostProcess3D()) == .neutral)
    }

    /// Mirrors the code example in the CameraLook article.
    @Test func articleExampleProducesTheFilmicEnvironment() {
        var environment = Environment3D()
        environment.postProcess = PostProcessPreset3D.filmic.applied(to: environment.postProcess)
        #expect(environment.postProcess == PostProcessPreset3D.filmic.settings)
    }

    @Test func editingAnOwnedValueMatchesNoPreset() {
        var settings = PostProcessPreset3D.filmic.settings
        settings.bloom.intensity += 0.1
        #expect(PostProcessPreset3D.matching(settings) == nil)
    }
}
#endif
