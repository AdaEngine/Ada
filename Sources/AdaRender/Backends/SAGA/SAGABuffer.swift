//
//  SAGABuffer.swift
//  AdaEngine
//

#if SAGA_RENDER && canImport(SAGACompiler)
    import Foundation
    import SAGA
    import SAGACore
    import SAGAShaderIR
    import SAGATypes
    import Synchronization

    extension ResourceOptions {
        /// Every AdaRender buffer may be written by the CPU and read by any pipeline stage.
        var sagaUsage: BufferUsage {
            [.copySource, .copyDestination, .storage, .uniform, .vertex, .index, .indirect]
        }
    }

    /// A GPU buffer backed by a SAGA resource.
    ///
    /// The buffer keeps a CPU shadow so ``contents()`` can hand out a writable pointer that is uploaded by ``unmap()``.
    @_spi(Internal)
    public class SAGABuffer: Buffer, @unchecked Sendable {
        /// A streaming buffer can use its upload array as its CPU shadow. Swift keeps the
        /// bytes of a queued transfer immutable until the last reader releases
        /// them. On the first map, switch permanently to a
        /// stable, aligned address for the rest of this buffer's lifetime.
        @safe private struct Shadow: ~Copyable, @unchecked Sendable {
            private var bytes: [UInt8] = []
            @unsafe private var pointer: UnsafeMutableRawPointer?

            mutating func write(_ source: UnsafeMutableRawPointer, range: Range<Int>, length: Int) -> [UInt8]? {
                guard unsafe pointer == nil else {
                    return nil
                }
                if bytes.isEmpty, range.count == length {
                    bytes = unsafe Array(UnsafeRawBufferPointer(start: source, count: length))
                } else {
                    if bytes.isEmpty { bytes = [UInt8](repeating: 0, count: length) }
                    unsafe bytes.withUnsafeMutableBytes { destination in
                        if let base = destination.baseAddress {
                            unsafe (base + range.lowerBound).copyMemory(from: source, byteCount: range.count)
                        }
                    }
                }
                return bytes
            }

            mutating func address(length: Int) -> UnsafeMutableRawPointer {
                if let pointer = unsafe pointer {
                    return unsafe pointer
                }
                let allocated = UnsafeMutableRawPointer.allocate(byteCount: max(1, length), alignment: 16)
                if bytes.isEmpty {
                    unsafe allocated.initializeMemory(as: UInt8.self, repeating: 0, count: max(1, length))
                } else {
                    unsafe bytes.withUnsafeBytes { source in
                        if let base = source.baseAddress { unsafe allocated.copyMemory(from: base, byteCount: source.count) }
                    }
                    bytes = []
                }
                unsafe pointer = allocated
                return unsafe allocated
            }

            deinit { unsafe pointer?.deallocate() }
        }

        private struct Upload: Sendable {
            let slot: ResourceSlot<ResourceID>
            let offset: UInt64
            let bytes: [UInt8]
        }

        // With the queue's 64-item limit, native batches use at most 4 MiB of staging bytes.
        private static let maximumBatchedNativeWrite = 64 * 1024

        let context: SAGAContext
        let slot: ResourceSlot<ResourceID>
        let usage: BufferUsage
        public let length: Int
        public var label: String?
        private let shadow = Mutex(Shadow())
        private let tracksShadowInput: Bool
        private let shadowGeneration = Mutex<UInt64?>(0)

        init(context: SAGAContext, label: String?, length: Int, usage: BufferUsage, tracksShadowInput: Bool = false) {
            self.context = context
            self.usage = usage
            self.label = label
            self.length = length
            #if os(Windows)
            self.tracksShadowInput = tracksShadowInput && (context.shaderOutput == .spirv || context.shaderOutput == .hlsl)
            #else
            self.tracksShadowInput = tracksShadowInput
            #endif
            self.slot = context.createBuffer(
                BufferDescriptor(label: label ?? "", size: UInt64(length), usage: usage)
            )
        }

        var shadowRasterRevision: UInt64? {
            tracksShadowInput ? shadowGeneration.withLock { $0 } : nil
        }

        var hasUntrackedShadowWrites: Bool {
            tracksShadowInput && shadowGeneration.withLock { $0 == nil }
        }

        func markShadowInputChanged() {
            if tracksShadowInput {
                shadowGeneration.withLock { generation in generation = generation.map { $0 &+ 1 } }
            }
        }

        func excludeFromShadowCache() {
            // A write encoded for later submission need not be covered by a future CPU upload.
            if tracksShadowInput { shadowGeneration.withLock { $0 = nil } }
        }

        deinit {
            let slot = self.slot
            context.queue.enqueue { device in
                if let id = try? slot.get() {
                    try await device.destroyBuffer(id)
                }
            }
        }

        public func contents() -> UnsafeMutableRawPointer {
            unsafe shadow.withLock { state in unsafe state.address(length: length) }
        }

        public func unmap() {
            let bytes = unsafe Array(UnsafeRawBufferPointer(start: contents(), count: length))
            upload(offset: 0, bytes: bytes)
        }

        public func setData(_ bytes: UnsafeMutableRawPointer, byteCount: Int, offset: Int) {
            guard byteCount > 0, offset >= 0, offset <= length, byteCount <= length - offset else {
                return
            }
            let range = offset..<(offset + byteCount)
            if length > Self.maximumBatchedNativeWrite,
               context.shaderOutput == .spirv || context.shaderOutput == .hlsl,
               let snapshot = shadow.withLock({ state in unsafe state.write(bytes, range: range, length: length) }) {
                upload(offset: offset, bytes: snapshot, source: range)
                return
            }
            let destination = unsafe contents() + offset
            unsafe destination.copyMemory(from: bytes, byteCount: byteCount)
            upload(offset: offset, bytes: unsafe Array(UnsafeRawBufferPointer(start: destination, count: byteCount)))
        }

        public func readData() async throws -> Data {
            let source = self.slot
            let length = self.length
            let staging = context.createBuffer(
                BufferDescriptor(label: "readback", size: UInt64((length + 3) & ~3), usage: [.copyDestination, .mapRead])
            )
            return try await withCheckedThrowingContinuation { continuation in
                context.queue.enqueue { device in
                    do {
                        let src = try source.get()
                        let dst = try staging.get()
                        _ = try await device.submitCommands([.copy(source: src, destination: dst)]).wait()
                        let mapping = try await device.mapBuffer(dst, mode: .read)
                        let bytes = try await device.readMappedBytes(mapping)
                        try await device.unmapBuffer(dst)
                        try await device.destroyBuffer(dst)
                        continuation.resume(returning: Data(bytes.prefix(length)))
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
        }

        private func upload(offset: Int, bytes: [UInt8], source: Range<Int>? = nil) {
            markShadowInputChanged()
            let slot = self.slot
            let usesNativeStaging = context.shaderOutput == .spirv || context.shaderOutput == .hlsl
            let range = source ?? bytes.indices
            if usesNativeStaging, range.count > Self.maximumBatchedNativeWrite {
                context.queue.enqueue { device in
                    _ = try await device.writeBuffer(
                        try slot.get(),
                        offset: UInt64(offset),
                        bytes: bytes,
                        dataOffset: UInt64(range.lowerBound),
                        byteCount: UInt64(range.count)
                    )
                }
                return
            }
            // Native backends can use shared staging and one fence for the writes in a submission.
            // A draw, copy, or resource lifetime operation seals the batch at its queue position.
            #if os(Windows)
            let deferUntilBoundary = usesNativeStaging
            #else
            let deferUntilBoundary = false
            #endif
            let payload = range == bytes.indices ? bytes : Array(bytes[range])
            context.queue.enqueueAdjacent(
                Upload(slot: slot, offset: UInt64(offset), bytes: payload),
                deferUntilBoundary: deferUntilBoundary
            ) { device, uploads in
                do {
                    let commands = try uploads.map {
                        try BufferCommand.writeBytes(buffer: $0.slot.get(), offset: $0.offset, bytes: $0.bytes)
                    }
                    _ = try await device.submitCommands(commands)
                } catch {
                    // Preserve the valid neighbors if one upload was rejected before submission.
                    var firstFailure: (any Error)?
                    for upload in uploads {
                        do {
                            _ = try await device.writeBuffer(try upload.slot.get(), offset: upload.offset, bytes: upload.bytes)
                        } catch {
                            if firstFailure == nil { firstFailure = error }
                        }
                    }
                    if let firstFailure { throw firstFailure }
                }
            }
        }
    }

    @_spi(Internal)
    public final class SAGAUniformBuffer: SAGABuffer, UniformBuffer, @unchecked Sendable {
        public let binding: Int

        init(context: SAGAContext, length: Int, binding: Int) {
            self.binding = binding
            // WebGPU requires uniform buffers aligned to 16 bytes.
            super.init(context: context, label: nil, length: (length + 15) & ~15, usage: ResourceOptions.storageShared.sagaUsage)
        }
    }

    @_spi(Internal)
    public final class SAGAVertexBuffer: SAGABuffer, VertexBuffer, @unchecked Sendable {
        public let binding: Int

        init(context: SAGAContext, label: String?, length: Int, binding: Int) {
            self.binding = binding
            super.init(context: context, label: label, length: length, usage: ResourceOptions.storageShared.sagaUsage, tracksShadowInput: true)
        }
    }

    @_spi(Internal)
    public final class SAGAIndexBuffer: SAGABuffer, IndexBuffer, @unchecked Sendable {
        public let indexFormat: IndexBufferFormat

        init(context: SAGAContext, label: String?, format: IndexBufferFormat, length: Int) {
            self.indexFormat = format
            super.init(context: context, label: label, length: (length + 3) & ~3, usage: ResourceOptions.storageShared.sagaUsage, tracksShadowInput: true)
        }
    }
#endif
