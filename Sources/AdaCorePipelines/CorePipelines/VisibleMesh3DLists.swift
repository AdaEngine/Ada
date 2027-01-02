import AdaECS
@_spi(Internal) import AdaRender
import AdaUtils
import Math

/// Only the standard flat shader decodes per-instance emission in place of unused texture flags.
package protocol Flat3DGeometryPass: AnyObject, MeshletGeometryDrawPass {
    func renderGeometry(
        with encoder: RenderCommandEncoder, world: World, view: Entity, items: [Opaque3DRenderItem]
    ) throws
}

/// The camera's compact draw buffers. DrawPass reads these only while the main 3D node encodes that view.
public struct Active3DInstanceBuffers: Resource {
    public var instances: BufferData<Flat3DInstanceData>?
    public var defaults: BufferData<Flat3DDefaultVertexData>?
    public var indirectArguments: (any Buffer)?
    /// Valid only while encoding the forward pass of this camera.
    package var supportsDirectPCF = false
    public init() {}
}

/// Compact, frame-buffered draw lists per camera and per shadow cascade.
/// A cheap rolling hash used to tell whether a shadow face would draw the same thing as last frame.
struct FrameDigest3D: Sendable {
    private(set) var value: UInt64 = 0xcbf2_9ce4_8422_2325

    mutating func combine(_ word: UInt64) {
        value = (value ^ word) &* 0x0000_0100_0000_01b3
        value ^= value >> 29
    }

    mutating func combine(_ float: Float) { combine(UInt64(float.bitPattern)) }

    mutating func combine(_ vector: Vector4) {
        combine(vector.x)
        combine(vector.y)
        combine(vector.z)
        combine(vector.w)
    }

    mutating func combine(_ matrix: Transform3D) {
        combine(matrix.x)
        combine(matrix.y)
        combine(matrix.z)
        combine(matrix.w)
    }
}

public struct VisibleMesh3DLists: Resource {
    #if DEBUG
    static let partResolutionObserver = TaskLocal<(@Sendable () -> Void)?>(wrappedValue: nil)
    #endif

    private struct Key: Hashable {
        var view: Entity.ID
        var pass: Int
    }

    private struct MainInputs: Equatable {
        let revision: RID
        let device: ObjectIdentifier
        let view: Transform3D
        let projection: Transform3D
        let culling: Transform3D
        let frustumCulling: Bool
        let distanceCulling: Bool
        let lod: Bool

        init?(
            revision: RID?,
            device: RenderDevice,
            view: Transform3D,
            projection: Transform3D,
            culling: Transform3D,
            settings: MeshVisibilitySettings3D
        ) {
            // GPU visibility and meshlets may depend on additional per-frame inputs.
            guard let revision, !settings.gpuOcclusion, settings.meshlets == .disabled else {
                return nil
            }
            self.revision = revision
            self.device = ObjectIdentifier(device)
            self.view = view
            self.projection = projection
            self.culling = culling
            frustumCulling = settings.frustumCulling
            distanceCulling = settings.distanceCulling
            lod = settings.lod
        }
    }

    private struct Entry {
        var mainInputs: MainInputs?
        var materialRevisions: [UInt64] = []
        var mergedMaterials: [(material: PBRMaterial, revision: UInt64)] = []
        var buffers = Opaque3DInstanceBuffers()
        var items: [Opaque3DRenderItem] = []
        var candidates: [GPUVisibilityCandidate] = []
        var count = Visibility3DCount()
        var records: [Record] = []
        var order: [Int32] = []
        var digest = FrameDigest3D()
        var isDynamic = false

        func matches(_ inputs: MainInputs) -> Bool {
            // Live materials can change after extraction. Pipelined snapshots
            // are independent objects and are checked by the same rule.
            guard mainInputs == inputs, materialRevisions.count == items.count else {
                return false
            }
            return mergedMaterials.allSatisfy { $0.material.stateRevision == $0.revision } && items.indices.allSatisfy {
                (items[$0].material as? PBRMaterial)?.stateRevision == materialRevisions[$0]
            }
        }

        func refreshMaterials(device: RenderDevice, materials: inout PBR3DUniforms) {
            for item in items {
                let part = item.mesh.models[item.modelIndex].parts[item.partIndex]
                materials.write(material: item.material, descriptor: part.vertexDescriptor, device: device)
            }
        }

        /// A plain source has a single placement, no LOD or distance fade.
        /// The unpermuted records enumerate its parts in source order. Verify
        /// exactly the same visible sources, including force-visible meshes.
        func sameVisibility(_ meshes: [Mesh3DRenderSource], inputs: MainInputs) -> Bool {
            guard meshes.count == count.candidates else {
                return false
            }
            guard inputs.frustumCulling else {
                return true
            }
            let frustum = MeshVisibilityFrustum3D(viewProjection: inputs.culling)
            var next = 0, visible = 0
            for index in meshes.indices {
                if !meshes[index].forceVisible, let bounds = meshes[index].bounds, !frustum.intersects(bounds) {
                    continue
                }
                guard next < records.count, records[next].source == Int32(index) else {
                    return false
                }
                visible += 1
                repeat { next += 1 } while next < records.count && records[next].source == Int32(index)
            }
            return next == records.count && visible == count.visibleMeshes
        }

        mutating func refreshMotion(
            _ meshes: [Mesh3DRenderSource], inputs: MainInputs, device: RenderDevice
        ) -> Bool {
            guard sameVisibility(meshes, inputs: inputs) else {
                return false
            }
            let records = records, order = order
            func source(_ slot: Int) -> Int { Int(records[Int(order[slot])].source) }
            guard buffers.updateTransforms(count: order.count, at: { slot in
                let i = source(slot)
                return (meshes[i].transform, meshes[i].previousTransform)
            }) else { return false }
            for index in items.indices {
                let previous = items[index]
                guard let range = previous.batchRange else { continue }
                let matrix = meshes[source(Int(range.lowerBound))].transform
                if previous.worldTransform == matrix { continue }
                items[index] = Opaque3DRenderItem(
                    entity: previous.entity,
                    drawPass: previous.drawPass,
                    sortKey: previous.sortKey,
                    modelIndex: previous.modelIndex,
                    partIndex: previous.partIndex,
                    mesh: previous.mesh,
                    material: previous.material,
                    worldTransform: matrix,
                    castShadows: previous.castShadows,
                    receiveShadows: previous.receiveShadows,
                    batchRange: range,
                    skinningBuffer: nil,
                    morphBuffer: nil
                )
                items[index].forceVisible = previous.forceVisible
            }
            buffers.write(to: device)
            return true
        }
    }

    private struct SelectionKey: Hashable {
        var view: Entity.ID
        var entity: Entity.ID
        var instance: UInt64
        var instanced: Bool
    }
    private struct SelectionSource: Hashable {
        let entity: Entity.ID
        let instanced: Bool
    }
    private struct Membership {
        let revision: RID
        let ids: Set<UInt64>?
    }
    private struct BatchKey: Hashable {
        var vertex: ObjectIdentifier
        var index: ObjectIdentifier
        var indexCount: Int
        var material: MaterialKey
        var descriptor: Int32
        var skin: ObjectIdentifier?
        var morph: ObjectIdentifier?
        var decalReceiver: Entity.ID?
        var cast: Bool
        var receive: Bool

        // Flat 3D uses shadowFlags.x for disabled, self-shadowing and receive-only surfaces.
        var shadowReceiver: Float {
            receive ? (cast ? 1 : 2) : 0
        }
    }

    private enum MaterialKey: Hashable {
        case identity(RID)
        case instanceEmission
        // Shadow shaders consume the shared parameter buffer and base texture;
        // separate material objects with identical bindings can share a draw.
        case shadow(ObjectIdentifier, ObjectIdentifier?)
    }

    /// What a part contributes to a batch that does not depend on which source it came from. Built once per
    /// distinct batch per call instead of once per visible part.
    private struct BatchTemplate {
        var color: Vector4
        var material: Vector4
        var textureFlags: Vector4
        var shadowFlags: Vector4
        var blended: Bool
        /// Batch order, assigned when the first record of this batch is appended.
        var rank: Int
        /// Hash of the batch key, which names the mesh part, material parameters and skin of every instance in it.
        var batchHash: UInt64 = 0
        var joinsPrevious = false

        mutating func encodeEmission(_ factor: Vector3) {
            // W = -1/-2 preserves the original tangent bit. All three texture bits are unused.
            if textureFlags.w >= 0 { textureFlags = Vector4(factor, -1 - textureFlags.w) }
        }
    }

    private struct Emitter {
        let template: Int
        let geometry: BatchKey
        let material: PBRMaterial
    }

    private static func canInstanceEmission(_ material: PBRMaterial) -> Bool {
        material.emissiveStrength > 0 && type(of: material) == PBRMaterial.self
            && material.effectiveAlphaMode == .opaque && material.graphMaterial == nil
            && material.baseColorTexture == nil && material.metallicRoughnessTexture == nil
            && material.normalTexture == nil && material.emissiveTexture == nil
            && material.occlusionTexture == nil && material.heightTexture == nil
            && material.shaderFeatures.isEmpty
    }

    /// Delay uniform allocation until the draw boundaries are known. The main pass groups
    /// by material, so a material shared with another part must keep its own draw order.
    private static func prepareEmitters(
        _ emitters: [Emitter],
        batches: [BatchKey: Int32],
        descriptors: [VertexDescriptor],
        templates: inout [BatchTemplate],
        entry: inout Entry,
        materials: inout PBR3DUniforms,
        device: RenderDevice
    ) {
        guard !emitters.isEmpty else {
            return
        }
        var seen = Set<RID>()
        var repeated = Set<RID>()
        for key in batches.keys {
            if case .identity(let id) = key.material, !seen.insert(id).inserted { repeated.insert(id) }
        }
        var previous: (emitter: Emitter, words: [SIMD4<UInt32>])?
        for emitter in emitters {
            let descriptor = descriptors[Int(emitter.geometry.descriptor)]
            let material = emitter.material
            let words = PBR3DUniform(material: material, descriptor: descriptor).bitPatterns(instanceEmission: true)
            if let previous, previous.emitter.template + 1 == emitter.template,
               previous.emitter.geometry == emitter.geometry, previous.words == words,
               !repeated.contains(material.rid), !repeated.contains(previous.emitter.material.rid) {
                templates[previous.emitter.template].encodeEmission(previous.emitter.material.emissiveFactor)
                templates[emitter.template].encodeEmission(material.emissiveFactor)
                templates[emitter.template].joinsPrevious = true
                entry.mergedMaterials.append((material, material.stateRevision))
            } else {
                materials.write(material: material, descriptor: descriptor, device: device)
            }
            previous = (emitter, words)
        }
    }

    /// Identical rigid meshes or meshes sharing one skinning page can share immutable draw metadata.
    /// The records retain each instance's source, pose offset, fade and transforms.
    /// Array storage identity is only compared inside this synchronous borrow.
    private static func shareParts(
        _ sources: [Mesh3DRenderSource], from previous: Int, to next: Int
    ) -> Bool {
        guard sources[previous].skinningBuffer === sources[next].skinningBuffer,
              sources[next].instances == nil, sources[next].alternatives.isEmpty,
              sources[next].morphBuffers.isEmpty, sources[next].decals.isEmpty,
              sources[previous].castShadows == sources[next].castShadows,
              sources[previous].receiveShadows == sources[next].receiveShadows,
              sources[previous].mesh.models.count == sources[next].mesh.models.count,
              sources[previous].materials.elementsEqual(sources[next].materials, by: { $0 === $1 })
        else { return false }
        return unsafe sources[previous].mesh.models.withUnsafeBufferPointer { left in
            unsafe sources[next].mesh.models.withUnsafeBufferPointer { right in
                unsafe left.baseAddress == right.baseAddress
            }
        }
    }

    /// A visible part, kept free of references so building, ordering and reading thousands of them costs no
    /// reference counting.
    private struct Record {
        var source: Int32
        var instance: Int32
        var lod: Int32
        var model: Int32
        var part: Int32
        var material: Int32
        var template: Int32
        var fade: Float
    }

    /// Within a single view pass, store indices into the records already
    /// emitted for this LOD so appending more placements never copies a retained slice.
    private struct PreparedParts {
        var lod: Int
        var records: Range<Int>
        var triangles: Int
        var lod0Triangles: Int
    }

    private var entries: [Key: Entry] = [:]
    /// Passes prepared since creation, for tests that check which lists a frame rebuilt.
    private(set) var preparedPassCount = 0
    private var history: [SelectionKey: Int] = [:]
    private var membership: [SelectionSource: Membership] = [:]
    var cachedLODSelectionCount: Int { history.count }
    private(set) var historyReconciliationCount = 0
    public init() {}

    /// Drop the retained draw items and their buffers without disturbing other passes for this view.
    mutating func discard(view: Entity.ID, pass: Int) {
        entries.removeValue(forKey: Key(view: view, pass: pass))
    }

    public mutating func retainViews(_ views: [Entity.ID]) {
        for key in entries.keys where !views.contains(key.view) { entries.removeValue(forKey: key) }
        for key in history.keys where !views.contains(key.view) { history.removeValue(forKey: key) }
    }

    mutating func prepareMain(
        sources: ExtractedMesh3DSources,
        view: Entity.ID,
        viewMatrix: Transform3D,
        projection: Transform3D,
        cullingProjection: Transform3D,
        settings: MeshVisibilitySettings3D,
        device: RenderDevice,
        materials: inout PBR3DUniforms
    ) {
        let key = Key(view: view, pass: -1)
        let inputs = MainInputs(
            revision: sources.batchRevision,
            device: device,
            view: viewMatrix,
            projection: projection,
            culling: cullingProjection,
            settings: settings
        )
        if let inputs, entries[key]?.matches(inputs) == true, var entry = entries.removeValue(forKey: key) {
            // Static snapshots keep using the last read-only buffer. Motion
            // advances its ring and recomputes culling before writing any data.
            let reusable = sources.transformChanges?.isEmpty == true
                || entry.refreshMotion(sources.meshes, inputs: inputs, device: device)
            if reusable { entry.refreshMaterials(device: device, materials: &materials) }
            entries[key] = entry
            if reusable {
                return
            }
        }
        prepare(
            sources: sources.meshes,
            view: view,
            pass: -1,
            viewMatrix: viewMatrix,
            projection: projection,
            cullingProjection: cullingProjection,
            settings: settings,
            device: device,
            materials: &materials
        )
        if let inputs, var entry = entries.removeValue(forKey: key) {
            entry.mainInputs = inputs
            entry.materialRevisions = entry.items.compactMap { ($0.material as? PBRMaterial)?.stateRevision }
            entries[key] = entry
        }
    }

    public mutating func prepare(
        sources: [Mesh3DRenderSource],
        view: Entity.ID,
        pass: Int,
        viewMatrix: Transform3D,
        projection: Transform3D,
        cullingProjection: Transform3D,
        settings: MeshVisibilitySettings3D,
        device: RenderDevice,
        materials: inout PBR3DUniforms,
        reconcileMembership: Bool = true
    ) {
        if reconcileMembership { reconcileHistory(sources: sources) }
        preparedPassCount &+= 1
        let key = Key(view: view, pass: pass)
        var entry = entries.removeValue(forKey: key) ?? Entry()
        entry.mainInputs = nil
        entry.materialRevisions.removeAll(keepingCapacity: true)
        entry.mergedMaterials.removeAll(keepingCapacity: true)
        entry.items.removeAll(keepingCapacity: true)
        entry.buffers.beginFrame()
        entry.records.removeAll(keepingCapacity: true)
        entry.order.removeAll(keepingCapacity: true)
        entry.candidates.removeAll(keepingCapacity: true)
        entry.count = Visibility3DCount()
        entry.digest = FrameDigest3D()
        entry.isDynamic = false
        let cameraPosition = viewMatrix.inverse.origin
        let frustum = MeshVisibilityFrustum3D(viewProjection: cullingProjection)
        let isShadowPass = pass >= 0
        var templateIndex: [BatchKey: Int32] = [:]
        var templates: [BatchTemplate] = []
        var emitters: [Emitter] = []
        let allowEmitters = !isShadowPass && !settings.gpuOcclusion && settings.meshlets == .disabled
        var rankCount = 0
        var adjacent: (source: Int, parts: PreparedParts)?
        var descriptors: [VertexDescriptor] = []
        // The loops read fields straight from the array instead of binding each source: a source is a large value
        // with several references, and copying it for every pass and every mesh dominated this function.
        for sourceIndex in sources.indices {
            if isShadowPass && !sources[sourceIndex].castShadows { continue }
            var prototypeBounds = sources[sourceIndex].mesh.bounds
            if sources[sourceIndex].instances != nil {
                for alternative in sources[sourceIndex].alternatives {
                    prototypeBounds = AABB(min: min(prototypeBounds.min, alternative.bounds.min), max: max(prototypeBounds.max, alternative.bounds.max))
                }
            }
            let instances = sources[sourceIndex].instances
            let count = instances?.count ?? 1
            let parent = sources[sourceIndex].transform
            var prototype: PreparedParts?
            for ordinal in 0..<count {
                let placement = instances == nil ? -1 : ordinal
                let instanceTransform = instances.map { parent * $0[ordinal].transform } ?? parent
                let instanceBounds = placement >= 0 ? MeshVisibility3DMath.transformed(prototypeBounds, by: instanceTransform) : sources[sourceIndex].bounds
                entry.count.candidates += 1
                if settings.frustumCulling, !sources[sourceIndex].forceVisible, let bounds = instanceBounds,
                    !frustum.intersects(bounds) {
                    entry.count.frustumRejected += 1
                    continue
                }
                var fade: Float = 1
                if settings.distanceCulling, let maximum = sources[sourceIndex].maximumDistance, maximum.isFinite, maximum > 0 {
                    let center = instanceBounds?.center ?? instanceTransform.origin
                    let distance = (center - cameraPosition).length
                    if distance >= maximum {
                        entry.count.distanceRejected += 1
                        continue
                    }
                    let fadeDistance = finiteRenderValue(sources[sourceIndex].fadeDistance, fallback: 4, range: 0...maximum)
                    if fadeDistance > 0 { fade = min(max((maximum - distance) / fadeDistance, 0), 1) }
                }
                var lod = 0
                // A mesh with no alternatives is always level zero; skipping the selection also keeps it out of the
                // hysteresis history, which only matters for meshes that can change level.
                if settings.lod, !sources[sourceIndex].alternatives.isEmpty, let bounds = instanceBounds {
                    let selectionKey = SelectionKey(
                        view: view,
                        entity: sources[sourceIndex].entity,
                        instance: placement >= 0 ? sources[sourceIndex].instances?[placement].id ?? 0 : 0,
                        instanced: placement >= 0
                    )
                    lod = MeshVisibility3DMath.selectLOD(
                        size: MeshVisibility3DMath.projectedDiameter(bounds, view: viewMatrix, projection: projection),
                        thresholds: sources[sourceIndex].thresholds,
                        levels: sources[sourceIndex].alternatives.count + 1,
                        previous: history[selectionKey],
                        hysteresis: sources[sourceIndex].hysteresis
                    )
                    history[selectionKey] = lod
                }
                entry.count.visibleMeshes += 1
                entry.count.lodInstances[min(lod, 2)] += 1
                if let adjacent, prototype == nil, lod == 0,
                   Self.shareParts(sources, from: adjacent.source, to: sourceIndex) {
                    prototype = adjacent.parts
                }
                if let prototype, prototype.lod == lod {
                    for index in prototype.records {
                        var record = entry.records[index]
                        record.source = Int32(sourceIndex)
                        record.instance = Int32(placement)
                        record.fade = fade
                        entry.records.append(record)
                    }
                    entry.count.triangles += prototype.triangles
                    entry.count.lod0Triangles += prototype.lod0Triangles
                    continue
                }
                let start = entry.records.count
                let triangles = entry.count.triangles
                let lod0Triangles = entry.count.lod0Triangles
                #if DEBUG
                Self.partResolutionObserver.get()?()
                #endif
                let sourceMesh = sources[sourceIndex].mesh
                for modelIndex in sourceMesh.models.indices {
                    for partIndex in sourceMesh.models[modelIndex].parts.indices {
                        entry.count.lod0Triangles += sourceMesh.models[modelIndex].parts[partIndex].indexCount / 3
                    }
                }
                let mesh = lod == 0 ? sourceMesh : sources[sourceIndex].alternatives[lod - 1]
                for modelIndex in mesh.models.indices {
                    let parts = mesh.models[modelIndex].parts
                    for partIndex in parts.indices {
                        let materialIndex = parts[partIndex].materialIndex
                        guard sources[sourceIndex].materials.indices.contains(materialIndex) else { continue }
                        let material = sources[sourceIndex].materials[materialIndex]
                        let pbr = material as? PBRMaterial
                        if isShadowPass && pbr?.effectiveAlphaMode == .blend { continue }
                        // Batches never mix vertex layouts: the descriptor is interned per call so the key stays cheap.
                        let descriptor = parts[partIndex].vertexDescriptor
                        var descriptorID = -1
                        if let last = descriptors.indices.last, descriptors[last] == descriptor {
                            descriptorID = last
                        } else if let found = descriptors.firstIndex(of: descriptor) {
                            descriptorID = found
                        } else {
                            descriptorID = descriptors.count
                            descriptors.append(descriptor)
                        }
                        let materialKey: MaterialKey
                        if isShadowPass {
                            // The parameter buffer must exist before it can be part of the key.
                            materials.write(material: material, descriptor: descriptor, device: device)
                            if let pbr, pbr.graphMaterial == nil || pbr.effectiveAlphaMode != .mask, let buffer = materials.buffer(for: material) {
                                materialKey = .shadow(ObjectIdentifier(buffer), pbr.baseColorTexture.map(ObjectIdentifier.init))
                            } else {
                                materialKey = .identity(material.rid)
                            }
                        } else {
                            materialKey = .identity(material.rid)
                        }
                        let decalReceiver = !isShadowPass && !sources[sourceIndex].decals.isEmpty
                            && sources[sourceIndex].decals[Decal3DPartKey(parts[partIndex])] != nil ? sources[sourceIndex].entity : nil
                        let batchKey = BatchKey(
                            vertex: ObjectIdentifier(parts[partIndex].vertexBuffer),
                            index: ObjectIdentifier(parts[partIndex].indexBuffer),
                            indexCount: parts[partIndex].indexCount,
                            material: materialKey,
                            descriptor: Int32(descriptorID),
                            skin: sources[sourceIndex].skinningBuffer.map(ObjectIdentifier.init),
                            morph: sources[sourceIndex].morphBuffers[Mesh3DRenderSource.morphKey(model: modelIndex, part: partIndex)].map(ObjectIdentifier.init),
                            decalReceiver: decalReceiver,
                            cast: sources[sourceIndex].castShadows,
                            receive: sources[sourceIndex].receiveShadows
                        )
                        let template: Int32
                        if let existing = templateIndex[batchKey] {
                            template = existing
                        } else {
                            template = Int32(templates.count)
                            templateIndex[batchKey] = template
                            let templateHash = UInt64(bitPattern: Int64(batchKey.hashValue))
                            templates.append(
                                Self.makeTemplate(
                                    material: material,
                                    descriptor: descriptor,
                                    shadowReceiver: batchKey.shadowReceiver,
                                    blended: pbr?.effectiveAlphaMode == .blend,
                                    shadowOnly: isShadowPass
                                )
                            )
                            templates[Int(template)].batchHash = templateHash
                            // Keep the material-specific templates and their original order. Only
                            // adjacent compatible templates can extend the same indexed draw.
                            if allowEmitters, let pbr, Self.canInstanceEmission(pbr),
                               sources[sourceIndex].drawPass is any Flat3DGeometryPass,
                               parts[partIndex].meshlets == nil, parts[partIndex].meshletLOD == nil,
                               batchKey.skin == nil, batchKey.morph == nil, batchKey.decalReceiver == nil {
                                var geometry = batchKey
                                geometry.material = .instanceEmission
                                emitters.append(Emitter(template: Int(template), geometry: geometry, material: pbr))
                            } else if !isShadowPass {
                                materials.write(material: material, descriptor: descriptor, device: device)
                            }
                        }
                        if templates[Int(template)].rank < 0 {
                            templates[Int(template)].rank = rankCount
                            rankCount += 1
                        }
                        entry.records.append(
                            Record(
                                source: Int32(sourceIndex),
                                instance: Int32(placement),
                                lod: Int32(lod),
                                model: Int32(modelIndex),
                                part: Int32(partIndex),
                                material: Int32(materialIndex),
                                template: template,
                                fade: fade
                            )
                        )
                        entry.count.triangles += parts[partIndex].indexCount / 3
                    }
                }
                let shared = sources[sourceIndex].instances == nil && sources[sourceIndex].alternatives.isEmpty
                    && sources[sourceIndex].morphBuffers.isEmpty && sources[sourceIndex].decals.isEmpty
                if count > 1 || shared {
                    let parts = PreparedParts(
                        lod: lod,
                        records: start..<entry.records.count,
                        triangles: entry.count.triangles - triangles,
                        lod0Triangles: entry.count.lod0Triangles - lod0Triangles
                    )
                    prototype = parts
                    if shared { adjacent = (sourceIndex, parts) }
                }
            }
        }
        Self.prepareEmitters(
            emitters,
            batches: templateIndex,
            descriptors: descriptors,
            templates: &templates,
            entry: &entry,
            materials: &materials,
            device: device
        )
        // Keep opaque buckets adjacent before packing: opaque batches first, each in the order it was first seen and
        // each keeping its records in submission order. BLEND remains one draw per instance and is depth-sorted by
        // Main3DRenderNode, preserving transparent compositing semantics. A counting placement does this in linear time.
        let bucketCount = rankCount * 2
        var offsets = [Int32](repeating: 0, count: bucketCount + 1)
        for record in entry.records {
            let template = templates[Int(record.template)]
            offsets[(template.blended ? rankCount : 0) + template.rank + 1] += 1
        }
        for bucket in 0..<bucketCount { offsets[bucket + 1] += offsets[bucket] }
        entry.order = [Int32](repeating: 0, count: entry.records.count)
        for (recordIndex, record) in entry.records.enumerated() {
            let template = templates[Int(record.template)]
            let bucket = (template.blended ? rankCount : 0) + template.rank
            entry.order[Int(offsets[bucket])] = Int32(recordIndex)
            offsets[bucket] += 1
        }
        var previousTemplate: Int32 = -1
        for orderIndex in entry.order {
            let record = entry.records[Int(orderIndex)]
            let sourceIndex = Int(record.source)
            let template = templates[Int(record.template)]
            let placement = Int(record.instance)
            let selectedMesh = record.lod == 0 ? sources[sourceIndex].mesh : sources[sourceIndex].alternatives[Int(record.lod) - 1]
            let instance = placement >= 0 ? sources[sourceIndex].instances?[placement] : nil
            let parent = sources[sourceIndex].transform
            let transform = instance.map { parent * $0.transform } ?? parent
            let tint = instance?.color ?? .one
            var shadowFlags = template.shadowFlags
            shadowFlags.w = 1 - record.fade
            // Positive Y belongs to atmospheres. Negative values carry an exact
            // joint base without exceeding WebGPU's 16 vertex-attribute limit.
            if sources[sourceIndex].skinningOffset > 0 { shadowFlags.y = -Float(sources[sourceIndex].skinningOffset) }
            if isShadowPass && !entry.isDynamic {
                // A skinned pose changes without any CPU-visible identity change, so such a face is never reusable.
                let part = selectedMesh.models[Int(record.model)].parts[Int(record.part)]
                if sources[sourceIndex].skinningBuffer != nil || !sources[sourceIndex].morphBuffers.isEmpty
                    || part.vertexBuffer.hasUntrackedShadowWrites || part.indexBuffer.hasUntrackedShadowWrites {
                    entry.isDynamic = true
                } else {
                    if let revision = part.vertexBuffer.shadowRasterRevision { entry.digest.combine(revision) }
                    if let revision = part.indexBuffer.shadowRasterRevision { entry.digest.combine(revision) }
                    entry.digest.combine(template.batchHash)
                    entry.digest.combine(transform)
                    entry.digest.combine(tint)
                    entry.digest.combine((sources[sourceIndex].materials[Int(record.material)] as? PBRMaterial)?.baseColorFactor ?? .one)
                    if let pbr = sources[sourceIndex].materials[Int(record.material)] as? PBRMaterial,
                        pbr.effectiveAlphaMode == .mask, let graph = pbr.graphMaterial {
                        entry.digest.combine(graph.valueRevision)
                    }
                    entry.digest.combine(shadowFlags.w)
                }
            }
            let instanceIndex = entry.buffers.append(
                Flat3DInstanceData(
                    modelMatrix: transform,
                    // Shadow batches can mix materials that only differ in colour, so that comes from the record itself.
                    color: (isShadowPass ? (sources[sourceIndex].materials[Int(record.material)] as? PBRMaterial)?.baseColorFactor ?? .one : template.color) * tint,
                    material: template.material,
                    textureFlags: template.textureFlags,
                    shadowFlags: shadowFlags,
                    previousModelMatrix: isShadowPass ? nil : Self.previousTransform(
                        parent: sources[sourceIndex].previousTransform,
                        instance: instance,
                        history: sources[sourceIndex].previousInstances,
                        placement: placement
                    )
                )
            )
            if !template.blended, previousTemplate == record.template || template.joinsPrevious,
               let last = entry.items.indices.last {
                let lower = entry.items[last].batchRange?.lowerBound ?? instanceIndex
                entry.items[last].batchRange = lower..<(instanceIndex + 1)
            } else {
                entry.items.append(
                    Opaque3DRenderItem(
                        entity: sources[sourceIndex].entity,
                        drawPass: sources[sourceIndex].drawPass,
                        sortKey: 0,
                        modelIndex: Int(record.model),
                        partIndex: Int(record.part),
                        mesh: selectedMesh,
                        material: sources[sourceIndex].materials[Int(record.material)],
                        worldTransform: transform,
                        castShadows: sources[sourceIndex].castShadows,
                        receiveShadows: sources[sourceIndex].receiveShadows,
                        batchRange: instanceIndex..<(instanceIndex + 1),
                        skinningBuffer: sources[sourceIndex].skinningBuffer,
                        morphBuffer: sources[sourceIndex].morphBuffers[Mesh3DRenderSource.morphKey(model: Int(record.model), part: Int(record.part))]
                    )
                )
                entry.items[entry.items.count - 1].forceVisible = sources[sourceIndex].forceVisible
                if !isShadowPass, !sources[sourceIndex].decals.isEmpty {
                    let part = selectedMesh.models[Int(record.model)].parts[Int(record.part)]
                    entry.items[entry.items.count - 1].decals = sources[sourceIndex].decals[Decal3DPartKey(part)]
                }
            }
            if pass < 0 && settings.gpuOcclusion, let item = entry.items.last, let range = item.batchRange {
                // Automatic LOD submits its own CPU-selected indices against the
                // compacted instance buffer. Always preserve its instance slot.
                let part = item.mesh.models[item.modelIndex].parts[item.partIndex]
                entry.candidates.append(
                    GPUVisibilityCandidate(
                        bounds: placement >= 0 ? MeshVisibility3DMath.transformed(selectedMesh.bounds, by: transform) : sources[sourceIndex].bounds,
                        draw: UInt32(entry.items.count - 1),
                        source: UInt32(instanceIndex),
                        destination: UInt32(range.lowerBound),
                        forceVisible: sources[sourceIndex].forceVisible || template.blended || item.decals != nil || part.meshletLOD?.automaticPixelError != nil
                    )
                )
            }
            previousTemplate = template.blended ? -1 : record.template
        }
        entry.buffers.write(to: device)
        entry.count.drawCalls = entry.items.count
        entries[key] = entry
    }

    /// Fingerprint of a prepared static layer. Its opaque draws write nearest depth, so their order and the
    /// GPU allocations used for material bindings can change without invalidating the cached shadow.
    func staticShadowContentDigest(view: Entity.ID, pass: Int, sources: [Mesh3DRenderSource]) -> UInt64? {
        guard let entry = entries[Key(view: view, pass: pass)], !entry.isDynamic else {
            return nil
        }
        var records: [UInt64] = []
        records.reserveCapacity(entry.records.count)
        for record in entry.records {
            let source = sources[Int(record.source)]
            let placement = Int(record.instance)
            let mesh = record.lod == 0 ? source.mesh : source.alternatives[Int(record.lod) - 1]
            let part = mesh.models[Int(record.model)].parts[Int(record.part)]
            let material = source.materials[Int(record.material)]
            let pbr = material as? PBRMaterial
            var item = FrameDigest3D()
            item.combine(UInt64(UInt(bitPattern: ObjectIdentifier(part.vertexBuffer))))
            item.combine(UInt64(UInt(bitPattern: ObjectIdentifier(part.indexBuffer))))
            item.combine(part.vertexBuffer.shadowRasterRevision ?? 0)
            item.combine(part.indexBuffer.shadowRasterRevision ?? 0)
            item.combine(UInt64(part.indexCount))
            item.combine(UInt64(bitPattern: Int64(part.vertexDescriptor.hashValue)))
            item.combine(UInt64(bitPattern: Int64(material.rid.hashValue)))
            item.combine(pbr?.uniformRevision ?? 0)
            item.combine(UInt64(pbr?.baseColorTexture.map { UInt(bitPattern: ObjectIdentifier($0)) } ?? 0))
            item.combine(pbr?.baseColorFactor ?? .one)
            item.combine(Self.transform(source, placement: placement))
            item.combine(placement >= 0 ? source.instances?[placement].color ?? .one : .one)
            item.combine(UInt64(source.receiveShadows ? 1 : 0))
            item.combine(record.fade)
            records.append(item.value)
        }
        records.sort()
        var content = FrameDigest3D()
        content.combine(UInt64(records.count))
        for record in records { content.combine(record) }
        return content.value
    }

    /// Fingerprint of everything a shadow pass would draw (batches, transforms, alpha inputs), or `nil` when the pass
    /// contains skinned meshes whose pose changes without any visible change here. Equal fingerprints mean an
    /// identical face. Meshes edited in place on Metal also contribute their geometry storage version.
    func shadowDigest(view: Entity.ID, pass: Int) -> UInt64? {
        guard let entry = entries[Key(view: view, pass: pass)], !entry.isDynamic else {
            return nil
        }
        var digest = entry.digest
        digest.combine(UInt64(entry.items.count))
        return digest.value
    }

    public func gpuCandidates(view: Entity.ID, pass: Int) -> [GPUVisibilityCandidate] { entries[Key(view: view, pass: pass)]?.candidates ?? [] }

    public func items(view: Entity.ID, pass: Int) -> [Opaque3DRenderItem] { entries[Key(view: view, pass: pass)]?.items ?? [] }

    /// A retained shadow list still needs this frame's material bindings.
    func refreshShadowMaterials(view: Entity.ID, pass: Int, device: RenderDevice, materials: inout PBR3DUniforms) -> Bool {
        guard let entry = entries[Key(view: view, pass: pass)] else {
            return false
        }
        entry.refreshMaterials(device: device, materials: &materials)
        return true
    }

    public func count(view: Entity.ID, pass: Int) -> Visibility3DCount { entries[Key(view: view, pass: pass)]?.count ?? Visibility3DCount() }
    public func buffers(view: Entity.ID, pass: Int) -> Active3DInstanceBuffers {
        var result = Active3DInstanceBuffers()
        if let entry = entries[Key(view: view, pass: pass)] {
            result.instances = entry.buffers.currentBuffer
            result.defaults = entry.buffers.defaultVertexBuffer
        }
        return result
    }

    // Keep IDs alive independently of camera visibility. Rebuild a membership set only when its
    // placement revision changes, so unchanged 100k-placement arrays are not scanned per camera/pass.
    mutating func reconcileHistory(sources: [Mesh3DRenderSource]) {
        var next: [SelectionSource: Membership] = [:]
        var changed = false
        for source in sources where !source.alternatives.isEmpty {
            let key = SelectionSource(entity: source.entity, instanced: source.instances != nil)
            if let previous = membership[key], !key.instanced || previous.revision == source.instanceRevision {
                next[key] = previous
            } else {
                next[key] = Membership(revision: source.instanceRevision, ids: source.instances.map { Set($0.lazy.map(\.id)) })
                changed = true
            }
        }
        changed = changed || next.count != membership.count
        membership = next
        guard changed else {
            return
        }
        historyReconciliationCount += 1
        for key in history.keys {
            let source = SelectionSource(entity: key.entity, instanced: key.instanced)
            if let current = membership[source] {
                if let ids = current.ids, !ids.contains(key.instance) { history.removeValue(forKey: key) }
            } else {
                history.removeValue(forKey: key)
            }
        }
    }

    private static func transform(_ source: borrowing Mesh3DRenderSource, placement: Int) -> Transform3D {
        guard placement >= 0, let instances = source.instances else {
            return source.transform
        }
        return source.transform * instances[placement].transform
    }

    private static func previousTransform(parent: Transform3D, instance: Mesh3DInstance?, history: [Mesh3DInstance]?, placement: Int) -> Transform3D {
        guard let instance else {
            return parent
        }
        if let history, history.indices.contains(placement), history[placement].id == instance.id {
            return parent * history[placement].transform
        }
        return parent * instance.transform
    }

    private static func makeTemplate(material: Material, descriptor: VertexDescriptor, shadowReceiver: Float, blended: Bool, shadowOnly: Bool) -> BatchTemplate {
        let pbr = material as? PBRMaterial
        if shadowOnly {
            // The shadow vertex shader only reads transform, alpha and fade.
            return BatchTemplate(color: pbr?.baseColorFactor ?? .one, material: .zero, textureFlags: .zero, shadowFlags: .zero, blended: false, rank: -1)
        }
        let atmosphere = material as? AtmosphereMaterial
        func hasUV(_ slot: Int) -> Bool {
            let set = pbr?.textureCoordinates.indices.contains(slot) == true ? pbr?.textureCoordinates[slot] ?? 0 : 0
            return descriptor.attributes.containsAttribute(by: set == 1 ? MeshDescriptor.textureCoordinates1.id.name : MeshDescriptor.textureCoordinates.id.name)
        }
        return BatchTemplate(
            color: pbr?.baseColorFactor ?? .one,
            material: [pbr?.roughnessFactor ?? 1, pbr?.metallicFactor ?? 0, pbr?.emissiveStrength ?? 0, pbr?.emissiveLightThreshold ?? -1],
            textureFlags: [
                hasUV(0) && pbr?.baseColorTexture != nil ? 1 : 0,
                hasUV(1) && pbr?.metallicRoughnessTexture != nil ? 1 : 0,
                hasUV(2) && pbr?.normalTexture != nil ? 1 : 0,
                descriptor.attributes.containsAttribute(by: MeshDescriptor.tangents.id.name) ? 1 : 0,
            ],
            shadowFlags: [shadowReceiver, atmosphere?.fresnelPower ?? 0, atmosphere?.atmosphereIntensity ?? 0, 0],
            blended: blended,
            rank: -1
        )
    }
}
