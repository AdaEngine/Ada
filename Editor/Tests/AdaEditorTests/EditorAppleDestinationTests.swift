#if os(macOS)
import Testing

@testable import AdaEditor

@Suite struct EditorAppleDestinationTests {
    @Test @MainActor func filterMatchesDisplayedMacName() {
        let previous = EditorLocalization.shared.preference
        defer { EditorLocalization.shared.preference = previous }
        EditorLocalization.shared.preference = .russian
        #expect(EditorAppleDestination.mac.matches("Мой Mac"))
        #expect(EditorAppleDestination.mac.matches("My Mac"))
    }

    @Test func standaloneIncludesAllApplePlatforms() {
        let platforms = EditorRunDestination.toolbarDestinations
        #expect(platforms.contains(.visionOS))
        #expect(platforms.contains(.iPadOS))
        #expect(platforms.contains(.macOS))
    }
}
#endif
