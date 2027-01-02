import Foundation
import Testing

@testable import AdaRender
@testable import AdaText

struct HarfBuzzShaperTests {
    @Test
    func repeatedGlyphLookupsShareMetricsWithinTheOwningFont() async throws {
        try Self.setupHeadlessRenderEngineIfNeeded()
        let handle = FontResource.system(weight: .regular, emFontScale: 52).handle
        let scalar = UnicodeScalar("A").value
        let first = try #require(handle.getGlyph(for: scalar))
        let index = first.glyphIndex
        let indexed = try #require(handle.getGlyph(forGlyphIndex: index))
        #expect(indexed.advance == first.advance)
        #expect(handle.getGlyph(for: scalar) === first)
        #expect(handle.getGlyph(forGlyphIndex: index) === indexed)
        #expect(handle.getGlyph(for: UnicodeScalar("B").value) !== first)
        #expect(handle.getGlyph(for: UInt32.max) == nil)
        #expect(handle.getGlyph(forGlyphIndex: -1) == nil)
        let expected = ObjectIdentifier(indexed)
        let observed = await withTaskGroup(of: ObjectIdentifier?.self) { tasks in
            for _ in 0..<12 {
                tasks.addTask { handle.getGlyph(forGlyphIndex: index).map(ObjectIdentifier.init) }
            }
            var identifiers: [ObjectIdentifier?] = []
            for await result in tasks { identifiers.append(result) }
            return identifiers
        }
        #expect(observed.count == 12)
        #expect(observed.allSatisfy { $0 == expected })
        let alternate = FontResource.system(weight: .bold, emFontScale: 52).handle
        if handle !== alternate {
            let other = try #require(alternate.getGlyph(for: scalar))
            #expect(other !== first)
        }
    }

    @Test
    func fontHandleCanResolveGlyphByGlyphIndex() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let font = FontResource.system(weight: .regular, emFontScale: 52)
        let scalarGlyph = try #require(font.handle.getGlyph(for: UnicodeScalar("A").value))

        #expect(font.handle.getGlyph(forGlyphIndex: scalarGlyph.glyphIndex) != nil)
    }

    @Test
    func textShaperShapesUTF8Text() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let font = FontResource.system(weight: .regular, emFontScale: 52)
        let shapedText = TextShaper.shape("Hello", font: font)

        #expect(!shapedText.isEmpty)
        #expect(shapedText.allSatisfy { $0.glyphIndex >= 0 })
    }

    @Test
    func loadedFontKeepsShapingWhenItsSourceIsRemoved() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let systemFont = FontResource.system(weight: .regular, emFontScale: 52)
        let source = try #require(systemFont.handle.fontPath)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let copy = directory.appendingPathComponent(source.lastPathComponent)
        try FileManager.default.copyItem(at: source, to: copy)
        let text = "office"
        let font = try #require(FontResource.custom(
            fontPath: copy,
            includeDefaultCharset: false,
            additionalCodepoints: text.unicodeScalars.map(\.value)
        ))

        let expected = TextShaper.shape(text, font: font)
        try #require(!expected.isEmpty)
        try FileManager.default.removeItem(at: copy)

        #expect(TextShaper.shape(text, font: font) == expected)
    }

    @Test
    func shapingRetriesAfterTheFontSourceBecomesAvailable() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let systemFont = FontResource.system(weight: .regular, emFontScale: 52)
        let source = try #require(systemFont.handle.fontPath)
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(source.pathExtension)
        defer { try? FileManager.default.removeItem(at: copy) }
        try FileManager.default.copyItem(at: source, to: copy)

        let font = try #require(FontResource.custom(
            fontPath: copy,
            includeDefaultCharset: false,
            additionalCodepoints: [65]
        ))
        try FileManager.default.removeItem(at: copy)
        #expect(TextShaper.shape("A", font: font).isEmpty)

        try FileManager.default.copyItem(at: source, to: copy)
        let expected = TextShaper.shape("A", font: systemFont)
        try #require(!expected.isEmpty)
        #expect(TextShaper.shape("A", font: font) == expected)
    }

    @Test
    func commonShortRunsShareShapingOnlyForTheSameFontAndDirection() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()
        let font = FontResource.system(weight: .regular, emFontScale: 52)
        let other = FontResource.system(weight: .bold, emFontScale: 52)
        let name = "  office_42  "
        let first = TextShaper.shape(name, font: font)
        let next = TextShaper.shape(name, font: font, writingDirection: .leftToRight)
        try #require(!first.isEmpty)
        #expect(first == next)
        #expect(sameGlyphs(first, next))
        let rtl = TextShaper.shape(name, font: font, writingDirection: .rightToLeft)
        #expect(rtl.first?.cluster != first.first?.cluster)
        #expect(!sameGlyphs(first, TextShaper.shape(name, font: other)))

        // These strings compare equal in Swift, but the next cluster starts
        // at a different UTF-8 byte in each one.
        let ascii = TextShaper.shape("K7", font: font)
        let kelvin = TextShaper.shape("\u{212A}7", font: font)
        #expect(ascii.last?.cluster == 1)
        #expect(kelvin.last?.cluster == 3)
        #expect(!sameGlyphs(ascii, kelvin))
    }

    @Test
    func shortRunStorageIsBoundedWhileOlderResultsStayUsable() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()
        let font = FontResource.system(weight: .regular, emFontScale: 52)
        let long = String(repeating: "123 ", count: 100)
        let paragraph = TextShaper.shape(long, font: font)
        try #require(!paragraph.isEmpty)
        #expect(!sameGlyphs(paragraph, TextShaper.shape(long, font: font)))
        let first = TextShaper.shape("Before", font: font)
        for index in 0..<600 {
            _ = TextShaper.shape("id\(index)", font: font)
        }
        let fresh = TextShaper.shape("Before", font: font)
        #expect(first == fresh)
        #expect(!sameGlyphs(first, fresh))
        #expect(sameGlyphs(fresh, TextShaper.shape("Before", font: font)))
    }

    private func sameGlyphs(_ lhs: [ShapedGlyph], _ rhs: [ShapedGlyph]) -> Bool {
        lhs.withUnsafeBufferPointer { left in
            rhs.withUnsafeBufferPointer { right in
                unsafe left.baseAddress == right.baseAddress && left.count == right.count
            }
        }
    }

    @Test
    func textShaperReturnsPositionsInEmUnits() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let font = FontResource.system(weight: .regular, emFontScale: 52)
        let shapedText = TextShaper.shape("Hello", font: font)
        let totalAdvance = shapedText.reduce(0) { $0 + abs($1.xAdvance) }

        #expect(totalAdvance > 0)
        #expect(totalAdvance < Double(shapedText.count) * 2)
    }

    @Test
    func textShaperReordersDirectionalRunsUsingParagraphDirection() throws {
        try Self.setupHeadlessRenderEngineIfNeeded()

        let font = FontResource.system(weight: .regular, emFontScale: 52)
        let text = "abc אבג"
        let leftToRight = TextShaper.shape(text, font: font, writingDirection: .leftToRight)
        let rightToLeft = TextShaper.shape(text, font: font, writingDirection: .rightToLeft)

        #expect(leftToRight.first?.cluster == 0)
        #expect(rightToLeft.first?.cluster != 0)
        #expect(leftToRight.map(\.cluster) != rightToLeft.map(\.cluster))
    }

    private static func setupHeadlessRenderEngineIfNeeded() throws {
        guard unsafe RenderEngine.shared == nil else {
            return
        }

        unsafe RenderEngine.configurations.preferredBackend = .headless
        try RenderEngine.setupRenderEngine()
    }
}
