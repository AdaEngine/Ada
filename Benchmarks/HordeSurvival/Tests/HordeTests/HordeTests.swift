import Foundation
@testable import HordeKit
import Testing

@Suite struct HordeTests {
    @Test func populationPreset() throws {
        #expect(try Options([]).enemies == 100_000)
        #expect(try Options(["--enemies", "200000"]).enemies == 200000)
    }

    @Test func referenceComparison() throws {
        for enabled in [false, true] {
            let options = try Options(enabled ? ["--profile", "--reference"] : ["--profile"])
            let payload = try JSONEncoder().encode(options)
            let fields = try #require(JSONSerialization.jsonObject(with: payload) as? [String: Any])
            #expect(fields["reference"] as? Bool == enabled)
        }
    }
}
