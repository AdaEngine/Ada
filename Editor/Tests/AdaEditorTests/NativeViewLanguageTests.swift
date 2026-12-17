import Foundation
import GravityLanguageCore
import Testing

struct NativeViewLanguageTests {
    @Test
    func scopedInputsAndTypedBuilders() {
        let source = """
        struct Panel<Meter: View>: View {
            let value: Float
            @ViewBuilder let meter: (Float) -> Meter
            var body: some View { meter(value) }
        }
        struct Battle: View {
            let health: Float
            var body: some View {
                Panel(value: health) { amount in
                    Rectangle(color: .green).frame(width: amount * 2, height: 12)
                }
            }
        }
        """
        let diagnostics = GravityLanguageService().analyze(text: source).diagnostics
        #expect(diagnostics.isEmpty)
        let bad = source.replacingOccurrences(of: "amount *", with: "typo *")
        #expect(GravityLanguageService().analyze(text: bad).diagnostics.contains { $0.message == "Unknown value 'typo'" })
    }

    @Test
    func offersNativeConstructorsAndChecksTheirArguments() {
        let service = GravityLanguageService()
        let prefix = "struct HUD: View { var body: some View { "
        let completions = service.completions(text: prefix, position: .init(line: 0, utf16Column: prefix.utf16.count))
        for label in ["List", "ForEach", "Rectangle", "Button", "ScrollView", "Section"] {
            #expect(completions.contains { $0.label == label })
        }
        let invalid = prefix + "Text(42) } }"
        #expect(service.analyze(text: invalid).diagnostics.contains { $0.message.contains("String") })
    }
}
