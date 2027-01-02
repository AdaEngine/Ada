@_spi(AdaEngine) import AdaEngine
import Foundation

enum EditorNewFileGroup: String, CaseIterable, Hashable, Sendable {
    case adaScript = "AdaScript"
    case scenes = "Scenes"
    case shaders = "Shaders"
    case resources = "Resources"
    case swift = "Swift"

    var templates: [EditorNewFileKind] { EditorNewFileKind.allCases.filter { $0.group == self && $0 != .uiScript } }
}

enum EditorNewFileKind: String, CaseIterable, Hashable, Sendable {
    case uiScript, scriptableObject, script, emptyScript
    case scene, uiScene
    case vertexShader, fragmentShader, computeShader
    case spriteShaderGraph, pbrShaderGraph
    case dissolveShaderGraph, uvScrollShaderGraph
    case particleEffect, spriteAnimation, atlas, tileSource, tileMap, canvas, plainText, localization, json, yaml
    case swift

    var group: EditorNewFileGroup {
        switch self {
        case .uiScript,
            .scriptableObject,
            .script,
            .emptyScript:
            .adaScript
        case .scene,
            .uiScene:
            .scenes
        case .dissolveShaderGraph, .uvScrollShaderGraph, .spriteShaderGraph, .pbrShaderGraph, .vertexShader,
            .fragmentShader,
            .computeShader:
            .shaders
        case .particleEffect, .spriteAnimation, .atlas,
            .tileSource,
            .tileMap,
            .canvas,
            .plainText,
            .localization,
            .json,
            .yaml:
            .resources
        case .swift: .swift
        }
    }

    var title: String {
        switch self {
        case .uiScript: "UI Script"
        case .scriptableObject: "Scriptable Object"
        case .script: "System"
        case .emptyScript: "Empty"
        case .scene: "Scene"
        case .uiScene: "UI Scene"
        case .vertexShader: "Vertex Shader"
        case .spriteShaderGraph: "Sprite Shader Graph"
        case .pbrShaderGraph: "PBR Shader Graph"
        case .dissolveShaderGraph: "Dissolve Shader Graph"
        case .uvScrollShaderGraph: "UV Scroll Shader Graph"
        case .fragmentShader: "Fragment Shader"
        case .computeShader: "Compute Shader"
        case .atlas: "Atlas"
        case .particleEffect: "Particle FX"
        case .spriteAnimation: "Sprite Animation"
        case .tileSource: "Tile Source"
        case .tileMap: "Tile Map"
        case .canvas: "Canvas"
        case .plainText: "Plain Text"
        case .localization: "Localization"
        case .json: "JSON"
        case .yaml: "YAML"
        case .swift: "Swift File"
        }
    }

    var detail: String {
        switch self {
        case .uiScript: "Temporarily unavailable"
        case .scriptableObject: "Attachable behavior with lifecycle hooks"
        case .script: "ECS system in the update scheduler"
        case .emptyScript: "Blank AdaScript source"
        case .scene: "Ada scene"
        case .uiScene: "Declarative AdaUI scene"
        case .vertexShader: "WESL vertex stage"
        case .spriteShaderGraph: "Typed nodes for sprite color and alpha"
        case .pbrShaderGraph: "Typed nodes for a lit 3D surface"
        case .dissolveShaderGraph: "Animated noise and alpha clipping"
        case .uvScrollShaderGraph: "Animated sprite texture coordinates"
        case .fragmentShader: "WESL fragment stage"
        case .computeShader: "WESL compute kernel"
        case .atlas: "Packed PNG images with an atlas editor"
        case .particleEffect: "Emitters, lifetime curves and a live particle preview"
        case .spriteAnimation: "Frame clips from a sprite sheet, with Aseprite import and a live preview"
        case .tileSource: "PNG sprite sheets with a visual tile editor"
        case .tileMap: "Paint cells on a map resource"
        case .canvas: "A board for project notes and ideas"
        case .plainText: "Unformatted text"
        case .localization: "String table; place in a language .lproj folder"
        case .json: "Structured JSON data"
        case .yaml: "Structured YAML data"
        case .swift: "Swift source importing AdaEngine"
        }
    }

    var fileExtension: String {
        switch self {
        case .uiScript,
            .scriptableObject,
            .script,
            .emptyScript:
            "ada"
        case .scene: SceneDocumentFormat.canonicalExtension
        case .uiScene: "ui"
        case .dissolveShaderGraph, .uvScrollShaderGraph, .spriteShaderGraph, .pbrShaderGraph: "shadergraph"
        case .vertexShader,
            .fragmentShader,
            .computeShader:
            "wesl"
        case .atlas: "atlas"
        case .particleEffect: "particles"
        case .spriteAnimation: "spriteanim"
        case .tileSource: "tileset"
        case .tileMap: "tilemap"
        case .canvas: EditorCanvasDocument.fileExtension
        case .plainText: "txt"
        case .localization: "strings"
        case .json: "json"
        case .yaml: "yaml"
        case .swift: "swift"
        }
    }

    var icon: String {
        switch self {
        case .uiScript,
            .uiScene:
            "\u{E871}"
        case .scriptableObject: "\u{E87B}"
        case .script: "\u{E8B8}"
        case .emptyScript,
            .swift:
            "\u{E86F}"
        case .scene: "\u{F720}"
        case .vertexShader: "\u{E3E7}"
        case .dissolveShaderGraph, .uvScrollShaderGraph, .spriteShaderGraph, .pbrShaderGraph: "\u{E3E7}"
        case .fragmentShader: "\u{E3B7}"
        case .computeShader: "\u{E322}"
        case .atlas: "\u{E3B6}"
        case .particleEffect: "\u{E3E7}"
        case .spriteAnimation: "\u{E02C}"
        case .tileSource: "\u{E8F1}"
        case .tileMap: "\u{E8F1}"
        case .canvas: EditorProjectFileAppearance.canvas.symbol
        case .plainText: "\u{E873}"
        case .localization: "\u{E8E2}"
        case .json,
            .yaml:
            "\u{EF42}"
        }
    }

    var tint: Color {
        switch group {
        case .adaScript: Color(red: 0.91, green: 0.73, blue: 0.30)
        case .scenes: Color(red: 0.35, green: 0.70, blue: 0.94)
        case .shaders: Color(red: 0.65, green: 0.55, blue: 0.94)
        case .resources: Color(red: 0.44, green: 0.75, blue: 0.62)
        case .swift: Color(red: 0.96, green: 0.55, blue: 0.37)
        }
    }

    @MainActor
    func matches(_ query: String) -> Bool {
        L10n.matches(query, keys: [group.rawValue, title, detail, fileExtension])
    }

    func initialContent(fileName: String) -> String {
        let name = Self.typeIdentifier(URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent)
        switch self {
        case .spriteShaderGraph: return EditorShaderGraphTemplates.initialContent(target: .sprite)
        case .pbrShaderGraph: return EditorShaderGraphTemplates.initialContent(target: .pbrSurface)
        case .dissolveShaderGraph: return EditorShaderGraphTemplates.encode(EditorShaderGraphTemplates.effect(dissolve: true))
        case .uvScrollShaderGraph: return EditorShaderGraphTemplates.encode(EditorShaderGraphTemplates.effect(dissolve: false))
        case .uiScene: return (try? UISceneDocument().encodedYAML()) ?? ""
        case .scene:
            return SceneDocumentFormat.defaultSceneYAML(projectName: URL(fileURLWithPath: fileName).deletingPathExtension().lastPathComponent)
        case .uiScript:
            return """
                // \(fileName)
                // AdaUI views in AdaScript are temporarily unavailable.
                """
        case .scriptableObject:
            return """
                // \(fileName)

                @scriptable(id: "game.\(name.lowercased())", version: 1)
                class \(name.hasSuffix("Script") ? name : name + "Script") {
                    func ready(context) {
                    }

                    func update(context: AdaScriptableContext) {
                    }

                    func destroy(context) {
                    }
                }
                """
        case .script:
            return """
                // \(fileName)

                @system(scheduler: "update")
                class \(name.hasSuffix("System") ? name : name + "System") {
                    func update(context: AdaSystemContext) {
                    }
                }
                """
        case .emptyScript,
            .plainText:
            return ""
        case .swift: return "import AdaEngine\n\n"
        case .atlas: return "images: []\nmargin: 0\npadding: 2\nextrude: 1\nsampler: linear\n"
        case .particleEffect: return "version: 1\nseed: 1\nemitters:\n  - name: Flame\n"
        case .spriteAnimation: return "version: 1\nimage: \"\"\nfilter: nearest\nclips: []\n"
        case .tileSource: return "tileSize:\n  x: 16\n  y: 16\nsources: []\n"
        case .tileMap: return "atlasColors:\n- {red: 0.48, green: 0.25, blue: 0.21, alpha: 1}\n- {red: 0.38, green: 0.48, blue: 0.62, alpha: 1}\ncells: []\n"
        case .canvas: return EditorCanvasDocument.emptyContents
        case .json: return "{}\n"
        case .yaml: return "{}\n"
        case .localization:
            return "/* Add this table to a language folder, such as en.lproj. */\n\"hello\" = \"Hello\";\n"
        case .vertexShader:
            return """
                struct VertexOutput {
                    @builtin(position) position: vec4f,
                    @location(0) uv: vec2f,
                }

                @vertex
                fn vertex_main(@location(0) position: vec3f, @location(2) uv: vec2f) -> VertexOutput {
                    return VertexOutput(vec4f(position, 1.0), uv);
                }
                """
        case .fragmentShader:
            return """
                @fragment
                fn fragment_main(@location(0) uv: vec2f) -> @location(0) vec4f {
                    return vec4f(uv, 0.5, 1.0);
                }
                """
        case .computeShader:
            return """
                @group(0) @binding(0) var<storage, read_write> values: array<f32>;

                @compute @workgroup_size(64)
                fn compute_main(@builtin(global_invocation_id) invocation: vec3u) {
                    let index = invocation.x;
                    if (index < arrayLength(&values)) {
                        values[index] = 0.0;
                    }
                }
                """
        }
    }

    private static func typeIdentifier(_ value: String) -> String {
        let joined = value.split { !$0.isASCII || (!$0.isLetter && !$0.isNumber) }
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined()
        guard let first = joined.first else {
            return "Script"
        }
        return first.isNumber ? "Script\(joined)" : joined
    }
}
