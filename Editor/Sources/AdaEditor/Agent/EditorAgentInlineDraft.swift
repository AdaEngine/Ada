import AdaUI

/// Descriptors outlive the visible chips so editor undo can restore their original payloads.
struct EditorAgentInlineDraft {
    enum Item {
        case attachment(EditorAgentAttachment)
        case scene(EditorAgentSceneContext)
        case code(EditorAgentCodeSelectionContext)

        var title: String {
            switch self {
            case let .attachment(file): file.name
            case let .scene(context): "\(context.sceneTitle) · \(context.selectedEntityName)"
            case let .code(context): "\(context.documentTitle) · \(context.lineDescription)"
            }
        }

        var symbol: String {
            switch self {
            case let .attachment(file): file.mimeType.hasPrefix("image/") ? "\u{E3F4}" : "\u{E24D}"
            case .scene: "\u{F720}"
            case .code: "\u{E86F}"
            }
        }

        var file: EditorAgentAttachment? {
            guard case let .attachment(value) = self else {
                return nil
            }
            return value
        }

        var scene: EditorAgentSceneContext? {
            guard case let .scene(value) = self else {
                return nil
            }
            return value
        }

        var code: EditorAgentCodeSelectionContext? {
            guard case let .code(value) = self else {
                return nil
            }
            return value
        }

        func replaces(_ other: Self) -> Bool {
            if let path = file?.absolutePath {
                return path == other.file?.absolutePath
            }
            if let scene, let otherScene = other.scene {
                return scene.sceneRelativePath == otherScene.sceneRelativePath && scene.selectedEntityID == otherScene.selectedEntityID
            }
            return code != nil && other.code != nil
        }
    }

    private(set) var items: [Character: Item] = [:]
    private var nextMarker: UInt32 = 0xF0000

    func orderedItems(in text: String) -> [Item] {
        text.compactMap { match($0)?.item }
    }

    func plainText(_ text: some StringProtocol) -> String {
        guard !items.isEmpty else {
            return String(text)
        }
        var result = ""
        var followsItem = false
        for character in text {
            if let (marker, item) = match(character) {
                if let last = result.last, last.isLetter || last.isNumber { result.append(" ") }
                result.append(contentsOf: TextEditorInlineItem.substituting(marker, in: character, with: item.title))
                followsItem = true
            } else {
                if followsItem, character.isLetter || character.isNumber { result.append(" ") }
                result.append(character)
                followsItem = false
            }
        }
        return result
    }

    func commandText(_ text: String) -> String {
        guard !items.isEmpty else {
            return text
        }
        return String(text.map { match($0) == nil ? $0 : " " })
    }

    mutating func insert(_ item: Item, replacing selection: Range<Int>, in text: inout String) -> Int? {
        let characters = Array(text)
        let start = min(max(0, selection.lowerBound), characters.count)
        let end = min(max(start, selection.upperBound), characters.count)
        guard let marker = reserve(item, avoiding: characters) else {
            return nil
        }
        func preserved(_ characters: ArraySlice<Character>) -> String {
            characters.map { character in
                guard let (marker, existing) = match(character), item.replaces(existing) else {
                    return String(character)
                }
                return TextEditorInlineItem.substituting(marker, in: character, with: "")
            }.joined()
        }
        let beforeCaret = preserved(characters[..<start]) + String(marker)
        text = beforeCaret + preserved(characters[end...])
        return beforeCaret.count
    }

    mutating func insert(_ batch: [Item], replacing selection: Range<Int>, in text: inout String) -> Int? {
        var next = selection
        var caret: Int?
        for item in batch {
            guard let offset = insert(item, replacing: next, in: &text) else { break }
            caret = offset
            next = offset..<offset
        }
        return caret
    }

    private func match(_ character: Character) -> (marker: Character, item: Item)? {
        guard !items.isEmpty,
              let marker = TextEditorInlineItem.marker(in: character, matches: { items[$0] != nil }),
              let item = items[marker]
        else { return nil }
        return (marker, item)
    }

    private mutating func reserve(_ item: Item, avoiding characters: [Character]) -> Character? {
        while nextMarker <= 0xFFFFD, let scalar = UnicodeScalar(nextMarker) {
            nextMarker += 1
            let marker = Character(scalar)
            // Plane 15 private-use scalars keep each attachment at a single caret stop.
            if !characters.contains(where: { $0.unicodeScalars.contains(scalar) }) {
                items[marker] = item
                return marker
            }
        }
        return nil
    }
}
