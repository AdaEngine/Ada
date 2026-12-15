import AdaAssets
import AdaCorePipelines
import AdaRender
import AdaSprite
import AdaWGSLCompiler
import Foundation
import SAGACompiler
import SAGAShaderIR
#if os(Windows)
import CRT
#elseif canImport(Glibc)
import Glibc
#else
import Darwin
#endif

/// Host-only export tool. It uses the renderer's actual templates and compiler;
/// the browser receives immutable WGSL and reflection, never a GLSL compiler.
@main
struct AdaShaderGraphBaker {
    static func main() {
        do { try bake() } catch {
            let operation: String
            switch CommandLine.arguments.dropFirst().first {
            case "--canvas": operation = "Canvas import"
            case "--camera-effect": operation = "Camera effect"
            default: operation = "Shader Graph export [WebGPU]"
            }
            FileHandle.standardError.write(Data("\(operation): \(error)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    // Validate before WESL flattens the module, while statement locations are still available.
    private static func validateCanvas(_ request: CanvasProgram) throws {
        let source = """
        @group(0) @binding(0) var u_Texture: texture_2d<f32>;
        @group(0) @binding(1) var u_Sampler: sampler;
        \(request.source)
        @fragment fn main() -> @location(0) vec4f { return canvas_eval(vec2f(0.5), vec4f(1.0)); }
        """
        do {
            _ = try IndependentShaderCompiler().parseAndValidate(.wgsl(source))
        } catch ShaderFailure.diagnostics(let diagnostics) {
            let diagnostic = diagnostics.first { $0.severity == .error } ?? diagnostics.first
            let offset = diagnostic?.span?.startUTF8 ?? 0
            let prefix = String(bytes: source.utf8.prefix(max(0, offset)), encoding: .utf8) ?? ""
            let marker = prefix.split(separator: "\n").last { $0.hasPrefix("// gd ") }
            let location = marker.map { $0.dropFirst(6).replacingOccurrences(of: " ", with: ":") } ?? "1:1"
            throw BakeError.message("\(request.file):\(location): \(diagnostic?.message ?? "Invalid fragment")")
        }
    }

    private static func bakeCanvas(input: URL, root: URL?, output: URL) throws {
        let request = try JSONDecoder().decode(CanvasProgram.self, from: Data(contentsOf: input))
        let program = try request.program()
        if root == nil {
            try validateCanvas(request)
        }
        var fragments: [ShaderGraphArchive.Fragment] = []
        for name in ["sprite", "sprite_instanced"] {
            // The base pipeline already provides the vertex stage for each layout.
            let stage = """
            @fragment
            fn \(name)_fragment(input: SpriteVertex) -> @location(0) vec4f {
                let color = canvas_eval(input.uv, input.color);
                if color.a == 0.0 { discard; }
                return color;
            }
            """
            if let root {
                let surface = SpriteGraphPipeline.weslPackageRoot.appendingPathComponent("sprite_surface.wgsl")
                let declarations = try String(contentsOf: surface, encoding: .utf8)
                let source = request.source + "\n" + declarations + "\n" + stage
                fragments.append(try compileFragment(
                    source: source,
                    file: request.file,
                    root: root,
                    entryPoint: "\(name)_fragment",
                    identity: ShaderGraphArchive.Fragment.identity(template: name, graphSource: request.source)
                ))
                continue
            }
            let template = """
            import package::sprite_surface::{SpriteVertex, u_Texture, u_Sampler};
            // ADA_GRAPH_SOURCE_MARKER
            \(stage)
            """
            fragments.append(try .bake(
                template: name,
                templateSource: template,
                program: program,
                packageRoot: SpriteGraphPipeline.weslPackageRoot,
                macros: []
            ))
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(CanvasArtifact(program: request, fragments: fragments))
        _ = try ImportedCanvasMaterial(data: data)
        try data.write(to: output, options: .atomic)
    }

    private static func bakeEffect(input: URL, root: URL, output: URL) throws {
        let program = try JSONDecoder().decode(CanvasProgram.self, from: Data(contentsOf: input))
        let fragment = try compileFragment(
            source: program.source,
            file: program.file,
            root: root,
            entryPoint: "ada_camera_fragment",
            identity: program.source
        )
        let artifact = CameraEffectArtifact(program: program, fragment: fragment)
        _ = try CameraPostEffect(artifact: artifact)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(artifact).write(to: output, options: .atomic)
    }

    private static func compileFragment(
        source: String, file: String, root: URL, entryPoint: String, identity: String
    ) throws -> ShaderGraphArchive.Fragment {
        let compiled: WESLHostCompiler.Artifact
        do {
            compiled = try WESLHostCompiler.compile(source: source, packageRoot: root)
        } catch ShaderFailure.diagnostics(let diagnostics) {
            let diagnostic = diagnostics.first { $0.severity == .error } ?? diagnostics.first
            let origin = try WESLHostCompiler.diagnosticPrefix(
                source: source, file: file, packageRoot: root, offset: diagnostic?.span?.startUTF8 ?? 0
            )
            let lines = (origin?.prefix ?? "").split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            let marker = file.hasSuffix(".gdshader") ? lines.last { $0.hasPrefix("// gd ") } : nil
            let location = marker.map { $0.dropFirst(6).replacingOccurrences(of: " ", with: ":") }
                ?? "\(lines.count):\((lines.last?.count ?? 0) + 1)"
            throw BakeError.message("\(origin?.file ?? file):\(location): \(diagnostic?.message ?? "Invalid shader module")")
        } catch {
            throw BakeError.message("\(file): \(error)")
        }
        guard compiled.entryPoints.count == 1, let entry = compiled.entryPoints.first,
              entry.stage == "fragment", entry.name == entryPoint,
              compiled.wgsl.components(separatedBy: "@ group ").count == 4,
              compiled.wgsl.components(separatedBy: "@ binding ").count == 4,
              !compiled.wgsl.contains("texture_storage_"),
              compiled.wgsl.range(of: #"\bvar\s*<\s*storage\b"#, options: .regularExpression) == nil else {
            throw BakeError.message("Expected one fragment with the engine-provided resources")
        }
        return ShaderGraphArchive.Fragment(
            source: identity,
            defines: [:],
            entryPoint: entry.name,
            wgsl: compiled.wgsl,
            reflection: try ShaderModule.weslStageReflection(artifact: compiled, entry: entry, stage: .fragment)
        )
    }

    private static func bake() throws {
        let args = CommandLine.arguments
        if args.count == 5, args[1] == "--camera-effect" {
            try bakeEffect(input: URL(fileURLWithPath: args[2]), root: URL(fileURLWithPath: args[3]), output: URL(fileURLWithPath: args[4]))
            return
        }
        if (4...5).contains(args.count), args[1] == "--canvas" {
            let root = args.count == 5 ? URL(fileURLWithPath: args[3]) : nil
            try bakeCanvas(input: URL(fileURLWithPath: args[2]), root: root, output: URL(fileURLWithPath: args[args.count - 1]))
            return
        }
        guard args.count == 2 else { throw BakeError.message("Usage: AdaShaderGraphBaker <GameAssets>") }
        let root = URL(fileURLWithPath: args[1]).resolvingSymlinksInPath().standardizedFileURL
        let files = (FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])?.allObjects as? [URL] ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.sorted { $0.path < $1.path }
        var graphs: [String: ShaderGraph] = [:]
        var inline: [ShaderGraph] = []
        var paths = Set<String>()
        var references = Set<String>()
        var textureMasks: Set<UInt32> = [0]
        for file in files {
            if file.pathExtension == "shadergraph" {
                let path = try resource(file, root: root)
                do { graphs[path] = try AssetsManager.loadFreshSync(ShaderGraphAsset.self, at: file.path).graph } catch {
                    throw BakeError.message("\(path): \(error)")
                }
            }
            if ["ascn", "gltf", "glb"].contains(file.pathExtension), let object = try json(file) {
                try collect(object, graphs: &inline, paths: &paths, references: &references, textureMasks: &textureMasks)
            }
        }
        for reference in references where graphs[reference] == nil {
            throw BakeError.message("Missing packaged Shader Graph: \(reference)")
        }
        guard !graphs.isEmpty || !inline.isEmpty else {
            return
        }
        var fragments: [ShaderGraphArchive.Fragment] = []
        var seen = Set<String>()
        for (path, graph) in graphs.sorted(by: { $0.key < $1.key }) + inline.enumerated().map({ ("inline:\($0.offset)", $0.element) }) {
            do {
                let program = try graph.compileWGSL()
                for texture in program.textures {
                    guard let texturePath = texture.path else { continue }
                    let resolved: String
                    if texturePath.hasPrefix("@res://") { resolved = texturePath } else if !texturePath.hasPrefix("/"), path.hasPrefix("@res://"), let slash = path.lastIndex(of: "/") {
                        resolved = String(path[...slash]) + texturePath
                    } else { throw BakeError.message("Texture needs a packaged resource path: \(texturePath)") }
                    paths.insert(resolved)
                }
                // Every template the runtime may pair this graph with, linked from the same WESL the native renderer uses.
                var templates: [(name: String, source: String, root: URL, macros: [String])] = []
                if graph.target == .sprite {
                    let root = SpriteGraphPipeline.weslPackageRoot
                    for instanced in [false, true] {
                        templates.append((instanced ? "sprite_instanced" : "sprite", try SpriteGraphPipeline.weslTemplate(instanced: instanced), root, []))
                    }
                } else {
                    let root = ShaderGraph3DPipeline.weslPackageRoot
                    let surface = try ShaderGraph3DPipeline.weslTemplate()
                    for mask in textureMasks.sorted() {
                        for layers: UInt32 in 0..<8 {
                            for morph: UInt32 in [0, 1 << 11] {
                                let features = ShaderGraphBakeVariants.features(textureMask: mask, layers: layers, morph: morph != 0)
                                templates.append(("flat3d", surface, root, features.enablingMacros))
                            }
                        }
                    }
                    for name in ["directional_shadow_3d", "motion_3d"] {
                        let text = try ShaderGraph3DPipeline.weslTemplate(path: "Shaders/\(name).wesl")
                        for morph in [false, true] {
                            templates.append((name, text, root, morph ? ["ADA_MORPH"] : []))
                        }
                    }
                }
                for template in templates {
                    let fragment = try ShaderGraphArchive.Fragment.bake(
                        template: template.name,
                        templateSource: template.source,
                        program: program,
                        packageRoot: template.root,
                        macros: template.macros
                    )
                    let identity = fragment.source + "\u{0}" + template.macros.sorted().joined(separator: ",")
                    guard seen.insert(identity).inserted else { continue }
                    fragments.append(fragment)
                }
            } catch { throw BakeError.message("Shader Graph \(path) [\(graph.target.rawValue)]: \(error)") }
        }
        for path in paths {
            guard path.hasPrefix("@res://") else { throw BakeError.message("Texture is outside packaged resources: \(path)") }
            let file = root.appendingPathComponent(String(path.dropFirst(7))).resolvingSymlinksInPath().standardizedFileURL
            guard file.path.hasPrefix(root.path + "/"), FileManager.default.fileExists(atPath: file.path) else {
                throw BakeError.message("Missing packaged Shader Graph texture: \(path)")
            }
        }
        let archive = ShaderGraphArchive(graphs: graphs, fragments: fragments, texturePaths: paths.sorted())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let output = root.appendingPathComponent("shaders.shadergraphlib")
        try encoder.encode(archive).write(to: output, options: .atomic)
        print(output.path)
    }

    private static func resource(_ file: URL, root: URL) throws -> String {
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        let path = file.resolvingSymlinksInPath().standardizedFileURL.path
        guard path.hasPrefix(prefix) else {
            throw BakeError.message("Shader Graph is outside packaged resources: \(file.path)")
        }
        return "@res://" + path.dropFirst(prefix.count)
    }

    private static func json(_ file: URL) throws -> Any? {
        var data = try Data(contentsOf: file)
        if file.pathExtension == "glb" {
            guard data.count >= 20 else { throw BakeError.message("Invalid GLB: \(file.path)") }
            let length = data[12..<16].enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
            guard length <= data.count - 20 else { throw BakeError.message("Invalid GLB JSON chunk: \(file.path)") }
            data = data.subdata(in: 20..<(20 + length))
        }
        return try JSONSerialization.jsonObject(with: data)
    }

    private static func collect(_ object: Any, graphs: inout [ShaderGraph], paths: inout Set<String>, references: inout Set<String>, textureMasks: inout Set<UInt32>) throws {
        if let dictionary = object as? [String: Any] {
            if let path = dictionary["path"] as? String, path.hasSuffix(".shadergraph") { references.insert(path) }
            if dictionary["target"] != nil, dictionary["nodes"] != nil {
                graphs.append(try JSONDecoder().decode(ShaderGraph.self, from: JSONSerialization.data(withJSONObject: dictionary)))
            }
            if let textures = dictionary["textures"] as? [String: String] { paths.formUnion(textures.values) }
            // glTF extension texture combinations used by imported PBR materials.
            if let extensions = dictionary["extensions"] as? [String: [String: Any]] {
                let fields = [
                    "clearcoatTexture", "clearcoatRoughnessTexture", "clearcoatNormalTexture", "sheenColorTexture",
                    "sheenRoughnessTexture", "anisotropyTexture", "specularTexture", "specularColorTexture"
                ]
                let keys = Set(extensions.values.flatMap(\.keys))
                let mask = fields.enumerated().reduce(UInt32(0)) { keys.contains($1.element) ? $0 | (1 << UInt32(3 + $1.offset)) : $0 }
                textureMasks.insert(mask)
            }
            for value in dictionary.values { try collect(value, graphs: &graphs, paths: &paths, references: &references, textureMasks: &textureMasks) }
        } else if let list = object as? [Any] {
            for value in list { try collect(value, graphs: &graphs, paths: &paths, references: &references, textureMasks: &textureMasks) }
        } else if let text = object as? String {
            if let data = Data(base64Encoded: text), let nested = try? JSONSerialization.jsonObject(with: data) {
                try collect(nested, graphs: &graphs, paths: &paths, references: &references, textureMasks: &textureMasks)
            }
        }
    }

    private enum BakeError: Error, CustomStringConvertible {
        case message(String)
        var description: String {
            switch self {
            case .message(let message): message
            }
        }
    }
}
