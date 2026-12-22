@testable import AdaScripting
import AdaUI
import Foundation
import Testing

@MainActor
struct SpatialDeclarationTests {
    private let code = """
    struct HeroCard: View {
        let title: String
        var body: some View {
            VStack {
                Text(title)
                Button("Choose") { choose() }
            }
        }
    }

    struct HeroPanels: View {
        let lift: Float = 0.4
        var body: some View {
            SpatialView {
                Attachment(id: "hero-card") {
                    HeroCard(title: "Knight")
                }
                .frame(width: 0.18, height: 0.26)
                .position(x: 0, y: lift, z: 1)
                .offset(z: 0.1)
                .rotation3DEffect(0.25, axis: .x)
                .billboard(.camera)
            }
        }
    }
    """

    @Test func childWorldInputsRefreshOnlyTheirPanel() throws {
        let code = """
        struct Health: View {
            @component let health: HitPoints
            var body: some View { Text(String(health.hp)) }
        }
        struct Cards: View {
            var body: some View {
                SpatialView {
                    Attachment(id: "health") { Health() }
                    Attachment(id: "title") { Text("Hero") }
                }
            }
        }
        """
        let context = UIBindingContext()
        let key = NativeViewWorldSystem.childKey("Health", "health")
        context.set(key, to: .object(["hp": .number(42)]))
        let session = try NativeViewSession(sources: [.init(path: "Cards.ada", source: code)], registry: NativeViewRegistry(), context: context)
        let view = try session.observed("Cards", source: .init(kind: .script))
        let group = try #require(view.spatialGroup)
        let before = try group.make()
        context.set(key, to: .object(["hp": .number(21)]))
        let after = try group.make()
        try #require(before.count == 2 && after.count == 2)
        #expect(before[0].scriptIdentity !== after[0].scriptIdentity)
        #expect(before[1].scriptIdentity === after[1].scriptIdentity)
    }

    @Test func invalidModifier() throws {
        let invalid = code.replacingOccurrences(of: "axis: .x", with: "axis: .unknown")
        let session = try NativeViewSession(sources: [.init(path: "Cards.ada", source: invalid)], registry: NativeViewRegistry(), context: UIBindingContext())
        #expect(throws: (any Error).self) {
            _ = try session.observed("HeroPanels", source: .init(kind: .script))
        }
    }

    @Test func nativePanels() throws {
        let context = UIBindingContext()
        context.on("choose") { _ in }
        let session = try NativeViewSession(sources: [.init(path: "Cards.ada", source: code)], registry: NativeViewRegistry(), context: context)
        let view = try session.observed("HeroPanels", source: .init(kind: .script))
        let group = try #require(view.spatialGroup)
        let first = try #require(group.make().first)
        #expect(first.size.width == 0.18)
        #expect(first.position.z == 1.1)
        #expect(first.facing == .camera)
        context.set("lift", to: .number(0.55))
        let next = try #require(group.make().first)
        #expect(first.id == next.id)
        #expect(next.position.y == 0.55)
    }
}
