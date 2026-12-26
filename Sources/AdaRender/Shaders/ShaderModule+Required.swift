//
//  ShaderModule+Required.swift
//  AdaEngine
//

import AdaAssets
import Foundation

public extension ShaderModule {
    /// Loads a shader that is required for a built-in render pipeline.
    ///
    /// Missing built-in shaders are packaging errors, so this method terminates with
    /// the original loading diagnostic instead of propagating an unrecoverable error.
    static func loadRequiredBundled(at path: String, from bundle: Bundle) -> AssetHandle<ShaderModule> {
        loadRequiredBundled(at: path, from: bundle, defines: [])
    }

    /// Loads a migrated built-in shader from its WESL source.
    static func loadRequiredBuiltin(at path: String, from bundle: Bundle) -> AssetHandle<ShaderModule> {
        loadRequiredBuiltinVariant(at: "\(path).wesl", from: bundle)
    }

    /// Loads a required built-in variant while preserving its vertex and fragment output contract.
    static func loadRequiredBundled(at path: String, from bundle: Bundle, defines: [String]) -> AssetHandle<ShaderModule> {
        do {
            if defines.isEmpty {
                return try loadBundled(at: path, from: bundle)
            }
            return AssetHandle(try createBundled(at: path, from: bundle, defines: defines))
        } catch {
            preconditionFailure("Required bundled shader '\(path)' with defines \(defines) could not be loaded: \(error)")
        }
    }

    /// Returns a required stage from a built-in shader module.
    func requiredShader(for stage: ShaderStage) -> Shader {
        guard let shader = getShader(for: stage) else {
            preconditionFailure("Required shader stage '\(stage)' is missing.")
        }
        return shader
    }
}

extension ShaderModule {
    package static func createBuiltinVariant(at path: String, from bundle: Bundle, defines: [String]) throws -> ShaderModule {
        #if SAGA_RENDER && canImport(SAGACompiler) && canImport(AdaWGSLCompiler) && !SAGA_WEBGPU
            if let device = unsafe RenderEngine.shared?.renderDevice as? SAGARenderDevice,
                let url = bundle.resourceURL?.appendingPathComponent(path), url.pathExtension.lowercased() == "wesl" {
                return try device.builtinShaders.module(at: url, defines: defines, device: device)
            }
        #endif
        return try createBundled(at: path, from: bundle, defines: defines)
    }

    package static func loadRequiredBuiltinVariant(at path: String, from bundle: Bundle, defines: [String] = []) -> AssetHandle<ShaderModule> {
        do {
            return AssetHandle(try createBuiltinVariant(at: path, from: bundle, defines: defines))
        } catch {
            preconditionFailure("Required built-in shader '\(path)' with defines \(defines) could not be loaded: \(error)")
        }
    }
}
