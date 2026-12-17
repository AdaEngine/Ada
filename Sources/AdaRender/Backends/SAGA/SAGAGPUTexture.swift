//
//  SAGAGPUTexture.swift
//  AdaEngine
//

#if SAGA_RENDER && canImport(SAGACompiler)
    import Foundation
    import Math
    #if SAGA_METAL_NATIVE_PASS && canImport(MetalFX) && (os(macOS) || os(iOS))
    import Metal
    #endif
    import SAGA
    import SAGACore
    import SAGAShaderIR
    import SAGATypes
    import Synchronization

    enum SAGATextureError: Error {
        case unsupportedPixelFormat
        case readbackUnavailable
    }

    extension PixelFormat {
        /// Browser mapping; depth/stencil uses the 24-bit variant WebGPU guarantees.
        var sagaFormat: TextureFormat? {
            switch self {
            case .none: nil
            case .bgra8: .bgra8Unorm
            case .bgra8_srgb: .bgra8UnormSrgb
            case .rgba8: .rgba8Unorm
            case .rgba_16f: .rgba16Float
            case .rgba_32f: .rgba32Float
            case .r32f: .r32Float
            case .depth_32f_stencil8, .depth24_stencil8: .depth24PlusStencil8
            case .depth_32f: .depth32Float
            }
        }
    }

    @_spi(Internal)
    public final class SAGAGPUTexture: GPUTexture, TextureSubresourceUploading, @unchecked Sendable {
        public let size: SizeInt
        public var label: String?
        let context: SAGAContext
        let slot: ResourceSlot<ResourceID>
        /// What sampling binds. Array and cube textures need an explicit view: a one-layer array otherwise resolves to a
        /// plain 2D view and a cube to an array view, which a `texture_2d_array` or `texture_cube` binding rejects.
        let sampledSlot: ResourceSlot<ResourceID>
        private let viewSlot: ResourceSlot<ResourceID>?
        let pixelFormat: PixelFormat
        #if SAGA_METAL_NATIVE_PASS && canImport(MetalFX) && (os(macOS) || os(iOS))
        let metalFXUsage: MTLTextureUsage
        let isSingleLevelMetalFXTexture: Bool
        #endif
        let allowsBindingCache: Bool
        let allowsTransientBindingCache: Bool
        private let ownsResource: Bool
        /// Single-level views, created on first use. Compute passes write one level at a time through these.
        private let mipViews = Mutex<[Int: ResourceSlot<ResourceID>]>([:])
        private let mipLevelCount: Int

        init(context: SAGAContext, descriptor: TextureDescriptor) throws {
            guard let format = descriptor.pixelFormat.sagaFormat else {
                throw SAGATextureError.unsupportedPixelFormat
            }
            self.context = context
            self.size = SizeInt(width: descriptor.width, height: descriptor.height)
            self.label = descriptor.debugLabel
            self.pixelFormat = descriptor.pixelFormat
            self.allowsBindingCache = descriptor.allowsBindingCache && !descriptor.textureUsage.contains(.renderTarget)
            self.allowsTransientBindingCache = descriptor.allowsBindingCache
            self.ownsResource = true
            self.mipLevelCount = max(1, descriptor.mipmapLevel)

            var usage: TextureUsage = []
            if descriptor.textureUsage.contains(.read) {
                usage.formUnion([.copyDestination, .copySource, .textureBinding])
            }
            if descriptor.textureUsage.contains(.write) {
                usage.insert(.copySource)
                #if SAGA_NATIVE
                // Vendor reconstruction (DLSS) writes its output as a storage image; only the Vulkan renderer needs this.
                if descriptor.pixelFormat == .rgba_16f || descriptor.pixelFormat == .rgba_32f { usage.insert(.storageBinding) }
                #endif
            }
            if descriptor.textureUsage.contains(.storage) {
                usage.formUnion([.storageBinding, .textureBinding, .copySource])
            }
            if descriptor.textureUsage.contains(.renderTarget) {
                usage.formUnion([.renderAttachment, .copySource])
            } else {
                usage.insert(.textureBinding)
            }
            // Uploads need a copy destination even for textures declared write-only.
            usage.insert(.copyDestination)

            #if SAGA_METAL_NATIVE_PASS && canImport(MetalFX) && (os(macOS) || os(iOS))
            // These SAGA descriptor flags guarantee the corresponding native texture usages.
            var metalUsage: MTLTextureUsage = []
            if usage.contains(.renderAttachment) { metalUsage.insert(.renderTarget) }
            if usage.contains(.textureBinding) { metalUsage.insert(.shaderRead) }
            if usage.contains(.storageBinding) { metalUsage.formUnion([.shaderRead, .shaderWrite]) }
            metalFXUsage = metalUsage
            isSingleLevelMetalFXTexture = descriptor.textureType == .texture2D && mipLevelCount == 1
            #endif

            let layers: Int = descriptor.textureType == .textureCube
                ? 6 : (descriptor.textureType == .texture2DArray ? max(1, descriptor.arrayLength) : 1)
            let sagaDescriptor = SAGATypes.TextureDescriptor(
                width: UInt32(descriptor.width),
                height: UInt32(descriptor.height),
                format: format,
                usage: usage,
                mipLevelCount: UInt32(max(1, descriptor.mipmapLevel)),
                arrayLayerCount: UInt32(layers),
                dimension: descriptor.textureType == .texture3D ? .d3 : (descriptor.textureType == .texture1D ? .d1 : .d2),
                depth: descriptor.textureType == .texture3D ? UInt32(max(1, descriptor.depth)) : 1
            )
            let slot = ResourceSlot<ResourceID>()
            self.slot = slot
            context.queue.enqueue { device in
                slot.fulfill(try await device.createTexture(sagaDescriptor))
            }
            let viewDimension: TextureViewDimension? = switch descriptor.textureType {
            case .texture2DArray: .d2Array
            case .textureCube: .cube
            default: nil
            }
            if let viewDimension {
                let view = ResourceSlot<ResourceID>()
                self.viewSlot = view
                self.sampledSlot = view
                context.queue.enqueue { device in
                    view.fulfill(try await device.createTextureView(texture: try slot.get(), .init(dimension: viewDimension)))
                }
            } else {
                self.viewSlot = nil
                self.sampledSlot = slot
            }

            let initial = descriptor.image.map { [TextureSubresource(image: $0, mipLevel: 0)] } ?? []
            for subresource in initial + descriptor.subresources {
                try? uploadSubresource(subresource)
            }
        }

        /// A view of one mip level, for storage writes or single-level sampling.
        func mipView(_ level: Int) -> ResourceSlot<ResourceID> {
            let level = min(max(level, 0), mipLevelCount - 1)
            let source = slot
            return mipViews.withLock { views in
                if let existing = views[level] {
                    return existing
                }
                let view = ResourceSlot<ResourceID>()
                views[level] = view
                context.queue.enqueue { device in
                    view.fulfill(try await device.createTextureView(
                        texture: try source.get(),
                        .init(baseMipLevel: UInt32(level), mipLevelCount: 1)
                    ))
                }
                return view
            }
        }

        deinit {
            guard ownsResource else {
                return
            }
            let slot = self.slot
            let viewSlot = self.viewSlot
            let mipSlots = mipViews.withLock { Array($0.values) }
            context.queue.enqueue { device in
                for mip in mipSlots {
                    if let view = try? mip.get() { try await device.destroyTextureView(view) }
                }
                if let viewSlot, let view = try? viewSlot.get() {
                    try await device.destroyTextureView(view)
                }
                if let id = try? slot.get() {
                    try await device.destroyTexture(id)
                }
            }
        }

        public func replaceRegion(_ region: RectInt, mipmapLevel: Int, withBytes bytes: UnsafeRawPointer, bytesPerRow: Int) {
            let data = unsafe [UInt8](UnsafeRawBufferPointer(start: bytes, count: bytesPerRow * region.size.height))
            write(
                data,
                bytesPerRow: bytesPerRow,
                region: TextureCopyRegion(
                    x: UInt32(region.origin.x),
                    y: UInt32(region.origin.y),
                    width: UInt32(region.size.width),
                    height: UInt32(region.size.height),
                    mipLevel: UInt32(mipmapLevel)
                )
            )
        }

        func uploadSubresource(_ resource: TextureSubresource) throws {
            let image = resource.image
            let bytesPerRow = pixelFormat.bytesPerComponent * image.width
            let data = unsafe image.data.withUnsafeBytes { unsafe [UInt8]($0) }
            write(
                data,
                bytesPerRow: bytesPerRow,
                region: TextureCopyRegion(
                    width: UInt32(image.width),
                    height: UInt32(image.height),
                    mipLevel: UInt32(resource.mipLevel),
                    arrayLayer: UInt32(resource.slice)
                )
            )
        }

        private func write(_ data: [UInt8], bytesPerRow: Int, region: TextureCopyRegion) {
            let slot = self.slot
            let layout = TextureDataLayout(bytesPerRow: UInt32(bytesPerRow), rowsPerImage: region.height)
            context.queue.enqueue { device in
                _ = try await device.writeTexture(try slot.get(), data: data, layout: layout, region: region)
            }
        }

        /// Reads mip 0 through an aligned staging buffer. Only 8-bit color formats convert to ``Image``.
        func readImage() async throws -> Image? {
            let imageFormat: Image.Format
            switch pixelFormat {
            case .bgra8: imageFormat = .bgra8
            case .bgra8_srgb: imageFormat = .bgra8_sRGB
            case .rgba8: imageFormat = .rgba8
            default: return nil
            }
            let width = size.width
            let height = size.height
            let bytesPerRow = width * 4
            let padded = (bytesPerRow + 255) & ~255
            let stagingByteCount = padded * height
            let byteCount = bytesPerRow * height
            guard byteCount > 0 else {
                return nil
            }
            let staging = context.createBuffer(
                BufferDescriptor(label: "texture-readback", size: UInt64(stagingByteCount), usage: [.copyDestination, .mapRead])
            )
            let source = self.slot
            // SAGA's snapshot on Vulkan copies into a dedicated host-cached buffer.
            // Mapping the ordinary transfer buffer reads uncached GPU memory on discrete adapters.
            let usesCachedSnapshot = context.shaderOutput == .spirv
            let pixels: Data = try await withCheckedThrowingContinuation { continuation in
                context.queue.enqueue { device in
                    do {
                        let dst = try staging.get()
                        do {
                            let src = try source.get()
                            let copy = BufferCommand.copyTextureToBuffer(source: src, destination: dst, bytesPerRow: UInt32(padded))
                            let pixels: Data
                            if usesCachedSnapshot {
                                let result = try await device.submitCommands([
                                    copy, .read(buffer: dst, byteCount: UInt64(stagingByteCount))
                                ]).wait()
                                guard let words = result.first, words.count == stagingByteCount / 4 else {
                                    throw SAGATextureError.readbackUnavailable
                                }
                                pixels = unsafe words.withUnsafeBytes {
                                    unsafe Self.packRows($0, bytesPerRow: bytesPerRow, stride: padded, height: height)
                                }
                            } else {
                                _ = try await device.submitCommands([copy]).wait()
                                let mapping = try await device.mapBuffer(dst, mode: .read)
                                let bytes = try await device.readMappedBytes(mapping)
                                try await device.unmapBuffer(dst)
                                pixels = unsafe bytes.withUnsafeBytes {
                                    unsafe Self.packRows($0, bytesPerRow: bytesPerRow, stride: padded, height: height)
                                }
                            }
                            try await device.destroyBuffer(dst)
                            continuation.resume(returning: pixels)
                        } catch {
                            try? await device.destroyBuffer(dst)
                            throw error
                        }
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            guard pixels.count == byteCount else {
                return nil
            }
            return Image(width: width, height: height, data: pixels, format: imageFormat)
        }

        private static func packRows(
            _ source: UnsafeRawBufferPointer, bytesPerRow: Int, stride: Int, height: Int
        ) -> Data {
            guard source.count >= stride * height, let base = source.baseAddress else {
                return Data()
            }
            let count = bytesPerRow * height
            if stride == bytesPerRow {
                return unsafe Data(bytes: base, count: count)
            }
            var packed = Data(count: count)
            unsafe packed.withUnsafeMutableBytes { destination in
                guard let output = destination.baseAddress else {
                    return
                }
                for row in 0..<height {
                    unsafe (output + row * bytesPerRow).copyMemory(from: base + row * stride, byteCount: bytesPerRow)
                }
            }
            return packed
        }
    }
#endif
