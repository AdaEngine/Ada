//
//  UIShaderEffectMaterialStorage.swift
//  AdaEngine
//

import AdaCorePipelines
import AdaRender

struct UIShaderEffectMaterialKey: Hashable {
    let defines: [ShaderDefine]
    let vertexDescriptor: VertexDescriptor
}

extension Material {
    func getOrCreateUIShaderEffectPipeline(device: RenderDevice) -> RenderPipeline? {
        let vertexDescriptor = VertexDescriptor.uiShaderEffect
        let materialKey = UIShaderEffectMaterialKey(
            defines: self.collectDefines(for: vertexDescriptor, keys: []),
            vertexDescriptor: vertexDescriptor
        )

        return materialPipeline(for: materialKey) {
            self.createUIShaderEffectPipeline(for: materialKey, device: device)
        }
    }

    private func createUIShaderEffectPipeline(
        for materialKey: UIShaderEffectMaterialKey,
        device: RenderDevice
    ) -> (RenderPipeline, ShaderModule)? {
        do {
            let shaderModule = try self.makeShaderModule(defines: materialKey.defines)
            guard
                let pipelineDescriptor = self.configureRenderPipeline(
                    for: materialKey.vertexDescriptor,
                    keys: [],
                    shaderModule: shaderModule
                )
            else {
                return nil
            }

            return (device.createRenderPipeline(from: pipelineDescriptor), shaderModule)
        } catch {
            assertionFailure("[UIShaderEffect] \(error)")
            return nil
        }
    }
}

extension VertexDescriptor {
    static var uiShaderEffect: VertexDescriptor {
        var descriptor = VertexDescriptor()
        descriptor.attributes.append([
            .attribute(.vector4, name: "a_Position"),
            .attribute(.vector4, name: "a_Color"),
            .attribute(.vector2, name: "a_TexCoordinate"),
        ])
        descriptor.layouts[0].stride = MemoryLayout<QuadVertexData>.stride
        return descriptor
    }
}
