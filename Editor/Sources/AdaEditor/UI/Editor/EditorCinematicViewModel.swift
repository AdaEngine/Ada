@_spi(AdaEngine) import AdaEngine
import Foundation
import Math
import Observation

@MainActor
@Observable
final class EditorCinematicViewModel {
    struct Preview: Equatable {
        var documentID: String
        var sequence: EditorCinematicSequence
        var time: Double
        var playbackID: UUID?
        var ended = false
    }

    var isOpen = false
    var visibleDuration: Double?
    var origin = 0.0

    func window(_ duration: Double) -> ClosedRange<Double> {
        let span = min(duration, max(0.1, visibleDuration ?? duration))
        let start = min(max(0, origin), duration - span)
        return start...(start + span)
    }

    func zoom(_ factor: Double, duration: Double) {
        let span = min(duration, max(0.1, (visibleDuration ?? duration) * factor))
        visibleDuration = span < duration ? span : nil
        origin = min(max(0, time - span / 2), duration - span)
    }

    func reveal(_ position: Double, duration: Double) {
        if !window(duration).contains(position) { origin = max(0, position - (visibleDuration ?? duration) / 2) }
    }

    var sequenceID: String?
    var selectedKey: String?
    var preset: EditorMovieProfiles.Preset = .final
    var time: Double = 0
    var message: String?
    private(set) var preview: Preview?
    private(set) var isPlaying = false
    @ObservationIgnored private var task: Task<Void, Never>?

    func scrub(documentID: String, sequence: EditorCinematicSequence, time: Double) {
        stop()
        self.time = min(max(0, time), sequence.duration)
        reveal(self.time, duration: sequence.duration)
        preview = Preview(documentID: documentID, sequence: sequence, time: self.time)
    }

    func play(documentID: String, sequence: EditorCinematicSequence) {
        stop()
        let playbackID = UUID()
        isPlaying = true
        let offset = time >= sequence.duration ? 0 : time
        time = offset
        reveal(time, duration: sequence.duration)
        preview = Preview(documentID: documentID, sequence: sequence, time: offset, playbackID: playbackID)
        task = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard let self, self.preview?.playbackID == playbackID else {
                    return
                }
                let elapsed = start.duration(to: clock.now).components
                let seconds = min(sequence.duration, offset + Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
                time = seconds
                reveal(time, duration: sequence.duration)
                preview?.time = seconds
                if seconds == sequence.duration {
                    preview?.ended = true
                    isPlaying = false
                    task = nil
                    return
                }
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isPlaying = false
        preview = nil
    }
}

extension EnvironmentValues {
    @Entry var sceneAuthor: EditorViewModel?
    @Entry var cinematicPreview: EditorCinematicViewModel?
}

extension EditorViewModel {
    var cinematics: [EditorCinematicSequence] { workbench.activeSceneDocument?.sceneModel?.cinematics ?? [] }

    var activeCinematic: EditorCinematicSequence? {
        cinematics.first { $0.id == cinematic.sequenceID } ?? cinematics.first
    }

    var cinematicProfiles: EditorMovieProfiles {
        guard let projectURL, let project = try? ProjectSystem.loadProject(at: projectURL) else {
            return EditorMovieProfiles()
        }
        return EditorMovieProfiles.resolve(project, at: projectURL)
    }

    func openCinematicPanel() {
        guard let animator = toolStrip.leftBottomTools.first(where: { $0.identifier == "animator" }) else {
            return
        }
        if inspectorSidebar.numericViewport?.terrainEditing.isEnabled == true { inspectorSidebar.numericViewport?.setTerrainEditing(false) }
        toolStrip.selectLeftBottomTool(animator)
        showBottomPanel = true
        cinematic.isOpen = true
    }

    func saveCinematic(_ sequence: EditorCinematicSequence, into document: EditorSceneDocument, revision: String) throws -> EditorSceneDocument {
        guard let live = workbench.sceneDocument(id: document.id), !live.isLoading, !live.isReadOnly,
              var model = live.sceneModel else { throw EditorCinematicSequence.Failure.unavailable }
        guard EditorAgentSceneToolService.revision(for: live.content) == revision else { throw EditorCinematicSequence.Failure.staleRevision }
        try sequence.validate(in: model)
        var sequences = model.cinematics ?? []
        if let index = sequences.firstIndex(where: { $0.id == sequence.id }) { sequences[index] = sequence } else { sequences.append(sequence) }
        let previous = model
        model.cinematics = sequences
        var result = live
        result.content = try model.encodedYAML(updatingEntitiesFrom: previous, in: live.content)
        result.sceneModel = model
        result.isDirty = result.content != result.lastSavedContent
        result.statusMessage = L10n.tr("Sequence updated")
        result.errorMessage = nil
        workbench.replaceSceneDocument(result)
        return result
    }

    func editCinematic(_ update: (inout EditorCinematicSequence, EditorSceneModel) throws -> Void) {
        do {
            guard let document = workbench.activeSceneDocument, let model = document.sceneModel else {
                throw EditorCinematicSequence.Failure.unavailable
            }
            var sequence = activeCinematic ?? EditorCinematicSequence(name: L10n.tr("New Sequence"))
            try update(&sequence, model)
            _ = try saveCinematic(sequence, into: document, revision: EditorAgentSceneToolService.revision(for: document.content))
            cinematic.sequenceID = sequence.id
            cinematic.message = nil
            if cinematic.preview != nil { cinematic.scrub(documentID: document.id, sequence: sequence, time: cinematic.time) }
        } catch { cinematic.message = L10n.tr(error.localizedDescription) }
    }

    func insertCinematicPose() { captureCamera(fromView: false) }

    func captureCamera(fromView: Bool) {
        editCinematic { sequence, model in
            let entity = try selectedCinematicEntity(in: model, component: EditorBuiltInComponentType.camera)
            let payload = entity.components[EditorBuiltInComponentType.transform] ?? [:]
            let p = payload["position"]?.array.compactMap(\.doubleValue) ?? []
            let q = payload["rotation"]?.array.compactMap(\.doubleValue) ?? []
            var position = p.count == 3 ? Vector3(Float(p[0]), Float(p[1]), Float(p[2])) : .zero
            var rotation = q.count == 4 ? Quat(x: Float(q[0]), y: Float(q[1]), z: Float(q[2]), w: Float(q[3])) : .identity
            let camera = entity.components[EditorBuiltInComponentType.camera]
            var fov = camera?["projection"]?.stringValue == "perspective" ? PerspectiveProjection().fieldOfView.degrees : nil
            if fromView {
                guard let viewport = inspectorSidebar.numericViewport, cinematic.preview == nil else {
                    throw EditorCinematicSequence.Failure.unavailable
                }
                let view = Transform3D(columns: [
                    Vector4(viewport.right3D, 0), Vector4(viewport.up3D, 0),
                    Vector4(viewport.front3D, 0), Vector4(viewport.threeDPosition, 1)
                ])
                let frame = try sequence.referenceFrame(for: entity.id, parent: entity.parent) {
                    viewport.authoredMatrix(for: $0, at: cinematic.time)
                }
                let local = Transform(matrix: frame.inverse * view)
                position = local.position
                rotation = local.rotation
                fov = 62
            }
            let index = sequence.poses.firstIndex { $0.camera == entity.id && $0.time == cinematic.time }
            let pose = EditorCinematicSequence.Pose(
                id: index.map { sequence.poses[$0].id } ?? UUID().uuidString,
                camera: entity.id,
                time: cinematic.time,
                position: position,
                rotation: rotation,
                fieldOfView: fov,
                interpolation: index.flatMap { sequence.poses[$0].interpolation }
            )
            if let index { sequence.poses[index] = pose } else { sequence.poses.append(pose) }
            cinematic.selectedKey = pose.id
        }
    }

    func stepFrame(_ direction: Int) {
        guard let document = workbench.activeSceneDocument, let sequence = activeCinematic else {
            return
        }
        cinematic.scrub(documentID: document.id, sequence: sequence, time: ((cinematic.time * 30).rounded() + Double(direction)) / 30)
    }

    func openCameraTrack(_ id: String) {
        openCinematicPanel()
        cinematic.stop()
        if let document = workbench.activeSceneDocument, let sequence = activeCinematic,
           let clip = sequence.poses.filter({ $0.camera == id }).min(by: { $0.time < $1.time }) {
            let end = sequence.poses.filter { $0.camera == id }.map(\.time).max() ?? clip.time
            let length = max(1, end - clip.time)
            cinematic.visibleDuration = min(sequence.duration, length * 5 / 3)
            cinematic.origin = max(0, clip.time - length / 3)
            cinematic.selectedKey = clip.id
            cinematic.scrub(documentID: document.id, sequence: sequence, time: clip.time)
        } else {
            cinematic.selectedKey = nil
            cinematic.visibleDuration = nil
            cinematic.origin = 0
        }
    }

    func keyEmitter(_ id: String) {
        openCinematicPanel()
        editCinematic { sequence, model in
            guard let payload = model.entities.first(where: { $0.id == id })?.components[String(reflecting: ParticleEmitter3D.self)] else {
                throw EditorCinematicSequence.Failure.missingBinding(id)
            }
            var keys = sequence.emissions ?? []
            let index = keys.firstIndex { $0.entity == id && $0.time == cinematic.time }
            let key = SceneEmissionKey(
                id: index.map { keys[$0].id } ?? UUID().uuidString,
                entity: id,
                time: cinematic.time,
                rate: Float(payload["emissionRate"]?.doubleValue ?? 24),
                size: Float(payload["initialSize"]?.doubleValue ?? 0.35),
                burst: index.map { keys[$0].burst } ?? 0
            )
            if let index { keys[index] = key } else { keys.append(key) }
            sequence.emissions = keys
            cinematic.selectedKey = key.id
        }
    }

    func emitterAction(_ action: String, id: String) {
        do {
            guard var live = workbench.activeSceneDocument, !live.isLoading, !live.isReadOnly, var model = live.sceneModel,
                  let index = model.entities.firstIndex(where: { $0.id == id }) else { throw EditorCinematicSequence.Failure.unavailable }
            let type = String(reflecting: ParticleEmitter3D.self)
            guard var payload = model.entities[index].components[type] else { throw EditorCinematicSequence.Failure.missingBinding(id) }
            let previous = model
            switch action {
            case "Pause":
                payload["isPaused"] = .bool(!(payload["isPaused"]?.boolValue ?? false))
            case "Restart":
                payload["restartCount"] = .int((Int(exactly: payload["restartCount"]?.doubleValue ?? 0) ?? 0) &+ 1)
                payload["isPaused"] = .bool(false)
                payload["isEmitting"] = .bool(true)
            default:
                let rain = action == "Rain", dust = action == "Dust"
                payload["particleStyle"] = .int(rain ? 1 : 0)
                payload["maxParticles"] = .int(rain ? 4096 : 512)
                payload["emissionRate"] = .double(rain ? 900 : dust ? 32 : 180)
                payload["lifetime"] = .double(rain ? 1.4 : dust ? 2 : 0.75)
                payload["lifetimeVariation"] = .double(0.15)
                payload["initialSize"] = .double(rain ? 0.32 : dust ? 0.22 : 0.05)
                payload["expansionRate"] = .double(dust ? 0.36 : 0)
                payload["spawnBoxHalfExtents"] = .array(rain ? [.double(8), .double(0.2), .double(8)] : [.double(0), .double(0), .double(0)])
                payload["initialVelocity"] = .array([.double(0), .double(rain ? -14 : dust ? 0.7 : 3.5), .double(0)])
                payload["acceleration"] = .array([.double(0), .double(dust ? 0.2 : -9.81), .double(0)])
                payload["color"] = .array(dust ? [.double(0.51), .double(0.32), .double(0.17)] : [.double(0.75), .double(0.85), .double(1)])
            }
            model.entities[index].components[type] = payload
            live.content = try model.encodedYAML(updatingEntitiesFrom: previous, in: live.content)
            live.sceneModel = model
            live.isDirty = live.content != live.lastSavedContent
            workbench.replaceSceneDocument(live)
        } catch { cinematic.message = L10n.tr(error.localizedDescription) }
    }

    func cameraKeys(in sequence: EditorCinematicSequence) -> [EditorCinematicSequence.Pose] {
        sequence.trackPoses(in: workbench.activeSceneDocument?.sceneModel)
    }

    func selectAdjacentPose(_ direction: Int) {
        guard let document = workbench.activeSceneDocument, let sequence = activeCinematic else {
            return
        }
        let keys = cameraKeys(in: sequence)
        let key = direction < 0 ? keys.last(where: { $0.time < cinematic.time }) : keys.first(where: { $0.time > cinematic.time })
        guard let key else {
            return
        }
        cinematic.selectedKey = key.id
        cinematic.scrub(documentID: document.id, sequence: sequence, time: key.time)
    }

    func insertCinematicCut() {
        editCinematic { sequence, model in
            let entity = try selectedCinematicEntity(in: model, component: EditorBuiltInComponentType.camera)
            let index = sequence.cuts.firstIndex { $0.time == cinematic.time }
            let cut = EditorCinematicSequence.Cut(id: index.map { sequence.cuts[$0].id } ?? UUID().uuidString, camera: entity.id, time: cinematic.time)
            if let index { sequence.cuts[index] = cut } else { sequence.cuts.append(cut) }
            cinematic.selectedKey = cut.id
        }
    }

    func insertCinematicCue(_ kind: EditorCinematicSequence.Cue.Kind, clip: String? = nil) {
        editCinematic { sequence, model in
            let entity = try selectedCinematicEntity(in: model, component: kind == .sound ? EditorBuiltInComponentType.audioSource : nil)
            let cue = EditorCinematicSequence.Cue(kind: kind, entity: entity.id, time: cinematic.time, clip: clip)
            sequence.cues.append(cue)
            cinematic.selectedKey = cue.id
        }
    }

    private func selectedCinematicEntity(in model: EditorSceneModel, component: String?) throws -> EditorSceneEntity {
        guard let id = model.editor?.selectedEntity, let entity = model.entities.first(where: { $0.id == id }),
              component.map({ entity.components[$0] != nil }) ?? true else { throw EditorCinematicSequence.Failure.missingBinding("selection") }
        return entity
    }
}

extension EditorSceneViewportModel {
    func authoredMatrix(for id: String, at time: Double) -> Transform3D? {
        timelineSource?.referenceMatrix(for: id, at: time) ?? previewMatrix(for: id)
    }

    func updateCinematicPreview(_ preview: EditorCinematicViewModel.Preview?, assets: URL?) throws {
        if preview == nil, cinematicShot != nil || previewedEmission, cinematicPlaybackID == nil {
            _ = reloadSceneRuntimeIfReady()
        }
        // The SceneView frame callback can outlive the environment used to build its view.
        timelineSample = preview.map { ($0.time, $0.sequence.id) }
        timelineSource?.setPreviewTime(timelineSample?.time, sequenceID: timelineSample?.sequence)
        previewedEmission = preview?.sequence.emissions?.isEmpty == false
        if cinematicPlaybackID != preview?.playbackID {
            for player in cinematicSound.values { player.stop() }
            cinematicSound.removeAll()
            if cinematicPlaybackID != nil { _ = reloadSceneRuntimeIfReady() }
            cinematicPlaybackID = preview?.playbackID
            cinematicCueTime = nil
        }
        let defaultCamera = sceneModel.flatMap(EditorCinematicSequence.defaultCamera(in:))
        cinematicShot = preview.flatMap { $0.sequence.sample(at: $0.time, fallbackCamera: defaultCamera) }
        shotFrame = nil
        if let shot = cinematicShot, let sequence = preview?.sequence, sequence.follows?[shot.camera] != nil {
            shotFrame = try sequence.referenceFrame(for: shot.camera, parent: nil) { authoredMatrix(for: $0, at: preview?.time ?? 0) }
        }
        applyCamera()
        if let preview, let world {
            preview.sequence.applyEmissions(at: preview.time, after: preview.playbackID == nil ? nil : cinematicCueTime ?? -.infinity) {
                entitiesByEditorID[$0].flatMap(world.getEntityByID)
            }
        }
        guard let preview, preview.playbackID != nil, let world else {
            return
        }
        let cues = preview.sequence.cues(after: cinematicCueTime, through: preview.time)
        cinematicCueTime = preview.time
        for cue in cues {
            guard let id = entitiesByEditorID[cue.entity], let entity = world.getEntityByID(id) else { continue }
            if cue.kind == .sound {
                guard let assets, let sound = entity.components[AudioSource.self], sound.source.hasPrefix("@res://") else { continue }
                let root = assets.resolvingSymlinksInPath().standardizedFileURL
                let url = root.appendingPathComponent(String(sound.source.dropFirst(7))).resolvingSymlinksInPath().standardizedFileURL
                guard url.path.hasPrefix(root.path + "/") else { throw EditorCinematicSequence.Failure.missingBinding(cue.entity) }
                cinematicSound[cue.entity]?.stop()
                let player = try AudioServer.preparePreview(from: Data(contentsOf: url))
                player.volume = sound.volume
                player.setLoop(sound.loops)
                player.play()
                cinematicSound[cue.entity] = player
            } else {
                try EditorCinematicPlayback.perform(cue, on: entity, in: world)
            }
        }
        if preview.ended {
            for player in cinematicSound.values { player.stop() }
            cinematicSound.removeAll()
        }
    }
}
