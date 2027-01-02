// Workload adapted from GPUI realistic_ui.rs at e7aeb804 (see README).
import AdaRender
import AdaText
import AdaUtils
import Foundation
import Math

enum Scenario: String, CaseIterable {
    case refresh = "full-refresh"
    case blink = "cursor-blink"
    case typing
    case scroll = "editor-scroll"
    case navigate = "project-panel-navigation"
    case stream = "agent-streaming"
    case hover
    case resize = "window-resize"
    case zoom = "font-zoom"
}

struct Fixture: Decodable {
    struct Line: Decodable, Equatable {
        var text: String
        var spans: [[Int]]
        let indent: Int

        mutating func insert(_ character: Character, at column: Int) {
            let offset = min(column, text.utf8.count)
            text.insert(character, at: text.index(text.startIndex, offsetBy: offset))
            for index in spans.indices {
                if spans[index][0] >= offset { spans[index][0] += 1 }
                if spans[index][1] >= offset { spans[index][1] += 1 }
            }
        }
    }

    struct Entry: Decodable {
        let name: String
        let depth: Int
        let folder: Bool
        let status: Int
        let error: Bool
    }

    struct Message: Decodable {
        let user: Bool
        var paragraphs: [String]
        let code: [Line]
        let tool: String?
    }

    let files: [[Line]]
    let tabs: [[String]]
    let entries: [Entry]
    let messages: [Message]
    let words: [String]
    let icons: [String]
    let fonts: String
    let completions: [[String]]
}

@MainActor
final class Assets {
    let source: Fixture
    let icons: [String: Texture2D]
    let ui: FontResource
    let mono: FontResource
    let bold: FontResource
    let italic: FontResource
    let semibold: FontResource
    private let faces: [FontResource]

    init(directory: URL) throws {
        let data = try Data(contentsOf: directory.appendingPathComponent("fixture.json"))
        let fixture = try JSONDecoder().decode(Fixture.self, from: data)
        source = fixture
        icons = try Dictionary(uniqueKeysWithValues: fixture.icons.map { key in
            let image = try Image(contentsOf: directory.appendingPathComponent(key + ".png"))
            return (key, Texture2D(image: image))
        })
        let paths = [
            "ibm-plex-sans/IBMPlexSans-Regular", "ibm-plex-sans/IBMPlexSans-SemiBold",
            "ibm-plex-sans/IBMPlexSans-Italic", "lilex/Lilex-Regular", "lilex/Lilex-Bold", "lilex/Lilex-Italic"
        ]
        faces = try paths.map { path in
            let url = URL(fileURLWithPath: fixture.fonts).appendingPathComponent(path + ".ttf")
            guard let font = FontResource.custom(fontPath: url) else { throw Failure("Font missing: \(url)") }
            return font
        }
        ui = faces[0]
        mono = faces[3]
        bold = faces[4]
        italic = faces[5]
        semibold = faces[1]
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ text: String) { description = text }
}

@MainActor
final class Session {
    let assets: Assets
    let scenario: Scenario
    var first: [Fixture.Line]
    var messages: [Fixture.Message]
    var step = 0
    var row = 140
    var column = 16
    var top = 120
    var selected = 40
    var caret = true
    var query = ""
    var width: Float = 1728
    var height: Float = 1080
    var fontSize: Float = 15
    var chatWidth: Float { 420 + (width - 1728) / 4 }
    var paneWidth: Float { (width - 280 - chatWidth) / 2 }
    var lineHeight: Float { fontSize * 1.6 }
    var lineCount: Int { Int(ceil(height / lineHeight)) }
    var point: Point {
        let offset = Float(step % 24)
        return step % 48 < 24 ? Point(x: 120, y: 47 + 26 * offset) : Point(x: 340 + 40 * offset, y: 50)
    }

    init(_ assets: Assets, _ scenario: Scenario) {
        self.assets = assets
        self.scenario = scenario
        first = assets.source.files[0]
        messages = assets.source.messages
        // Force private mutable storage before timing.
        first.reserveCapacity(first.count + 1)
        messages.reserveCapacity(messages.count + 1)
    }

    func advance() {
        step += 1
        switch scenario {
        case .blink: caret.toggle()
        case .typing:
            if step.isMultiple(of: 32) {
                first[row] = assets.source.files[0][row]
                row = 140 + (step / 32) % 8
                column = 16
                query = ""
            }
            let character = Character(UnicodeScalar(UInt8(97 + step % 26)))
            first[row].insert(character, at: column)
            column += 1
            query.append(character)
            if query.count > 6 { query = "" }
        case .scroll: top = (top + 3) % (first.count - lineCount)
        case .navigate: selected = (selected + 1) % assets.source.entries.count
        case .stream:
            let words = assets.source.words
            let last = messages.count - 1
            let index = messages[last].paragraphs.count - 1
            messages[last].paragraphs[index] += " " + words[(step - 1) % words.count]
        case .resize:
            let delta = Float(min(step % 32, 32 - step % 32))
            width = 1728 - delta * 24
            height = 1080 - delta * 12
        case .zoom: fontSize = 11 + Float(min(step % 18, 18 - step % 18))
        case .hover, .refresh: break
        }
    }
}
