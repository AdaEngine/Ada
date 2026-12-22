@testable import AdaCorePipelines
import AdaECS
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
        let dark = try JSONDecoder().decode(
            GlobalIlluminationOccluder3D.self, from: JSONEncoder().encode(GlobalIlluminationOccluder3D(contributesLight: false))
        )
        #expect(dark.isOccluder && !dark.contributesLight)
    }

    @Test("Lighting the neighbours follows occluding unless it is given, so that an earlier non-occluder stays out of the cache")
    func lightContributionFollowsOcclusionUnlessGiven() throws {
        #expect(!GlobalIlluminationOccluder3D(isOccluder: false).contributesLight)
        let lightOnly = GlobalIlluminationOccluder3D(isOccluder: false, contributesLight: true)
        #expect(!lightOnly.isOccluder && lightOnly.contributesLight)
        let earlier = try JSONDecoder().decode(GlobalIlluminationOccluder3D.self, from: Data(#"{"isOccluder": false}"#.utf8))
        #expect(!earlier.isOccluder && !earlier.contributesLight)
        let decoded = try JSONDecoder().decode(GlobalIlluminationOccluder3D.self, from: JSONEncoder().encode(lightOnly))
        #expect(!decoded.isOccluder && decoded.contributesLight)
    }

    @Test("Lighting the neighbours keeps following occluding after creation until it is set, also through a saved scene")
    func lightContributionFollowsLaterOcclusionChanges() throws {
        var occluder = GlobalIlluminationOccluder3D()
        occluder.isOccluder = false
        #expect(!occluder.contributesLight)
        occluder.isOccluder = true
        #expect(occluder.contributesLight)
        // A saved scene keeps the choice open, so that turning occluding off after loading still turns both off.
        var loaded = try JSONDecoder().decode(GlobalIlluminationOccluder3D.self, from: JSONEncoder().encode(occluder))
        loaded.isOccluder = false
        #expect(!loaded.contributesLight)

        var lightOnly = GlobalIlluminationOccluder3D(isOccluder: true, contributesLight: true)
        lightOnly.isOccluder = false
        #expect(lightOnly.contributesLight)
        var dark = GlobalIlluminationOccluder3D()
        dark.contributesLight = false
        dark.isOccluder = false
        dark.isOccluder = true
        #expect(!dark.contributesLight)
        var saved = try JSONDecoder().decode(GlobalIlluminationOccluder3D.self, from: JSONEncoder().encode(lightOnly))
        saved.isOccluder = true
        saved.isOccluder = false
        #expect(saved.contributesLight)
    }

    @Test("Studio edits both choices of the occluder and nothing else")
    @MainActor
    func occluderFieldsAreReflected() throws {
        GlobalIlluminationOccluder3D.registerComponent()
        let descriptor = try #require(ComponentReflectionRegistry.descriptor(named: String(reflecting: GlobalIlluminationOccluder3D.self)))
        #expect(Set(descriptor.fields.map(\.key)) == ["isOccluder", "contributesLight"])
        #expect(descriptor.fields.allSatisfy { $0.isWritable })
        let written = try #require(descriptor.writing(.bool(false), toField: "isOccluder", in: GlobalIlluminationOccluder3D()))
        #expect(descriptor.readPayload(from: written) == ["isOccluder": .bool(false), "contributesLight": .bool(false)])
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
        #expect(occluder.isOccluder && occluder.contributesLight)
    }

    @Test("data-model.md Statistics: the screen probe debug view decodes, and a snapshot reports its probes")
    func screenProbeViewAndSnapshotFields() throws {
        #expect(GlobalIlluminationDebugView3D(rawValue: "screenProbes")?.rawValue == "screenProbes", "The view has no screen probe debug view")
        let decoded = try JSONDecoder().decode(Environment3D.self, from: Data(#"{"globalIlluminationDebugView": "screenProbes"}"#.utf8))
        #expect(decoded.globalIlluminationDebugView.rawValue == "screenProbes")
        let encoded = try JSONEncoder().encode(Render3DGlobalIlluminationStatistics.Snapshot())
        let keys = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any]).keys
        for field in ["regularProbes", "extraProbeBudget", "probeMemoryBytes"] {
            #expect(keys.contains(field), "The snapshot has no \(field)")
        }
    }
}
