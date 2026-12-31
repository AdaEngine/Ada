import AdaECS
import AdaRender
import Foundation
import Math

/// Stable identity plus a component-owned update counter, including component replacement.
public struct SkinningPoseRevision: Sendable, Equatable {
    public let id: UUID
    public let generation: UInt64
    public init(id: UUID, generation: UInt64) {
        self.id = id
        self.generation = generation
    }
}

/// Reused, frame-buffered joint palettes shared by the main and shadow passes.
public struct Skinning3DUniforms: Resource {
    // Per-rig import limit. Vertex shaders read the palettes as read-only storage,
    // so the number of joints per draw is independent of the limit for one rig.
    public static let maximumJoints = 256
    public static let binding = 14
    private struct Entry {
        var buffers: [(any UniformBuffer)?]
        var frame: Int
        var previousBuffers: [(any UniformBuffer)?]
        var matrices: [Transform3D]
        var revision: SkinningPoseRevision?
        var uploaded: [SkinningPoseRevision?]
        var previousUploaded: [SkinningPoseRevision?]
        var page: Int?
        var offset = 0
    }
    private var entries: [Entity.ID: Entry] = [:]
    private var frame = 0
    private var currentIndex = 0
    private let bufferCount: Int
    private var upload = [Transform3D](repeating: .identity, count: maximumJoints)
    private struct PackedPage {
        var current: [Transform3D]
        var previous: [Transform3D]
        var buffers: [(any UniformBuffer)?]
        var previousBuffers: [(any UniformBuffer)?]
        var used = 0
        var reuseHistory = true

        init(capacity: Int, bufferCount: Int) {
            current = Array(repeating: .identity, count: capacity)
            previous = Array(repeating: .identity, count: capacity)
            buffers = Array(repeating: nil, count: bufferCount + 1)
            previousBuffers = Array(repeating: nil, count: bufferCount)
        }

        mutating func beginFrame() {
            swap(&current, &previous)
            used = 0
            reuseHistory = true
        }
    }
    private var packedPages: [PackedPage] = []
    private var packedPage = 0
    // A current palette can also be read by the next frame's motion pass.
    // Keep that extra reader out of the slot selected for this frame's write.
    private var packedIndex = 0
    private var historyIndex: Int { packedIndex == 0 ? bufferCount : packedIndex - 1 }
    public private(set) var identityBuffer: (any UniformBuffer)?

    public init() {
        bufferCount = max(1, unsafe RenderEngine.configurations.maxFramesInFlight)
    }

    public mutating func beginFrame(device: RenderDevice) {
        for (entity, entry) in entries where entry.frame != frame {
            entries.removeValue(forKey: entity)
        }
        frame &+= 1
        currentIndex = (currentIndex + 1) % bufferCount
        // Keep small scenes at 16 KiB. Once a frame fills more than two such
        // pages, pack up to 256 KiB per draw. Hysteresis avoids reallocating at
        // the boundary. The first write after a resize reconstructs exact motion
        // history from the individual entries, including unmoved page-zero slots.
        let joints = packedPages.reduce(0) { $0 + $1.used }
        let capacity = packedPages.first?.current.count ?? Self.maximumJoints
        if capacity == Self.maximumJoints && joints > Self.maximumJoints * 2 {
            packedPages = [PackedPage(capacity: 4096, bufferCount: bufferCount)]
        } else if capacity > Self.maximumJoints && joints <= Self.maximumJoints {
            packedPages.removeAll()
        } else {
            for index in packedPages.indices { packedPages[index].beginFrame() }
        }
        packedPage = 0
        packedIndex = (packedIndex + 1) % (bufferCount + 1)
        if identityBuffer == nil {
            identityBuffer = device.createUniformBuffer(Transform3D.self, count: Self.maximumJoints, binding: Self.binding)
            identityBuffer?.setElements(&upload)
        }
    }

    public func buffer(for entity: Entity.ID) -> (any UniformBuffer)? {
        guard let entry = entries[entity], entry.frame == frame else {
            return nil
        }
        if let page = entry.page {
            return packedPages[page].buffers[packedIndex]
        }
        return entry.buffers[currentIndex]
    }

    /// Current CPU palette, also used by portable world-space ray geometry preparation.
    func matrices(for entity: Entity.ID) -> [Transform3D] {
        guard let entry = entries[entity], entry.frame == frame else {
            return []
        }
        return entry.matrices
    }

    public func previousBuffer(for entity: Entity.ID) -> (any UniformBuffer)? {
        guard let entry = entries[entity], entry.frame == frame else {
            return nil
        }
        if let page = entry.page {
            if packedPages[page].reuseHistory {
                return packedPages[page].buffers[historyIndex]
            }
            return packedPages[page].previousBuffers[currentIndex]
        }
        return entry.previousBuffers[currentIndex]
    }

    public mutating func write(_ matrices: [Transform3D], for entity: Entity.ID, device: RenderDevice) -> (any UniformBuffer)? {
        write(matrices, for: entity, device: device, revision: nil)
    }

    /// Joint base within a shared palette page. Non-packed entities use zero.
    public func packedOffset(for entity: Entity.ID) -> Int {
        guard let entry = entries[entity], entry.frame == frame else {
            return 0
        }
        return entry.offset
    }

    /// Packs exact current and previous poses into a shared storage binding.
    /// Call finishPackedWrites once after all poses have been extracted.
    public mutating func writePacked(
        _ matrices: [Transform3D],
        for entity: Entity.ID,
        device: RenderDevice,
        revision: SkinningPoseRevision?
    ) -> (any UniformBuffer)? {
        guard !matrices.isEmpty, matrices.count <= Self.maximumJoints else {
            return nil
        }
        let capacity = packedPages.first?.current.count ?? Self.maximumJoints
        if packedPages.indices.contains(packedPage), packedPages[packedPage].used + matrices.count > capacity {
            packedPage += 1
        }
        if !packedPages.indices.contains(packedPage) {
            packedPages.append(PackedPage(capacity: capacity, bufferCount: bufferCount))
        }
        if packedPages[packedPage].buffers[packedIndex] == nil {
            packedPages[packedPage].buffers[packedIndex] = device.createUniformBuffer(
                Transform3D.self, count: capacity, binding: Self.binding
            )
        }
        let base = packedPages[packedPage].used
        let old = entries[entity]
        let compatible = old?.matrices.count == matrices.count && old?.revision?.id == revision?.id
        if !compatible || old?.page != packedPage || old?.offset != base || old?.frame != (frame &- 1)
            || packedPages[packedPage].buffers[historyIndex] == nil {
            // One remapped slot switches the entire batch to a shared fallback.
            // beginFrame already retained the prior CPU bytes for unchanged slots.
            packedPages[packedPage].reuseHistory = false
            let previous = compatible ? old?.matrices ?? matrices : matrices
            packedPages[packedPage].previous.replaceSubrange(base ..< base + previous.count, with: previous)
            if packedPages[packedPage].previousBuffers[currentIndex] == nil {
                packedPages[packedPage].previousBuffers[currentIndex] = device.createUniformBuffer(
                    Transform3D.self, count: capacity, binding: 24
                )
            }
        }
        packedPages[packedPage].current.replaceSubrange(base ..< base + matrices.count, with: matrices)
        packedPages[packedPage].used += matrices.count
        entries[entity] = Entry(
            buffers: [],
            frame: frame,
            previousBuffers: [],
            matrices: matrices,
            revision: revision,
            uploaded: [],
            previousUploaded: [],
            page: packedPage,
            offset: base
        )
        return packedPages[packedPage].buffers[packedIndex]
    }

    /// Main and shadow passes share the current page. Stable motion history is already resident.
    public mutating func finishPackedWrites() {
        for index in packedPages.indices where packedPages[index].used > 0 {
            let current = packedPages[index].buffers[packedIndex]
            current?.setElements(&packedPages[index].current)
            if !packedPages[index].reuseHistory {
                let previous = packedPages[index].previousBuffers[currentIndex]
                previous?.setElements(&packedPages[index].previous)
            }
        }
    }

    /// Reuses unchanged GPU palette uploads while keeping current/previous frame histories separate.
    public mutating func write(_ matrices: [Transform3D], for entity: Entity.ID, device: RenderDevice, revision: SkinningPoseRevision?) -> (any UniformBuffer)? {
        guard !matrices.isEmpty, matrices.count <= Self.maximumJoints else {
            return nil
        }
        var entry =
            entries[entity]
            ?? Entry(
                buffers: Array(repeating: nil, count: bufferCount),
                frame: frame,
                previousBuffers: Array(repeating: nil, count: bufferCount),
                matrices: matrices,
                revision: revision,
                uploaded: Array(repeating: nil, count: bufferCount),
                previousUploaded: Array(repeating: nil, count: bufferCount)
            )
        if entry.page != nil {
            // Leaving a batch must never write an individual pose into a page
            // that still belongs to other instances.
            entry.buffers = Array(repeating: nil, count: bufferCount)
            entry.previousBuffers = Array(repeating: nil, count: bufferCount)
            entry.uploaded = Array(repeating: nil, count: bufferCount)
            entry.previousUploaded = Array(repeating: nil, count: bufferCount)
            entry.page = nil
            entry.offset = 0
        }
        if entry.previousBuffers[currentIndex] == nil {
            entry.previousBuffers[currentIndex] = device.createUniformBuffer(Transform3D.self, count: Self.maximumJoints, binding: 24)
        }
        let compatible = entry.matrices.count == matrices.count && entry.revision?.id == revision?.id
        let previous = compatible ? entry.matrices : matrices
        let previousRevision = compatible ? entry.revision : revision
        if revision == nil || entry.previousUploaded[currentIndex] != previousRevision {
            for index in upload.indices { upload[index] = index < previous.count ? previous[index] : .identity }
            entry.previousBuffers[currentIndex]?.setElements(&upload)
            entry.previousUploaded[currentIndex] = previousRevision
        }
        entry.matrices = matrices
        entry.revision = revision
        if entry.buffers[currentIndex] == nil {
            entry.buffers[currentIndex] = device.createUniformBuffer(Transform3D.self, count: Self.maximumJoints, binding: Self.binding)
        }
        if revision == nil || entry.uploaded[currentIndex] != revision {
            for index in upload.indices { upload[index] = index < matrices.count ? matrices[index] : .identity }
            entry.buffers[currentIndex]?.setElements(&upload)
            entry.uploaded[currentIndex] = revision
        }
        entry.frame = frame
        entries[entity] = entry
        return entry.buffers[currentIndex]
    }
}
