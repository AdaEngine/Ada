@testable import AdaEditor
import Foundation
import Testing

@Suite
struct MobileWorkspaceTests {
    @Test
    func remembersLastOpenedAcrossAnIndexRewrite() throws {
        let id = UUID()
        let json = """
        [{"id":"\(id)","title":"Orbit","lastOpenedAt":12345},{"id":"\(UUID())","title":"Legacy"}]
        """
        let projects = try JSONDecoder().decode([MobileEditorProject].self, from: Data(json.utf8))
        let encoded = try JSONEncoder().encode(projects)
        let rows = try #require(JSONSerialization.jsonObject(with: encoded) as? [[String: Any]])
        #expect(rows[0]["lastOpenedAt"] as? Int == 12345)
        #expect(rows[1]["lastOpenedAt"] == nil)
        #expect(projects.first?.id == id)
    }
}
