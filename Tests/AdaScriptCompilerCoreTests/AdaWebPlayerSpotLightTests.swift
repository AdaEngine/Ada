import AdaScriptCompilerCore
import Testing

@Suite("Web Player spot light scene component")
struct AdaWebPlayerSpotLightTests {
    @Test("Studio's default payload is accepted unchanged")
    func studioDefaults() throws {
        let light = try AdaWebPlayerSpotLight(radiance: [1, 1, 1], intensity: 1, range: 10, innerConeAngle: 20, outerConeAngle: 35)
        #expect(light.range == 10)
        #expect(light.innerConeAngle == 20)
        #expect(light.outerConeAngle == 35)
    }

    @Test("Missing fields use Studio's defaults")
    func defaults() throws {
        let light = try AdaWebPlayerSpotLight(radiance: nil, intensity: nil, range: nil, innerConeAngle: nil, outerConeAngle: nil)
        #expect(light.radiance == [1, 1, 1])
        #expect(light.intensity == 1)
        #expect(light.range == 10)
        #expect(light.innerConeAngle == 20)
        #expect(light.outerConeAngle == 35)
    }

    @Test("An inner angle equal to the outer angle is accepted; a larger one is not")
    func coneOrder() throws {
        _ = try AdaWebPlayerSpotLight(radiance: nil, intensity: nil, range: nil, innerConeAngle: 30, outerConeAngle: 30)
        #expect(throws: AdaWebPlayerProjectError.self) {
            try AdaWebPlayerSpotLight(radiance: nil, intensity: nil, range: nil, innerConeAngle: 40, outerConeAngle: 30)
        }
    }

    @Test("Invalid ranges are rejected", arguments: [0.0, -1.0, .infinity, .nan, 100_000.5])
    func invalidRange(range: Double) {
        #expect(throws: AdaWebPlayerProjectError.self) {
            try AdaWebPlayerSpotLight(radiance: nil, intensity: nil, range: range, innerConeAngle: nil, outerConeAngle: nil)
        }
    }

    @Test("Invalid cone angles are rejected", arguments: [(-1.0, 35.0), (20.0, 0.0), (20.0, 90.5), (.nan, 35.0), (20.0, .infinity)])
    func invalidAngles(inner: Double, outer: Double) {
        #expect(throws: AdaWebPlayerProjectError.self) {
            try AdaWebPlayerSpotLight(radiance: nil, intensity: nil, range: nil, innerConeAngle: inner, outerConeAngle: outer)
        }
    }

    @Test("Invalid radiance or intensity is rejected")
    func invalidColor() {
        for radiance in [[1.0, 1.0], [1.0, 1.0, .nan], [-1.0, 1.0, 1.0], [1.0, 1.0, 1.0, 1.0]] {
            #expect(throws: AdaWebPlayerProjectError.self) {
                try AdaWebPlayerSpotLight(radiance: radiance, intensity: nil, range: nil, innerConeAngle: nil, outerConeAngle: nil)
            }
        }
        for intensity in [-0.5, .infinity, .nan] {
            #expect(throws: AdaWebPlayerProjectError.self) {
                try AdaWebPlayerSpotLight(radiance: nil, intensity: intensity, range: nil, innerConeAngle: nil, outerConeAngle: nil)
            }
        }
    }
}
