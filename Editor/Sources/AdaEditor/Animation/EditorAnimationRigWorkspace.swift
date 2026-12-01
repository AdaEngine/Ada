import AdaEngine
import Foundation
import Math

struct EditorRigUnkeyedPose {
    let id: String
    let target: AnimationRigGraph.Target
    let clip: String
    let libraryRevision: String
    let rigRevision: String
    let time: Double
    let channels: Set<AnimationRigControlTrack.Channel>
}

struct EditorRigControlDrag {
    let id: String
    let planePoint: Vector3
    let grabOffset: Vector3
    let startX: Float
    let rotationAxis: Vector3?
    let start: AnimationRigGraph.Target
    let rigRevision: String
    let libraryRevision: String?
    var move: EditorTransformGizmo.Drag?
    var target: AnimationRigGraph.Target
}

extension EditorAnimationAssetWorkspace {
    var canShowRigMoveGizmo: Bool {
        guard mode == .rig || mode == .rigKeys, !rotatesRigControls, rigDocument != nil,
              let selectedRigControl else { return false }
        return rigSceneMarkers[selectedRigControl] == nil
    }

    var selectedRigTarget: AnimationRigGraph.Target? {
        guard let selectedRigControl else {
            return nil
        }
        if let rigUnkeyed, rigUnkeyed.id == selectedRigControl {
            return rigUnkeyed.target
        }
        return preview.capturedAnimationPlayer()?.rigControlTarget(selectedRigControl)
            ?? rigDocument?.value.controls.first(where: { $0.id == selectedRigControl })?.target
    }

    func openRig() throws {
        guard let service else { throw rigFailure("Open a project to edit animations") }
        try attachRig(service.openRig(rigPath))
    }

    func createRig() throws {
        guard let service, let binding = sourceLibrary?.binding else { throw rigFailure("Open a skinned model first.") }
        try attachRig(service.createRig(rigPath, binding: binding))
    }

    private func attachRig(_ document: EditorAnimationRigDocument) throws {
        try requireNoUnkeyedPose()
        if let rig = preview.asset?.animationRig, !document.value.binding.isCompatible(with: rig) { throw AnimationRigGraphError.incompatibleRig }
        rigDocument = document
        rigSceneMarkers = [:]
        discardRigWires()
        selectedRigControl = document.value.controls.first?.id
        mode = .rig
        timeline.inspectorMode = "rig"
        refreshRig()
        revealInspector?()
    }

    func refreshRig() {
        if rigDocument?.isDiscarded == true {
            rigDocument = nil
            selectedRigControl = nil
        }
        guard preview.asset != nil else {
            return
        }
        do {
            try preview.installRigGraph(rigDocument?.value)
            if let draft = rigUnkeyed, rigDocument?.value.controls.contains(where: { $0.id == draft.id }) == true {
                try preview.setRigPreviewControl(draft.id, target: draft.target)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func updateRig(_ update: (inout AnimationRigGraph) -> Void) throws {
        try requireNoUnkeyedPose()
        guard let document = rigDocument else { throw rigFailure("Open a rig first.") }
        var candidate = document.value
        update(&candidate)
        try document.commit(candidate, expectedRevision: document.revision)
        refreshRig()
    }

    func previewRigFields(_ update: ((inout AnimationRigGraph) -> Void)?) throws {
        guard let update else {
            refreshRig()
            return
        }
        try requireNoUnkeyedPose()
        guard let document = rigDocument else { throw rigFailure("Open a rig first.") }
        var candidate = document.value
        update(&candidate)
        if preview.asset != nil { try preview.installRigGraph(candidate) } else { try candidate.validate() }
    }

    func previewRigTarget(_ target: AnimationRigGraph.Target?, id: String) throws {
        if let target {
            guard selectedRigControl == id, rigSceneMarkers[id] == nil else {
                return
            }
            try preview.setRigPreviewControl(id, target: target)
        } else {
            try preview.setRigPreviewControl(id, target: rigUnkeyed?.id == id ? rigUnkeyed?.target : nil)
        }
    }

    func editRigWires(_ wires: [AnimationRigGraph.Wire]) {
        guard let document = rigDocument else {
            return
        }
        if let base = rigWireBase, base != document.value.wires {
            rigGraphError = L10n.tr("Rig connections changed in another workspace. Revert this draft before reconnecting.")
            return
        }
        let base = document.value.wires
        do {
            try updateRig { $0.wires = wires }
            discardRigWires()
        } catch {
            rigWireDraft = wires
            rigWireBase = base
            rigGraphError = error.localizedDescription
        }
    }

    func discardRigWires() {
        rigWireDraft = nil
        rigWireBase = nil
        rigGraphError = ""
    }

    var canSaveRig: Bool {
        guard let document = rigDocument, rigWireDraft == nil else {
            return false
        }
        return workbench?.animationWorkspaces.values.contains { $0.rigDocument === document && $0.rigWireDraft != nil } != true
    }

    func addRigControl() throws {
        guard let graph = rigDocument?.value, let player = preview.capturedAnimationPlayer() else { throw rigFailure("Open a skinned model first.") }
        let selected = graph.binding.nodes.firstIndex { timeline.selectedNodes.contains($0.id) && $0.restTranslation != nil }
        let target = selected.flatMap { AnimationRigGraph.Target(matrix: player.globalTransforms[$0]) } ?? .init()
        let name = selected.map { graph.binding.nodes[$0].name ?? graph.binding.nodes[$0].id } ?? L10n.tr("New Rig Control")
        let control = AnimationRigGraph.Control(name: name, target: target)
        try updateRig { $0.controls.append(control) }
        selectedRigControl = control.id
        timeline.inspectorMode = "rig"
        revealInspector?()
    }

    func removeRigControl(_ id: String) throws {
        try requireNoUnkeyedPose()
        guard library?.library.clips.contains(where: { $0.rigTracks?.contains(where: { $0.controlID == id }) == true }) != true else {
            throw rigFailure("Remove this control's keyframes before deleting it.")
        }
        try updateRig { graph in
            graph.controls.removeAll { $0.id == id }
            graph.solver.effectors.removeAll { $0.control == id }
        }
        selectedRigControl = rigDocument?.value.controls.first?.id
    }

    func commitRigTarget(_ target: AnimationRigGraph.Target, id: String, channel: AnimationRigControlTrack.Channel) throws {
        guard mode == .rig || mode == .rigKeys else { throw rigFailure("Open Rig Graph or Rig Keys to edit controls.") }
        guard rigSceneMarkers[id] == nil else { throw rigFailure("Clear the scene marker or edit it in the scene.") }
        if mode == .rigKeys {
            guard rigUnkeyed == nil || rigUnkeyed?.id == id else { throw rigFailure("Insert or discard the unkeyed pose first.") }
            guard let library, let clip = timeline.clip, let rigDocument else { throw rigFailure("Open an editable clip to key a rig control.") }
            let draft = EditorRigUnkeyedPose(
                id: id,
                target: target,
                clip: clip.id,
                libraryRevision: rigUnkeyed?.libraryRevision ?? library.revision,
                rigRevision: rigUnkeyed?.rigRevision ?? rigDocument.revision,
                time: rigUnkeyed?.time ?? timeline.time,
                channels: (rigUnkeyed?.channels ?? []).union([channel])
            )
            try checkRigKeyDraft(draft)
            if timeline.autoKey {
                try insertRigKey(draft)
            } else {
                try preview.setRigPreviewControl(id, target: target)
                rigUnkeyed = draft
            }
        } else {
            try updateRig { graph in if let control = graph.controls.firstIndex(where: { $0.id == id }) { graph.controls[control].target = target } }
        }
    }

    func insertSelectedRigKey(channel: AnimationRigControlTrack.Channel? = nil) throws {
        if let draft = rigUnkeyed {
            try insertRigKey(draft)
            return
        }
        guard let id = selectedRigControl, let target = selectedRigTarget, let clip = timeline.clip, let library, let rigDocument else {
            throw rigFailure("Open an editable clip to key a rig control.")
        }
        try insertRigKey(.init(
            id: id,
            target: target,
            clip: clip.id,
            libraryRevision: library.revision,
            rigRevision: rigDocument.revision,
            time: timeline.time,
            channels: channel.map { [$0] } ?? [.position, .rotation]
        ))
    }

    func revertRigKeyDraft() {
        if let draft = rigUnkeyed { try? preview.setRigPreviewControl(draft.id, target: nil) }
        rigUnkeyed = nil
        refreshLibrary()
    }

    private func checkRigKeyDraft(_ draft: EditorRigUnkeyedPose) throws {
        guard rigDocument?.revision == draft.rigRevision, library?.revision == draft.libraryRevision,
              timeline.clip?.id == draft.clip, abs(timeline.time - draft.time) < 1e-7 else {
            throw rigFailure("The rig, clip, or playhead changed. Revert the unkeyed rig pose.")
        }
    }

    private func insertRigKey(_ draft: EditorRigUnkeyedPose) throws {
        try checkRigKeyDraft(draft)
        guard let graph = rigDocument?.value, let clip = timeline.clip else { throw rigFailure("Open an editable clip to key a rig control.") }
        let tracks = clip.rigTracksByKeying(rigID: graph.id, controlID: draft.id, target: draft.target, at: draft.time, channels: draft.channels)
        try timeline.apply([.init(kind: .setRigTracks, clipID: clip.id, rigTracks: tracks)], revision: draft.libraryRevision)
        rigUnkeyed = nil
        refreshLibrary()
        try preview.setRigPreviewControl(draft.id, target: nil)
    }

    func cancelRigDrag() {
        guard let drag = rigDrag else {
            return
        }
        rigDrag = nil
        preview.rigMoveHighlight = nil
        try? preview.setRigPreviewControl(drag.id, target: rigUnkeyed?.id == drag.id ? rigUnkeyed?.target : nil)
    }

    func handleRigInput(_ input: any InputEvent, camera: EditorModelPreviewCamera) -> Bool {
        if let key = input as? KeyEvent, key.keyCode == .escape, rigDrag != nil {
            cancelRigDrag()
            return true
        }
        guard let mouse = input as? MouseEvent, mouse.button == .left else {
            return false
        }
        if mouse.phase == .began {
            guard mode == .rig || mode == .rigKeys, preview.showsRigControls, let document = rigDocument,
                  let player = preview.capturedAnimationPlayer(), !timeline.hasUnkeyedPose,
                rigUnkeyed == nil
            else { return false }
            let matrix = preview.normalizationTransform.matrix
            let point = Vector2(mouse.mousePosition.x, mouse.mousePosition.y)
            var best: (String, AnimationRigGraph.Target, Vector3, Float)?
            var move: EditorTransformGizmo.Drag?
            if canShowRigMoveGizmo, let frame = preview.rigMoveGizmo, frame.controlID == selectedRigControl,
               let handle = frame.geometry.hitTest(point), let target = player.rigControlTarget(frame.controlID) {
                best = (frame.controlID, target, frame.geometry.origin, 0)
                move = .init(gizmo: frame.geometry, handle: handle, start: point, transform: Transform(position: target.position))
            } else {
                for control in document.value.controls {
                    guard let target = player.rigControlTarget(control.id) else { continue }
                    let world = (matrix * Vector4(target.position, 1)).xyz
                    guard let screen = camera.project(world) else { continue }
                    let distance = (screen - point).squaredLength
                    let edge = camera.project(world + Vector3(0.11, 0, 0))
                    let radius = max(196, edge.map { ($0 - screen).squaredLength } ?? 0)
                    if distance <= radius, distance < (best?.3 ?? .infinity) { best = (control.id, target, world, distance) }
                }
            }
            guard let (id, target, world, _) = best else {
                return false
            }
            selectedRigControl = id
            timeline.inspectorMode = "rig"
            if rigSceneMarkers[id] != nil {
                self.error = L10n.tr("Clear the scene marker or edit it in the scene.")
                return true
            }
            let offset = camera.unproject(mouse.mousePosition, atDepthOf: world).map { world - $0 } ?? .zero
            let rotationAxis = rotatesRigControls ? (matrix.inverse * Vector4(camera.cameraTransform().matrix.z.xyz, 0)).xyz.normalized : nil
            if mode == .rigKeys {
                timeline.seek(timeline.time)
            } else {
                preview.playsAnimation = false
            }
            preview.rigMoveHighlight = move?.handle
            rigDrag = .init(
                id: id,
                planePoint: world,
                grabOffset: offset,
                startX: point.x,
                rotationAxis: rotationAxis,
                start: target,
                rigRevision: document.revision,
                libraryRevision: library?.revision,
                move: move,
                target: target
            )
            return true
        }
        guard var drag = rigDrag else {
            return false
        }
        if mouse.phase == .cancelled {
            cancelRigDrag()
            return true
        }
        do {
            guard rigDocument?.revision == drag.rigRevision, library?.revision == drag.libraryRevision else {
                throw rigFailure("Rig changed during the drag.")
            }
            if let axis = drag.rotationAxis {
                let angle = (mouse.mousePosition.x - drag.startX) * 0.014
                drag.target.rotation = (Transform3D(quat: .init(axis: axis, angle: angle)) * Transform3D(quat: drag.start.rotation)).rotation.normalized
            } else if let moved = drag.move?.updated(at: Vector2(mouse.mousePosition.x, mouse.mousePosition.y)) {
                drag.target.position = moved.position
            } else if let world = camera.unproject(mouse.mousePosition, atDepthOf: drag.planePoint) {
                drag.target.position = (preview.normalizationTransform.matrix.inverse * Vector4(world + drag.grabOffset, 1)).xyz
            }
            if drag.target != rigDrag?.target {
                try preview.setRigPreviewControl(drag.id, target: drag.target)
                rigDrag = drag
            }
            if mouse.phase == .ended {
                cancelRigDrag()
                if (drag.target.position - drag.start.position).squaredLength > 1e-8 || drag.target.rotation.angle(to: drag.start.rotation) > 0.001 {
                    try commitRigTarget(drag.target, id: drag.id, channel: drag.rotationAxis == nil ? .position : .rotation)
                }
            }
        } catch {
            cancelRigDrag()
            self.error = error.localizedDescription
        }
        return true
    }

    private func rigFailure(_ message: String) -> AnimationAuthoringError { .init(.conflict, itemID: rigPath, message: L10n.tr(message)) }
}
