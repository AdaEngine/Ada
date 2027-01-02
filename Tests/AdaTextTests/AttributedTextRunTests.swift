@testable import AdaText
import AdaUtils
import Testing

@Suite
struct AttributedTextRunTests {
    @Test
    func rangeStylingComparesRunsOnceAndPreservesCopies() {
        let counter = EqualityProbe.Counter()
        func make(_ alternate: Color) -> AttributedText {
            var style = TextAttributeContainer()
            style[EqualityProbe.self] = EqualityProbe(counter: counter)
            style.foregroundColor = .red
            let text = String(repeating: "abc", count: 40)
            var value = AttributedText(text, attributes: style)
            style.foregroundColor = alternate
            let lower = text.index(text.startIndex, offsetBy: 8)
            let upper = text.index(lower, offsetBy: 80)
            value.setAttributes(style, at: lower..<upper)
            return value
        }

        let first = make(.blue)
        let second = make(.blue)
        counter.comparisons = 0
        #expect(first == second)
        #expect(counter.comparisons <= 3)
        #expect(first != make(.yellow))
        var copy = first
        copy.foregroundColor = .yellow
        #expect(copy.foregroundColor == .yellow)
        #expect(first == second)
    }

    @Test
    func intersectingRangesMatchIndividualEditsAndHashEqually() {
        let text = "aé🇦🇲漢e\u{301}👨‍👩‍👧‍👦.😀z"
        let indices = Array(text.indices) + [text.endIndex]
        var actual = AttributedText(text)
        var individual = AttributedText(text)
        var style = TextAttributeContainer()
        for (lower, upper) in [(2, 6), (0, 3), (6, 9), (3, 5), (1, 8), (2, 2), (0, 9)] {
            let range = indices[lower]..<indices[upper]
            style.kern += 1
            actual.setAttributes(style, at: range)
            for index in text[range].indices { individual.setAttributes(style, at: index) }
            #expect(actual == individual)
            #expect(Set([actual, individual]).count == 1)
            for index in text.indices {
                #expect(actual.attributes(at: index) == individual.attributes(at: index))
                #expect(actual[index] == individual[index])
            }
            #expect(actual.attributes(at: text.endIndex) == TextAttributeContainer())
        }
        let insideCluster = text.unicodeScalars.index(after: indices[4])
        #expect(actual.attributes(at: insideCluster) == TextAttributeContainer())
    }

    @Test
    func appendingStyleAndEndIndexOverridesPreservesIndexSemantics() {
        var red = TextAttributeContainer()
        red.foregroundColor = .red
        var blue = TextAttributeContainer()
        blue.foregroundColor = .blue
        var value = AttributedText("", attributes: red)
        #expect(value.attributes(at: value.startIndex) == TextAttributeContainer())
        value.append(AttributedText("hi", attributes: red))
        value.setAttributes(blue, at: value.endIndex)
        #expect(value.attributes(at: value.endIndex) == blue)
        value.append(AttributedText("🙌", attributes: red))
        let last = value.index(before: value.endIndex)
        #expect(value.attributes(at: last) == red)
        value.settingAttributes(blue)
        value.mergeAttributes(red, mergePolicy: .keepOld)
        #expect(value.attributes(at: last) == blue)
        value.mergeAttributes(red)
        #expect(value == AttributedText("hi🙌", attributes: red))
        value += AttributedText("!", attributes: blue)
        #expect(value.attributes(at: value.index(before: value.endIndex)) == blue)
    }

    @Test
    func customDynamicSetterStillRunsForEachCharacter() {
        let counter = SetterProbe()
        var text = AttributedText("a😀é")
        text.setterProbe = counter
        #expect(counter.writes == 3)
        #expect(text.text.indices.map { text.attributes(at: $0).kern } == [1, 2, 3])
    }
}

private struct EqualityProbe: TextAttributeKey, Hashable {
    final class Counter { var comparisons = 0 }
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

private final class SetterProbe {
    var writes: Float = 0
}

private extension TextAttributeContainer {
    var setterProbe: SetterProbe {
        get { SetterProbe() }
        set {
            newValue.writes += 1
            kern = newValue.writes
        }
    }
}
