import Testing

@testable import AdaEditor

@Suite
struct EditorStarterHumanoidPickerTests {
    @Test func the3DPickerOffersBothStarterHumanoidTemplates() {
        let names = Set(EditorSceneEntityTemplateGroup.threeD.templates.map(\.title))
        #expect(names.contains("3D Character"), "The 3D picker offers a starter character.")
        #expect(names.contains("Humanoid Rig"))
    }
}
