extension TextEditorViewNode {
    /// A newline ends a grapheme cluster. Reparse complete touched lines so that
    /// combining marks and joined emoji on either side of the edit are included.
    func replaceBytes(_ range: Range<Int>, with insertion: String) -> Int {
        var table = lines()
        let first = lineIndex(containingByte: range.lowerBound, lines: table)
        let last = lineIndex(containingByte: range.upperBound, lines: table)
        let start = table[first].startByte
        let end = table[last].startByte + table[last].text.utf8.count
        let oldEndOffset = table[last].startOffset + table[last].length
        let delta = insertion.utf8.count - range.count
        let nextByte = range.lowerBound + insertion.utf8.count
        let oldFolds = foldRangesCache
        let oldLine = table[first].text
        // Both ends are scalar boundaries, even for an undo inside a merged character.
        var updated = text
        let lower = updated.utf8.index(updated.startIndex, offsetBy: range.lowerBound)
        let upper = updated.utf8.index(lower, offsetBy: range.count)
        updated.unicodeScalars.replaceSubrange(lower..<upper, with: insertion.unicodeScalars)
        let from = updated.utf8.index(updated.startIndex, offsetBy: start)
        let through = updated.utf8.index(from, offsetBy: end + delta - start)
        let fragment = String(updated[from..<through])
        let changed = Self.splitLines(fragment, offset: table[first].startOffset, byte: start)
        text = updated
        invalidateTextCaches()
        table.replaceSubrange(first...last, with: changed)
        let suffix = first + changed.count
        let newEndOffset = table[suffix - 1].startOffset + table[suffix - 1].length
        let shift = newEndOffset - oldEndOffset
        if shift != 0 || delta != 0 {
            for index in suffix..<table.count {
                table[index].startOffset += shift
                table[index].startByte += delta
            }
        }
        lineCache = table
        if let oldFolds, first == last, changed.count == 1, foldingStyle == .braces,
           Self.hasSameBraceSyntax(oldLine, table[first].text) {
            foldRangesCache = oldFolds
        }
        return caretOffset(afterByte: nextByte, lines: table)
    }

    private func caretOffset(afterByte nextByte: Int, lines: [LineInfo]) -> Int {
        let line = lines[lineIndex(containingByte: nextByte, lines: lines)]
        var caret = line.startOffset
        var distance = nextByte - line.startByte
        for character in line.text {
            if distance <= 0 { break }
            distance -= character.utf8.count
            caret += 1
        }
        return caret
    }

    private func lineIndex(containingByte offset: Int, lines: [LineInfo]) -> Int {
        var lower = 0
        var upper = lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if lines[middle].startByte <= offset {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        return max(0, lower - 1)
    }

    // Only reuse a parse when quotes, escapes, delimiters and adjacency are unchanged.
    // The parser recognizes //, /* and */ even in an incoming block comment.
    private static func hasSameBraceSyntax(_ old: String, _ new: String) -> Bool {
        func signature(_ line: String) -> [Character] {
            var result: [Character] = []
            for character in line {
                switch character {
                case "/", "*", "\"", "'", "\\", "{", "}": result.append(character)
                default:
                    if result.last != " " { result.append(" ") }
                }
            }
            // A plain line cannot affect the brace stack, even in a block comment.
            return result.count == 1 && result.first == " " ? [] : result
        }
        return signature(old) == signature(new)
    }
}
