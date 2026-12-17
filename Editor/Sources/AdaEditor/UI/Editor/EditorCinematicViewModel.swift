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
        preview = Preview(documentID: documentID, sequence: sequence, time: self.time)
    }

    func play(documentID: String, sequence: EditorCinematicSequence) {
        stop()
        let playbackID = UUID()
        isPlaying = true
        time = 0
        preview = Preview(documentID: documentID, sequence: sequence, time: 0, playbackID: playbackID)
        task = Task { [weak self] in
            let clock = ContinuousClock()
            let start = clock.now
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
                guard let self, self.preview?.playbackID == playbackID else { return }
                let elapsed = start.duration(to: clock.now).components
                let seconds = min(sequence.duration, Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18)
                time = seconds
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
    @Entry var cinematicPreview: EditorCinematicViewModel?
}

extension EditorViewModel {
    var cinematics: [EditorCinematicSequence] { workbench.activeSceneDocument?.sceneModel?.cinematics ?? [] }

    var activeCinematic: EditorCinematicSequence? {
        cinematics.first { $0.id == cinematic.sequenceID } ?? cinematics.first
    }

    var cinematicProfiles: EditorMovieProfiles {
        guard let projectURL, let project = try? ProjectSystem.loadProject(at: projectURL) else { return EditorMovieProfiles() }
        return EditorMovieProfiles.resolve(project, at: projectURL)
    }

    func openCinematicPanel() {
        guard let animator = toolStrip.leftBottomTools.first(where: { $0.identifier == "animator" }) else { return }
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
        if let index = sequences.firstIndex(where: { $0.id == sequence.id }) { sequences[index] = sequence }
        else { sequences.append(sequence) }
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

    func insertCinematicPose() {
        editCinematic { sequence, model in
            let entity = try selectedCinematicEntity(in: model, component: EditorBuiltInComponentType.camera)
            let payload = entity.components[EditorBuiltInComponentType.transform] ?? [:]
            let p = payload["position"]?.array.compactMap(\.doubleValue) ?? []
            let q = payload["rotation"]?.array.compactMap(\.doubleValue) ?? []
            let position = p.count == 3 ? Vector3(Float(p[0]), Float(p[1]), Float(p[2])) : .zero
            let rotation = q.count == 4 ? Quat(x: Float(q[0]), y: Float(q[1]), z: Float(q[2]), w: Float(q[3])) : .identity
            let camera = entity.components[EditorBuiltInComponentType.camera]
            let fov = camera?["projection"]?.stringValue == "perspective" ? PerspectiveProjection().fieldOfView.degrees : nil
            let index = sequence.poses.firstIndex { $0.camera == entity.id && $0.time == cinematic.time }
            let pose = EditorCinematicSequence.Pose(id: index.map { sequence.poses[$0].id } ?? UUID().uuidString,
                                                   camera: entity.id, time: cinematic.time, position: position, rotation: rotation, fieldOfView: fov)
            if let index { sequence.poses[index] = pose } else { sequence.poses.append(pose) }
            cinematic.selectedKey = pose.id
        }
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
