@testable import AdaCorePipelines
import Foundation
import Testing

@Suite("Global illumination settings")
struct GlobalIllumination3DSettingsTests {
    @Test
    func newCamerasAndProjectsResolveToOff() {
        let environment = Environment3D()
        #expect(environment.globalIllumination == .projectDefault)
        #expect(environment.globalIlluminationDebugView == .none)
        #expect(GlobalIlluminationProjectDefault3D().method == .off)
        #expect(GlobalIlluminationOccluder3D().isOccluder)
    }

    @Test(arguments: [
        (GlobalIlluminationMethod3D.projectDefault, GlobalIlluminationMethod3D.off, GlobalIlluminationMethod3D.off),
        (.projectDefault, .dynamic, .dynamic),
        (.projectDefault, .projectDefault, .off),
        (.off, .dynamic, .off),
        (.dynamic, .off, .dynamic)
    ])
    func theCameraChoiceOverridesTheProjectDefault(
        camera: GlobalIlluminationMethod3D, project: GlobalIlluminationMethod3D, expected: GlobalIlluminationMethod3D
    ) {
        var environment = Environment3D()
        environment.globalIllumination = camera
        #expect(environment.resolvedGlobalIllumination(projectDefault: .init(method: project)) == expected)
    }

    @Test
    func pathTracingTakesPrecedence() {
        var environment = Environment3D()
        environment.globalIllumination = .dynamic
        environment.pathTracing.isEnabled = true
        #expect(environment.resolvedGlobalIllumination(projectDefault: .init(method: .dynamic)) == .off)
    }

    @Test
    func settingsSurviveEncoding() throws {
        var environment = Environment3D()
        environment.globalIllumination = .dynamic
        environment.globalIlluminationDebugView = .skyVisibility
        let decoded = try JSONDecoder().decode(Environment3D.self, from: JSONEncoder().encode(environment))
        #expect(decoded.globalIllumination == .dynamic)
        #expect(decoded.globalIlluminationDebugView == .skyVisibility)
        let occluder = try JSONDecoder().decode(
            GlobalIlluminationOccluder3D.self, from: JSONEncoder().encode(GlobalIlluminationOccluder3D(isOccluder: false))
        )
        #expect(!occluder.isOccluder)
    }

    @Test
    func scenesFromEarlierVersionsAndUnknownValuesDecodeToTheDefaults() throws {
        let earlier = try JSONDecoder().decode(Environment3D.self, from: Data("{}".utf8))
        #expect(earlier.globalIllumination == .projectDefault)
        #expect(earlier.globalIlluminationDebugView == .none)
        let unknown = try JSONDecoder().decode(
            Environment3D.self,
            from: Data(#"{"globalIllumination": "hologram", "globalIlluminationDebugView": "rainbow"}"#.utf8)
        )
        #expect(unknown.globalIllumination == .projectDefault)
        #expect(unknown.globalIlluminationDebugView == .none)
        let occluder = try JSONDecoder().decode(GlobalIlluminationOccluder3D.self, from: Data("{}".utf8))
        #expect(occluder.isOccluder)
    }
}
