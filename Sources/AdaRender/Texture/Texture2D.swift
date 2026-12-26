//
//  Texture2D.swift
//  AdaEngine
//
//  Created by v.prusakov on 6/28/22.
//

import AdaAssets
import AdaUtils
import Foundation
import Math
import Synchronization

/// The base class represents a 2D texture.
/// If the texture isn't held by any object, then the GPU resource will freed immediately.
open class Texture2D: Texture, @unchecked Sendable {
    private let alphaMaskStorage = Mutex<TextureAlphaMask?>(nil)
    private let colourThumbnailStorage = Mutex<ColourThumbnail?>(nil)

    /// A CPU colour thumbnail of at most 16x16 texels captured next to the alpha, for baking surface colour.
    /// GPU-only textures and render targets have none.
    package var colourThumbnail: ColourThumbnail? {
        colourThumbnailStorage.withLock { $0 }
    }

    /// CPU alpha captured when uploading an image. GPU-only/dynamically modified textures may return nil.
    /// Atlas slices and proxies share their backing texture's mask, sampled using their GPU UVs.
    open var pickingAlphaMask: TextureAlphaMask? {
        alphaMaskStorage.withLock { $0 }
    }

    /// Discards stale CPU alpha after an external GPU write. Picking may then use its configured fallback.
    open func invalidatePickingAlphaMask() {
        alphaMaskStorage.withLock { $0 = nil }
        colourThumbnailStorage.withLock { $0 = nil }
    }
    /// The width of the texture.
    public private(set) var width: Int
    /// The height of the texture.
    public private(set) var height: Int
    /// Number of allocated and initialized mip levels for imported textures, including level zero.
    public private(set) var mipmapLevelCount: Int = 1
    let subresourceArrayLength: Int
    let subresourcePixelFormat: PixelFormat

    /// The size of the texture.
    public var size: SizeInt {
        return SizeInt(width: self.width, height: self.height)
    }

    override public var description: String {
        let typeName = String(reflecting: Swift.type(of: self))
        return "\(typeName)(size=\(self.width)x\(self.height), \(self.assetDescription), \(self.samplerDescription), \(self.memoryAddressDescription))"
    }

    /// Initialize a new texture from an image.
    ///
    /// - Parameters:
    ///   - image: The image to initialize the texture from.
    ///   - samplerDescription: The sampler description of the texture.
    public init(image: Image, samplerDescription: SamplerDescriptor? = nil) {
        var descriptor = TextureDescriptor(
            width: image.width,
            height: image.height,
            pixelFormat: image.format.toPixelFormat,
            textureUsage: [.read],
            textureType: .texture2D,
            image: image,
            samplerDescription: samplerDescription ?? image.samplerDescription
        )

        if let imported = image.importedTextureData, imported.settings.dimension == .texture2D {
            descriptor = imported.descriptor
            descriptor.samplerDescription = samplerDescription ?? imported.settings.sampler
        }

        let device = unsafe RenderEngine.shared.createLocalRenderDevice()
        let gpuTexture = device.createTexture(from: descriptor)
        let sampler = device.createSampler(from: descriptor.samplerDescription)

        self.width = descriptor.width
        self.height = descriptor.height
        self.mipmapLevelCount = max(1, descriptor.mipmapLevel)
        self.subresourceArrayLength = descriptor.textureType == .texture2DArray ? max(1, descriptor.arrayLength) : 1
        self.subresourcePixelFormat = descriptor.pixelFormat

        super.init(gpuTexture: gpuTexture, sampler: sampler, textureType: descriptor.textureType)
        self.assetMetaInfo = image.assetMetaInfo
        alphaMaskStorage.withLock { $0 = TextureAlphaMask(image: image) }
        colourThumbnailStorage.withLock { $0 = ColourThumbnail(image: image) }
    }

    /// Initialize a new texture from a descriptor.
    ///
    /// - Parameter descriptor: The descriptor to initialize the texture from.
    public init(descriptor: TextureDescriptor) {
        let device = unsafe RenderEngine.shared.createLocalRenderDevice()
        let gpuTexture = device.createTexture(from: descriptor)
        let sampler = device.createSampler(from: descriptor.samplerDescription)

        self.width = descriptor.width
        self.height = descriptor.height
        self.mipmapLevelCount = max(1, descriptor.mipmapLevel)
        self.subresourceArrayLength = descriptor.textureType == .texture2DArray ? max(1, descriptor.arrayLength) : 1
        self.subresourcePixelFormat = descriptor.pixelFormat

        super.init(gpuTexture: gpuTexture, sampler: sampler, textureType: descriptor.textureType)
        if let image = descriptor.image, descriptor.pixelFormat == image.format.toPixelFormat,
            descriptor.width == image.width, descriptor.height == image.height {
            alphaMaskStorage.withLock { $0 = TextureAlphaMask(image: image) }
            colourThumbnailStorage.withLock { $0 = ColourThumbnail(image: image) }
        }
    }

    // FIXME: (Vlad) Should remove it from Texture2D.
    /// The texture coordinates.
    open internal(set) var textureCoordinates: [Vector2] = [
        [0, 1], [1, 1], [1, 0], [0, 0],
    ]

    internal init(gpuTexture: GPUTexture, sampler: Sampler, size: SizeInt) {
        self.width = size.width
        self.height = size.height
        self.subresourceArrayLength = 1
        self.subresourcePixelFormat = .bgra8

        super.init(gpuTexture: gpuTexture, sampler: sampler, textureType: .texture2D)
    }

    /// Replace a region of the texture with new data.
    ///
    /// - Parameters:
    ///   - region: The region of the texture to replace.
    ///   - mipmapLevel: The mipmap level of the texture to replace.
    ///   - bytes: The data to replace the region with.
    ///   - bytesPerRow: The number of bytes per row of the data.
    public func replaceRegion(_ region: RectInt, mipmapLevel: Int = 0, withBytes bytes: UnsafeRawPointer, bytesPerRow: Int) {
        invalidatePickingAlphaMask()
        unsafe self.gpuTexture.replaceRegion(region, mipmapLevel: mipmapLevel, withBytes: bytes, bytesPerRow: bytesPerRow)
    }

    // MARK: - Resource & Codable

    /// Initialize a new texture from a decoder.
    ///
    /// - Parameter decoder: The decoder to initialize the texture from.
    /// - Throws: An error if the texture cannot be initialized from the decoder.
    public required convenience init(from decoder: any AssetDecoder) async throws {
        if Self.extensions().contains(where: { $0 == decoder.assetMeta.filePath.pathExtension }) {
            let dto = try decoder.decode(TextureSerializable.self)

            let filePath = dto.info?.assetAbsolutePath.path() ?? decoder.assetMeta.filePath.path()
            let samplerDesc = dto.sampler

            let image = try decoder.getOrLoadResource(
                Image.self,
                at: filePath
            )
            if image.asset.importedTextureData?.settings.dimension == .cube {
                throw TextureImportSettings.ImportError.requiresCubeLoader
            }
            self.init(image: image.asset, samplerDescription: samplerDesc)
        } else {
            let image = try await Image(from: decoder)
            if image.importedTextureData?.settings.dimension == .cube {
                throw TextureImportSettings.ImportError.requiresCubeLoader
            }
            self.init(image: image, samplerDescription: image.samplerDescription)
        }
    }

    /// Encode the texture to an encoder.
    ///
    /// - Parameter encoder: The encoder to encode the texture to.
    /// - Throws: An error if the texture cannot be encoded to the encoder.
    override public func encodeContents(with encoder: any AssetEncoder) async throws {
        try encoder.encode(
            TextureSerializable(
                info: self.assetMetaInfo,
                sampler: self.sampler.descriptor
            )
        )
    }
}

extension Texture2D {
    /// A white texture.
    public static var whiteTexture: Texture2D { fallback(.white) }

    package enum Fallback: Sendable { case white, black, clear, flatNormal, neutralTerrain }

    /// Keep default bindings with the renderer that allocated them across activity recreation.
    package static func fallback(_ key: Fallback) -> Texture2D {
        let engine: RenderEngine = unsafe RenderEngine.shared
        return engine.fallbackTextures.withLock { textures in
            if let texture = textures[key] { return texture }
            let image: Image
            switch key {
            case .white: image = Image(width: 1, height: 1, color: .white)
            case .black: image = Image(width: 1, height: 1, color: .black)
            case .clear: image = Image(width: 1, height: 1, color: .clear)
            case .flatNormal: image = Image(width: 1, height: 1, color: Color(red: 0.5, green: 0.5, blue: 1))
            case .neutralTerrain: image = Image(width: 1, height: 2, data: Data([255, 255, 255, 0, 0, 0, 0, 0]))
            }
            let texture = Texture2D(image: image)
            textures[key] = texture
            return texture
        }
    }
}

extension Texture2D {
    struct TextureSerializable: Codable {
        let info: AssetMetaInfo?
        let sampler: SamplerDescriptor
    }
}
