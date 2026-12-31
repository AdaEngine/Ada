@testable import AdaRender
import Foundation
import Synchronization
import Testing

@Suite
struct MaterialStorageTests {
    @Test
    func transientWorldsReleaseTheirOwnMaterialData() async throws {
        weak var retained: MaterialStorageData?
        do {
            let material = Material(shaderSource: ShaderSource())
            let data = MaterialStorageData()
            retained = data
            MaterialStorage.shared.setMaterialData(data, for: material)
            #expect(MaterialStorage.shared.getMaterialData(for: material) === data)
        }
        try #require(retained == nil, "Storage must be released with its material")

        // Match concurrent viewport setup and teardown with equal shader sources.
        // A pipeline and its uniforms belong to the instance, even for equal materials.
        await withTaskGroup(of: Bool.self) { worlds in
            for _ in 0..<8 {
                worlds.addTask {
                    for _ in 0..<256 {
                        let material = Material(shaderSource: ShaderSource())
                        let data = MaterialStorageData()
                        MaterialStorage.shared.setMaterialData(data, for: material)
                        guard MaterialStorage.shared.getMaterialData(for: material) === data else {
                            return false
                        }
                    }
                    return true
                }
            }
            for await valid in worlds {
                #expect(valid)
            }
        }
    }

    @Test
    func aSharedMaterialSerializesFirstUseAcrossPipelineKeys() async {
        let material = Material(shaderSource: ShaderSource())
        let work = PipelineWork()
        await withTaskGroup(of: Void.self) { worlds in
            for index in 0..<32 {
                worlds.addTask {
                    let pipeline = material.materialPipeline(for: index % 2) {
                        work.counts.withLock { state in
                            state.active += 1
                            state.maximum = max(state.maximum, state.active)
                            state.starts += 1
                        }
                        // Model a cold shader compilation while another render world starts.
                        Thread.sleep(forTimeInterval: 0.01)
                        defer { work.counts.withLock { $0.active -= 1 } }
                        return (TestPipeline(), ShaderModule(reflectionData: ShaderReflectionData()))
                    }
                    #expect(pipeline != nil)
                }
            }
        }
        let observed = work.counts.withLock { $0 }
        #expect(observed.maximum == 1, "Only one factory may read the shared shader state at a time")
        #expect(observed.starts == 2)
    }

    @Test
    func concurrentLookupsPublishOnePipelineAndReplacingBindingsInvalidatesIt() async throws {
        let material = Material(shaderSource: ShaderSource())
        let identifiers = await withTaskGroup(of: ObjectIdentifier?.self) { worlds in
            for _ in 0..<32 {
                worlds.addTask {
                    let pipeline = material.materialPipeline(for: "canvas") {
                        (TestPipeline(), ShaderModule(reflectionData: ShaderReflectionData()))
                    }
                    guard material.renderBindings() != nil, let pipeline else {
                        return nil
                    }
                    return ObjectIdentifier(pipeline)
                }
            }
            var result: Set<ObjectIdentifier?> = []
            for await identifier in worlds {
                result.insert(identifier)
            }
            return result
        }
        #expect(identifiers.count == 1)
        #expect(!identifiers.contains(nil))
        let original = try #require(material.materialPipeline(for: "canvas") { nil })
        let second = try #require(material.materialPipeline(for: "effect") {
            (TestPipeline(), ShaderModule(reflectionData: ShaderReflectionData()))
        })
        #expect(original !== second)
        MaterialStorage.shared.setMaterialData(MaterialStorageData(), for: material)
        #expect(material.materialPipeline(for: "canvas") { nil } == nil)
    }
}

private final class PipelineWork: Sendable {
    let counts = Mutex((active: 0, maximum: 0, starts: 0))
}

private final class TestPipeline: RenderPipeline {
    let descriptor = RenderPipelineDescriptor(
        vertex: Shader(source: "", entryPoint: "vertex", stage: .vertex)
    )
}
