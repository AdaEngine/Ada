import AdaUI
import Foundation
import Testing

struct WorldSpaceCodingTests {
    @Test func worldMode() throws {
        let json = #"{"source":{"path":"Panel.ui","kind":"ui"},"behaviour":"worldSpace","width":0.32,"height":0.11,"billboard":"camera","depthTest":false}"#
        let panel = try? JSONDecoder().decode(UIComponent.self, from: Data(json.utf8))
        #expect(panel?.behaviour.rawValue == "worldSpace")
        if let panel {
            let encoded = try JSONEncoder().encode(panel)
            let fields = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
            #expect(fields["width"] as? Double == 0.32)
            #expect(fields["billboard"] as? String == "camera")
            #expect(fields["depthTest"] as? Bool == false)
        }
    }
}
