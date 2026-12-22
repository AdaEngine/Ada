import AdaPackageManifestTool
import Foundation
import Testing

@Suite("Storm Pass Studio compatibility")
struct StormPassPackageTests {
    @Test func openingShowcaseKeepsCheckout() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appendingPathComponent("Showcases/StormPass/Package.swift")
        let original = try String(contentsOf: url, encoding: .utf8)
        let first = try PackageManifestEditor.edit(original, command: .ensureAdaEngineDependency(targetName: nil))
        #expect(!first.changed)
        #expect(first.manifest == original)
        let second = try PackageManifestEditor.edit(first.manifest, command: .ensureAdaEngineDependency(targetName: nil))
        #expect(!second.changed)
    }
}
