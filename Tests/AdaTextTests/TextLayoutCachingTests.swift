//
//  TextLayoutCachingTests.swift
//  AdaEngine
//

@_spi(Internal) import AdaRender
@testable import AdaText
import AdaUtils
import Math
import Testing

@MainActor
struct TextLayoutCachingTests {
    init() throws {
        if unsafe RenderEngine.shared == nil {
            unsafe RenderEngine.configurations.preferredBackend = .headless
            try RenderEngine.setupRenderEngine()
        }
    }

    @Test
    func firstInfiniteFitStillBuildsLayout() {
        let layoutManager = TextLayoutManager()

        layoutManager.fitToSize(.infinity)

        #expect(layoutManager.layoutRevision == 1)
    }

    @Test
    func fitToUnchangedSizeDoesNotInvalidateLayoutAgain() {
        let layoutManager = TextLayoutManager()
        let initialSize = Size(width: 320, height: 200)

        layoutManager.fitToSize(initialSize)
        let revisionAfterInitialLayout = layoutManager.layoutRevision

        layoutManager.fitToSize(initialSize)

        #expect(layoutManager.layoutRevision == revisionAfterInitialLayout)
    }

    @Test
    func fitToChangedSizeInvalidatesLayout() {
        let layoutManager = TextLayoutManager()

        layoutManager.fitToSize(Size(width: 320, height: 200))
        let revisionBeforeResize = layoutManager.layoutRevision

        layoutManager.fitToSize(Size(width: 321, height: 200))

        #expect(layoutManager.layoutRevision == revisionBeforeResize + 1)
    }

    @Test
    func reflowKeepsTheShapedRunsButRecomputesWrapping() throws {
        let counter = AttributeProbe.Counter()
        var text = AttributedText("office fiction")
        for index in text.text.indices {
            var style = TextAttributeContainer()
            style.font = .system(size: 18)
            style[AttributeProbe.self] = AttributeProbe(counter: counter)
            text.setAttributes(style, at: index)
        }
        let layout = TextLayoutManager()
        let container = TextContainer(text: text, textAlignment: .leading)
        layout.setTextContainer(container)
        layout.fitToSize(.infinity)
        let fullHeight = layout.size.height
        let narrow = Size(width: 48, height: 200)
        counter.comparisons = 0
        layout.fitToSize(narrow)
        try #require(layout.size.height > fullHeight)
        #expect(counter.comparisons == 0)
        try compare(layout, toFreshLayoutOf: container, at: narrow)
    }

    @Test
    func changedShapingInputsAndClusterOffsetsMatchFreshLayout() throws {
        let layout = TextLayoutManager()
        let narrow = Size(width: 64, height: 120)
        for (index, string) in ["office", "office", "office", "of fice", "café", "cafe\u{301}", "", "office"].enumerated() {
            var style = TextAttributeContainer()
            style.font = .system(size: index == 1 ? 22 : 14, weight: index == 2 ? .bold : .regular)
            style.foregroundColor = index == 1 ? .red : .blue
            var text = AttributedText(string, attributes: style)
            if index == 2 {
                style.outlineColor = .yellow
                text.setAttributes(style, at: string.index(after: string.startIndex))
            }
            var container = TextContainer(text: text, textAlignment: .leading, lineBreakMode: .byWordWrapping)
            if index == 3 { container.writingDirection = .rightToLeft }
            if index == 7 { container.allowsShaping = false }
            layout.setTextContainer(container)
            for size in [narrow, .infinity, Size(width: 27, height: 12)] {
                layout.fitToSize(size)
                try compare(layout, toFreshLayoutOf: container, at: size)
            }
        }
    }

    @Test
    func intermediateZeroProposalDoesNotDiscardValidRunBoundaries() throws {
        let counter = AttributeProbe.Counter()
        var text = AttributedText("foreground")
        for index in text.text.indices {
            var style = TextAttributeContainer()
            style.font = .system(size: 18)
            style[AttributeProbe.self] = AttributeProbe(counter: counter)
            text.setAttributes(style, at: index)
        }
        let container = TextContainer(text: text)
        let layout = TextLayoutManager()
        layout.setTextContainer(container)
        layout.fitToSize(.infinity)
        layout.fitToSize(Size(width: .infinity, height: 0))
        #expect(layout.textLines.isEmpty)
        #expect(layout.size == .zero)
        counter.comparisons = 0
        let actualSize = Size(width: 92, height: 120)
        layout.fitToSize(actualSize)
        #expect(counter.comparisons == 0)
        try compare(layout, toFreshLayoutOf: container, at: actualSize)
    }

    @Test
    func heightAndPaintReuseSingleLinePlacementsUntilInputsChange() throws {
        var style = TextAttributeContainer()
        style.font = .system(size: 18)
        var container = TextContainer(text: AttributedText("office", attributes: style), textAlignment: .trailing)
        container.numberOfLines = 1
        let measured = TextLayoutManager()
        let drawn = TextLayoutManager()
        measured.setTextContainer(container)
        drawn.setTextContainer(container)
        measured.fitToSize(Size(width: 250, height: 80))
        let initial = try #require(measured.textLines.first?.first?.glyphs)
        try #require(!initial.isEmpty)
        let short = Size(width: 250, height: 8)
        measured.fitToSize(short)
        let resized = try #require(measured.textLines.first?.first?.glyphs)
        #expect(sharesStorage(initial, resized))
        #expect(measured.size.height == short.height)
        drawn.fitToSize(short, reusingShapingFrom: measured)
        let painted = try #require(drawn.textLines.first?.first?.glyphs)
        #expect(sharesStorage(resized, painted))
        try compare(drawn, toFreshLayoutOf: container, at: short)

        let narrow = Size(width: 30, height: 120)
        measured.fitToSize(narrow)
        try compare(measured, toFreshLayoutOf: container, at: narrow)
        try compare(drawn, toFreshLayoutOf: container, at: short)
        style.foregroundColor = .blue
        container.text.settingAttributes(style)
        drawn.setTextContainer(container)
        drawn.fitToSize(narrow, reusingShapingFrom: measured)
        try compare(drawn, toFreshLayoutOf: container, at: narrow)
    }

    @Test
    func completeLeadingLineKeepsPlacementAcrossLargerProposals() throws {
        for string in ["    let main = label(office)", "A\u{301}VA", "abc אבג 42", "日本語 テスト"] {
            var style = TextAttributeContainer()
            style.font = .system(size: 17)
            var text = AttributedText(string, attributes: style)
            let middle = string.index(string.startIndex, offsetBy: string.count / 2)
            style.kern = 1.75
            text.setAttributes(style, at: middle..<string.endIndex)
            for mode in [LineBreakMode.byWordWrapping, .byCharWrapping] {
                var container = TextContainer(text: text, textAlignment: .leading, lineBreakMode: mode)
                container.numberOfLines = 1
                let measured = TextLayoutManager()
                measured.setTextContainer(container)
                measured.fitToSize(.infinity)
                let original = try #require(measured.textLines.first?.first?.glyphs)
                try #require(!original.isEmpty)
                let drawing = TextLayoutManager()
                drawing.setTextContainer(container)
                for width: Float in [900, 720, 1_024, .infinity] {
                    let box = Size(width: width, height: 45)
                    drawing.fitToSize(box, reusingShapingFrom: measured)
                    let placed = try #require(drawing.textLines.first?.first?.glyphs)
                    #expect(sharesStorage(original, placed))
                    measured.fitToSize(box)
                    try compare(measured, toFreshLayoutOf: container, at: box)
                    try compare(drawing, toFreshLayoutOf: container, at: box)
                }
                for width: Float in [14, 11, 900, 38, .infinity] {
                    let box = Size(width: width, height: 12)
                    drawing.fitToSize(box)
                    try compare(drawing, toFreshLayoutOf: container, at: box)
                }
            }
        }
    }

    @Test
    func asciiLookaheadAgreesWithMixedTextAcrossKernsAndStyleBoundaries() throws {
        for string in ["x VA ff  file_2", " x    y  VA.to(AV)", "a b  c 123 AVATAR"] {
            var normal = TextAttributeContainer()
            normal.font = .system(size: 16)
            var alternate = normal
            alternate.kern = -1.5
            alternate.font = Font(fontResource: FontResource.system(weight: .bold, emFontScale: 52), pointSize: 19)
            func container(_ value: String) -> TextContainer {
                var text = AttributedText(value, attributes: normal)
                let index = value.index(value.startIndex, offsetBy: 4)
                let end = value.index(index, offsetBy: 5)
                text.setAttributes(alternate, at: index..<end)
                var container = TextContainer(text: text, textAlignment: .leading, lineBreakMode: .byWordWrapping)
                container.numberOfLines = 1
                return container
            }
            // A second source line forces the general Unicode path. The limit
            // keeps the first line and its styles identical in both layouts.
            let reference = container(string + "\né")
            let layout = TextLayoutManager()
            layout.setTextContainer(container(string))
            for width in stride(from: 9, through: 212, by: 3) {
                let box = Size(width: Float(width), height: 45)
                layout.fitToSize(box)
                try compare(layout, toFreshLayoutOf: reference, at: box)
            }
        }
    }

    @Test
    func naturalWidthAdoptsTheCompleteUnconstrainedLine() throws {
        var style = TextAttributeContainer()
        style.font = .system(size: 16)
        let text = AttributedText("    let document = label", attributes: style)
        for alignment in [TextAlignment.leading, .trailing, .center] {
            var container = TextContainer(text: text, textAlignment: alignment, lineBreakMode: .byWordWrapping)
            container.numberOfLines = 1
            let measured = TextLayoutManager()
            measured.setTextContainer(container)
            measured.fitToSize(.infinity)
            let original = try #require(measured.textLines.first?.first?.glyphs)
            try #require(!original.isEmpty)
            let fit = Size(width: measured.size.width, height: 10)
            let drawing = TextLayoutManager()
            drawing.setTextContainer(container)
            drawing.fitToSize(fit, reusingShapingFrom: measured)
            let drawn = try #require(drawing.textLines.first?.first?.glyphs)
            #expect(sharesStorage(original, drawn))
            try compare(drawing, toFreshLayoutOf: container, at: fit)
            measured.fitToSize(fit)
            let fitted = try #require(measured.textLines.first?.first?.glyphs)
            #expect(sharesStorage(original, fitted))
            try compare(measured, toFreshLayoutOf: container, at: fit)
            for width in [fit.width - 1, fit.width + 2, fit.width * 0.5, fit.width] {
                let box = Size(width: width, height: 40)
                measured.fitToSize(box)
                try compare(measured, toFreshLayoutOf: container, at: box)
            }
        }
    }

    @Test
    func intrinsicFitPreservesUnicodeAndDoesNotAssumeMonotoneAdvances() throws {
        for string in ["A\u{301}VA", "abc אבג 42", "日本語 テスト", "word word", "line\nnext", "👩‍💻"] {
            var style = TextAttributeContainer()
            style.font = .system(size: 17)
            var value = AttributedText(string, attributes: style)
            style.kern = -8
            let middle = string.index(string.startIndex, offsetBy: string.count / 2)
            value.setAttributes(style, at: middle..<string.endIndex)
            for mode in [LineBreakMode.byWordWrapping, .byCharWrapping] {
                var container = TextContainer(text: value, textAlignment: .trailing, lineBreakMode: mode)
                container.numberOfLines = 1
                let manager = TextLayoutManager()
                manager.setTextContainer(container)
                manager.fitToSize(.infinity)
                let fit = Size(width: manager.size.width, height: 24)
                manager.fitToSize(fit)
                try compare(manager, toFreshLayoutOf: container, at: fit)
            }
        }
    }

    @Test
    func wrappedParagraphKeepsPlacementsWhileLineBreaksAgree() throws {
        var style = TextAttributeContainer()
        style.font = .system(size: 16)
        let text = AttributedText("one two three four five six seven eight nine ten", attributes: style)
        let container = TextContainer(text: text, textAlignment: .leading, lineBreakMode: .byWordWrapping)
        let measured = TextLayoutManager()
        measured.setTextContainer(container)
        let space = Size(width: 132, height: .infinity)
        measured.fitToSize(space)
        let original = try #require(measured.textLines.first?.first?.glyphs)
        try #require(Set(original.map { $0.penOrigin.y }).count >= 2)
        let fit = measured.size
        try #require(fit.width < space.width)
        let drawing = TextLayoutManager()
        drawing.setTextContainer(container)
        drawing.fitToSize(fit, reusingShapingFrom: measured)
        let painted = try #require(drawing.textLines.first?.first?.glyphs)
        #expect(sharesStorage(original, painted))
        try compare(drawing, toFreshLayoutOf: container, at: fit)
        try compare(measured, toFreshLayoutOf: container, at: space)
        let between = Size(width: (space.width + fit.width) / 2, height: fit.height + 8)
        measured.fitToSize(between)
        let resized = try #require(measured.textLines.first?.first?.glyphs)
        #expect(sharesStorage(original, resized))
        try compare(measured, toFreshLayoutOf: container, at: between)

        for width in [fit.width.nextDown, fit.width, 72, 131, 136, 256, 1024, 0, .infinity, fit.width] {
            for height in [fit.height, fit.height.nextDown, 1, 0, .infinity] {
                let box = Size(width: width, height: height)
                measured.fitToSize(box)
                try compare(measured, toFreshLayoutOf: container, at: box)
            }
        }
    }

    @Test
    func paragraphProposalsPreserveWrappingDirectionAndSourceRanges() throws {
        let layout = TextLayoutManager()
        var style = TextAttributeContainer()
        style.font = .system(size: 17)
        for source in ["אבג 123 def אבג", "a\u{301} office  fiction", "日本語 テスト（abc）", "word\nword", "👩‍💻 abc"] {
            var text = AttributedText(source, attributes: style)
            var adjusted = style
            adjusted.kern = -4
            let middle = source.index(source.startIndex, offsetBy: source.count / 2)
            text.setAttributes(adjusted, at: middle..<source.endIndex)
            for alignment in [TextAlignment.leading, .trailing, .center] {
                var container = TextContainer(text: text, textAlignment: alignment, lineBreakMode: .byWordWrapping)
                for shapes in [true, false] {
                    container.allowsShaping = shapes
                    layout.setTextContainer(container)
                    for width: Float in [57, 57.125, 56, 70, 180, 122, 200] {
                        let proposal = Size(width: width, height: 128)
                        layout.fitToSize(proposal)
                        try compare(layout, toFreshLayoutOf: container, at: proposal)
                    }
                }
            }
        }
    }

    @Test
    func equalFontMetricsDoNotHideAReplacementResource() throws {
        let first = Font.system(size: 18)
        let next = FontResource(handle: first.fontResource.handle)
        var style = TextAttributeContainer()
        style.font = first
        let layout = TextLayoutManager()
        var text = TextContainer(text: AttributedText("abc", attributes: style))
        layout.setTextContainer(text)
        layout.fitToSize(.infinity)
        style.font = Font(fontResource: next, pointSize: first.pointSize)
        text.text.settingAttributes(style)
        layout.setTextContainer(text)
        layout.fitToSize(.infinity)
        let placed = try #require(layout.textLines.first?.first?.first)
        #expect(placed.attributes.font.fontResource === next)
    }

    private func sharesStorage(_ lhs: [Glyph], _ rhs: [Glyph]) -> Bool {
        lhs.withUnsafeBufferPointer { left in
            rhs.withUnsafeBufferPointer { right in
                unsafe left.baseAddress == right.baseAddress
            }
        }
    }

    private func compare(_ layout: TextLayoutManager, toFreshLayoutOf container: TextContainer, at size: Size) throws {
        let fresh = TextLayoutManager()
        fresh.setTextContainer(container)
        fresh.fitToSize(size)
        #expect(layout.size == fresh.size)
        try #require(layout.textLines.count == fresh.textLines.count)
        for (line, reference) in zip(layout.textLines, fresh.textLines) {
            #expect(line.typographicBounds.rect == reference.typographicBounds.rect)
            let actual = line.flatMap { $0 }
            let expected = reference.flatMap { $0 }
            try #require(actual == expected)
            for (glyph, other) in zip(actual, expected) {
                #expect(glyph.sourceRange == other.sourceRange)
                #expect(glyph.penOrigin == other.penOrigin)
                #expect(glyph.attributes == other.attributes)
                #expect(glyph.textureAtlas === other.textureAtlas)
            }
        }
    }
}

private struct AttributeProbe: TextAttributeKey, Hashable {
    final class Counter {
        var comparisons = 0
    }

    let counter: Counter
    static var defaultValue: Self { Self(counter: Counter()) }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.counter.comparisons += 1
        return lhs.counter === rhs.counter
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(counter))
    }
}
