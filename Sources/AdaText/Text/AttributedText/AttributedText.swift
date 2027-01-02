//
//  AttributedText.swift
//  AdaEngine
//
//  Created by v.prusakov on 3/5/23.
//

import OrderedCollections

// TODO: Move to Swift-Foundation and use AttributedString instead of our version.

/// A value type for a string with associated attributes for portions of its text.
@dynamicMemberLookup
public struct AttributedText: Hashable, Sendable {
    public enum AttributeMergePolicy {
        case keepNew
        case keepOld
    }

    public internal(set) var text: String

    // Ranges cover the string in order. Never merge equal-looking values:
    // a user attribute may compare equal while carrying a different reference.
    private struct Run {
        let end: String.Index
        var style: TextAttributeContainer
    }

    private typealias Attributes = OrderedDictionary<String.Index, TextAttributeContainer>
    private var runs: [Run] = []
    // Point edits and arbitrary keys (including endIndex) keep the original
    // individual entries and insertion order. Only one representation is in use.
    private var individual: Attributes = [:]

    public init(_ text: String, attributes: TextAttributeContainer = TextAttributeContainer()) {
        self.text = text
        settingAttributes(attributes)
    }

    /// Creates attributed text by parsing Markdown.
    public init(
        markdown: String,
        attributes: TextAttributeContainer = TextAttributeContainer(),
        options: TextMarkdownOptions = TextMarkdownOptions()
    ) {
        self = TextMarkdownPlugin.parse(markdown, attributes: attributes, options: options)
    }

    public subscript<T>(dynamicMember keyPath: WritableKeyPath<TextAttributeContainer, T>) -> T {
        get {
            self.attributes(at: self.startIndex)[keyPath: keyPath]
        }

        set {
            // Arbitrary writable key paths may have side effects per character.
            if keyPath == \TextAttributeContainer.foregroundColor {
                updateStyles { $0[keyPath: keyPath] = newValue }
            } else {
                useIndividualEntries()
                for index in text.indices {
                    var container = attributes(at: index)
                    container[keyPath: keyPath] = newValue
                    individual[index] = container
                }
            }
        }
    }
}

extension AttributedText {
    public mutating func append(_ string: AttributedText) {
        // Concatenation can change character boundaries (e.g. combining marks).
        // Advance through the resulting string instead of copying source offsets.
        if text.isEmpty && individual.isEmpty && !string.runs.isEmpty {
            self = string
            return
        }
        useIndividualEntries()
        let newText = text + string.text
        var indices = newText[text.endIndex...].indices.makeIterator()
        string.forEachAttribute { _, style in
            if let index = indices.next() {
                individual[index] = style
            }
        }
        text = newText
    }

    public func attributes(at index: String.Index) -> TextAttributeContainer {
        if index > text.endIndex || index < text.startIndex {
            fatalError("Index bound of range")
        }
        if runs.isEmpty {
            return individual[index] ?? TextAttributeContainer()
        }
        guard index < text.endIndex, String.Index(index, within: text) != nil else {
            return TextAttributeContainer()
        }
        return runs[runIndex(at: index)].style
    }

    /// The caller still compares adjacent styles when finding a shaping boundary.
    func nextAttributeBoundary(after index: String.Index) -> String.Index {
        runs.isEmpty ? text.index(after: index) : runs[runIndex(at: index)].end
    }

    /// The caller has already checked the text bytes and value equality.
    /// Two fonts with equal metrics can own different atlases.
    func usesSameFontResources(as other: Self) -> Bool {
        if !runs.isEmpty, !other.runs.isEmpty {
            // Measurement and drawing normally carry the same immutable
            // storage. Both arrays stay alive for the entire comparison.
            let shared = unsafe runs.withUnsafeBufferPointer { lhs in
                unsafe other.runs.withUnsafeBufferPointer { rhs in
                    unsafe lhs.baseAddress == rhs.baseAddress && lhs.count == rhs.count
                }
            }
            if shared {
                return true
            }

            var left = 0
            var right = 0
            while left < runs.count, right < other.runs.count {
                let a = runs[left]
                let b = other.runs[right]
                guard a.style[FontTextAttribute.self]?.fontResource === b.style[FontTextAttribute.self]?.fontResource else {
                    return false
                }
                if a.end <= b.end { left += 1 }
                if b.end <= a.end { right += 1 }
            }
            return left == runs.count && right == other.runs.count
        }
        var index = text.startIndex
        while index < text.endIndex {
            let lhs = attributes(at: index)[FontTextAttribute.self]?.fontResource
            let rhs = other.attributes(at: index)[FontTextAttribute.self]?.fontResource
            guard lhs === rhs else {
                return false
            }
            index = Swift.min(nextAttributeBoundary(after: index), other.nextAttributeBoundary(after: index))
        }
        return true
    }

    public mutating func settingAttributes(_ container: TextAttributeContainer) {
        individual = [:]
        runs = text.isEmpty ? [] : [Run(end: text.endIndex, style: container)]
    }

    public mutating func mergeAttributes(
        _ attributes: TextAttributeContainer,
        mergePolicy: AttributedText.AttributeMergePolicy = .keepNew
    ) {
        updateStyles { $0.merge(attributes, mergePolicy: mergePolicy) }
    }

    public mutating func setAttributes(
        _ container: TextAttributeContainer,
        at range: Range<String.Index>
    ) {
        guard !range.isEmpty else {
            return
        }
        guard !runs.isEmpty,
              String.Index(range.lowerBound, within: text) != nil,
              String.Index(range.upperBound, within: text) != nil else {
            useIndividualEntries()
            for index in text[range].indices {
                individual[index] = container
            }
            return
        }

        let first = runIndex(at: range.lowerBound)
        let last = runIndex(at: text.index(before: range.upperBound))
        let start = first == 0 ? text.startIndex : runs[first - 1].end
        var replacement: [Run] = []
        if start < range.lowerBound {
            replacement.append(Run(end: range.lowerBound, style: runs[first].style))
        }
        replacement.append(Run(end: range.upperBound, style: container))
        if range.upperBound < runs[last].end {
            replacement.append(runs[last])
        }
        runs.replaceSubrange(first...last, with: replacement)
    }

    public mutating func setAttributes(
        _ container: TextAttributeContainer,
        at index: String.Index
    ) {
        useIndividualEntries()
        individual[index] = container
    }

    /// Applies a base font while preserving semantic font traits and relative scales.
    public mutating func setFont(_ font: Font, preservingSemanticTraits: Bool) {
        updateStyles { container in
            if preservingSemanticTraits {
                container.font = font.applyingTraits(container.fontTraits, scale: container.fontScale)
            } else {
                container.font = font
            }
        }
    }

    private mutating func updateStyles(_ update: (inout TextAttributeContainer) -> Void) {
        if !runs.isEmpty {
            for index in runs.indices {
                update(&runs[index].style)
            }
        } else {
            for index in text.indices {
                var container = attributes(at: index)
                update(&container)
                individual[index] = container
            }
        }
    }

    private func runIndex(at index: String.Index) -> Int {
        var lower = 0
        var upper = runs.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if runs[middle].end <= index {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return lower
    }

    /// Preserve the order of the original character entries for append,
    /// hashing and comparison across different editing histories.
    private func forEachAttribute(_ visit: (String.Index, TextAttributeContainer) -> Void) {
        if runs.isEmpty {
            for (index, style) in individual {
                visit(index, style)
            }
            return
        }
        var start = text.startIndex
        for run in runs {
            for index in text[start..<run.end].indices {
                visit(index, run.style)
            }
            start = run.end
        }
    }

    private var expandedAttributes: Attributes {
        guard !runs.isEmpty else {
            return individual
        }
        var result = Attributes()
        forEachAttribute { index, style in result[index] = style }
        return result
    }

    private mutating func useIndividualEntries() {
        guard !runs.isEmpty else {
            return
        }
        individual = expandedAttributes
        runs = []
    }

    public static func == (lhs: Self, rhs: Self) -> Bool {
        guard lhs.text == rhs.text else {
            return false
        }
        guard !lhs.runs.isEmpty, !rhs.runs.isEmpty, lhs.text.utf8.elementsEqual(rhs.text.utf8) else {
            // Ordered entries preserve even explicit non-character positions.
            return lhs.expandedAttributes == rhs.expandedAttributes
        }
        var left = 0
        var right = 0
        while left < lhs.runs.count && right < rhs.runs.count {
            let a = lhs.runs[left]
            let b = rhs.runs[right]
            guard a.style == b.style else {
                return false
            }
            if a.end <= b.end { left += 1 }
            if b.end <= a.end { right += 1 }
        }
        return left == lhs.runs.count && right == rhs.runs.count
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(text)
        forEachAttribute { index, style in
            hasher.combine(index)
            hasher.combine(style)
        }
    }
}

extension AttributedText: ExpressibleByStringLiteral {
    public init(stringLiteral value: StringLiteralType) {
        self.init(value, attributes: TextAttributeContainer())
    }
}

extension AttributedText {
    @inlinable
    @inline(__always)
    public static func + (lhs: AttributedText, rhs: AttributedText) -> AttributedText {
        var newString = lhs
        newString.append(rhs)
        return newString
    }

    @inlinable
    @inline(__always)
    public static func += (lhs: inout AttributedText, rhs: AttributedText) {
        lhs.append(rhs)
    }
}

extension AttributedText: RandomAccessCollection {
    public typealias Index = String.Index

    public var startIndex: Index {
        return self.text.startIndex
    }

    public var endIndex: Index {
        return self.text.endIndex
    }

    // TODO: Maybe we should use instance SlicedAttributedText ???
    public subscript(position: Index) -> AttributedText {
        _read {
            if position < self.startIndex || position > self.endIndex {
                fatalError("Index out of range")
            }

            let text = self.text[position]
            let container = self.attributes(at: position)
            let attribute = AttributedText(String(text), attributes: container)

            yield attribute
        }
    }

    public func index(before i: Index) -> Index {
        self.text.index(before: i)
    }

    public func index(after i: Index) -> Index {
        self.text.index(after: i)
    }
}
