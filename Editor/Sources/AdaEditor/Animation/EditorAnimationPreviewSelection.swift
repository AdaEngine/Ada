@_spi(AdaEngine) import AdaEngine
import Math

extension EditorModelAssetPreviewModel {
    var staticModelHierarchy: StaticHierarchy? {
        guard let asset, asset.animationRig == nil else {
            return nil
        }
        let id = ObjectIdentifier(asset)
        if let cached = staticHierarchyCache, cached.assetID == id {
            return cached
        }
        var parents = [Int?](repeating: nil, count: asset.nodes.count)
        for (index, node) in asset.nodes.enumerated() {
            for child in node.children where parents.indices.contains(child) { parents[child] = index }
        }
        let nodes = asset.nodes.enumerated().map { index, node in
            SkeletalRig.Node(parentIndex: parents[index], restPose: nil, restMatrix: node.transform, name: node.name)
        }
        guard let rig = try? SkeletalRig(nodes: nodes) else {
            return nil
        }
        let binding = AnimationRigBinding(rig: rig, sourceAsset: "")
        var transforms = [Transform3D](repeating: .identity, count: rig.nodes.count)
        for index in rig.evaluationOrder {
            let node = rig.nodes[index]
            transforms[index] = (node.parentIndex.map { transforms[$0] } ?? .identity) * node.restMatrix
        }
        let hierarchy = StaticHierarchy(assetID: id, nodes: binding.nodes, transforms: transforms)
        staticHierarchyCache = hierarchy
        return hierarchy
    }

    func handleBoneSelection(_ input: any InputEvent, camera: EditorModelPreviewCamera) {
        guard let event = input as? MouseEvent, event.button == .left else {
            return
        }
        switch event.phase {
        case .began: bonePress = event.mousePosition; boneMoved = false
        case .changed:
            if let origin = bonePress, (event.mousePosition - origin).squaredLength > 16 { boneMoved = true }
        case .cancelled: bonePress = nil
        case .ended:
            defer { bonePress = nil }
            guard bonePress != nil, !boneMoved, showsBones,
                let asset, let player = capturedAnimationPlayer()
            else { return }
            var closest: (Int, Float)?
            let joints = Set(asset.skins.flatMap(\.joints))
            for joint in joints where player.globalTransforms.indices.contains(joint) {
                let position = (normalizationTransform.matrix * player.globalTransforms[joint] * Vector4(0, 0, 0, 1)).xyz
                guard let screen = camera.project(position) else { continue }
                let distance = (screen - Vector2(event.mousePosition.x, event.mousePosition.y)).squaredLength
                if distance < 100, distance < (closest?.1 ?? Float.greatestFiniteMagnitude) { closest = (joint, distance) }
            }
            if let closest {
                onSelectBone?(closest.0, event.modifierKeys.contains(.main) || event.modifierKeys.contains(.control) || event.modifierKeys.contains(.shift))
            }
        }
    }

    func selectedWorldPoints() -> [Vector3] {
        let transforms = capturedAnimationPlayer()?.globalTransforms ?? staticModelHierarchy?.transforms ?? []
        let normalization = normalizationTransform.matrix
        return selectedNodeIndices.sorted().compactMap { index in
            guard transforms.indices.contains(index) else {
                return nil
            }
            return (normalization * transforms[index] * Vector4(0, 0, 0, 1)).xyz
        }
    }
}
