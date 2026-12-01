import AdaEngine
import Foundation
import Observation

protocol EditorAnimationRigDraftValue: Equatable {
    var id: String { get }
    var binding: AnimationRigBinding { get }
    func validate() throws
    func encodedData() throws -> Data
    static func decode(_ data: Data) throws -> Self
}

extension AnimationModifierStack: EditorAnimationRigDraftValue {}
extension AnimationRigGraph: EditorAnimationRigDraftValue {}

typealias EditorAnimationModifierDocument = EditorAnimationRigDraft<AnimationModifierStack>
typealias EditorAnimationRigDocument = EditorAnimationRigDraft<AnimationRigGraph>

/// Revisioned history and safe resource replacement for both kinds of rig documents.
@Observable
@MainActor
final class EditorAnimationRigDraft<Value: EditorAnimationRigDraftValue> {
    let url: URL
    let relativePath: String
    private(set) var value: Value
    private(set) var revision = UUID().uuidString
    private(set) var isDirty: Bool
    private(set) var isDiscarded = false
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private let resourceRoot: URL
    @ObservationIgnored private var savedBytes: Data?
    @ObservationIgnored private var savedValue: Value?
    @ObservationIgnored private var undoStack: [Value] = []
    @ObservationIgnored private var redoStack: [Value] = []
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var isReadOnly: Bool { FileManager.default.fileExists(atPath: url.path) && !FileManager.default.isWritableFile(atPath: url.path) }

    init(url: URL, relativePath: String, value: Value, savedBytes: Data?, resourceRoot: URL) throws {
        try value.validate()
        self.url = url
        self.relativePath = relativePath
        self.value = value
        self.savedBytes = savedBytes
        self.savedValue = savedBytes == nil ? nil : value
        self.isDirty = savedBytes == nil
        self.resourceRoot = resourceRoot
    }

    func checkRevision(_ expected: String, editable: Bool = false) throws {
        guard !isDiscarded, expected == revision else { throw conflict("IK draft changed; inspect its latest revision and retry.") }
        try checkLocation()
        guard !editable || !isReadOnly else { throw conflict("IK resource is read-only.") }
    }

    func commit(_ candidate: Value, expectedRevision: String) throws {
        try checkRevision(expectedRevision, editable: true)
        try candidate.validate()
        guard candidate.id == value.id, candidate.binding == value.binding else { throw conflict("Remap the IK rig explicitly instead of replacing its binding.") }
        guard candidate != value else {
            return
        }
        undoStack.append(value)
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack.removeAll(keepingCapacity: true)
        adopt(candidate)
    }

    func undo(expectedRevision: String) throws {
        try checkRevision(expectedRevision, editable: true)
        guard let previous = undoStack.popLast() else {
            return
        }
        redoStack.append(value)
        adopt(previous)
    }

    func redo(expectedRevision: String) throws {
        try checkRevision(expectedRevision, editable: true)
        guard let next = redoStack.popLast() else {
            return
        }
        undoStack.append(value)
        adopt(next)
    }

    func save(expectedRevision: String) throws {
        try checkRevision(expectedRevision, editable: true)
        if let savedBytes {
            guard try matchesDisk(savedBytes) else { throw conflict("IK file changed on disk; reload before saving.") }
        } else if FileManager.default.fileExists(atPath: url.path) {
            throw conflict("IK destination already exists.")
        }
        let data = try value.encodedData()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try checkLocation()
        try data.write(to: url, options: .atomic)
        savedBytes = data
        savedValue = value
        isDirty = false
        onChange?()
    }

    func requireSavedSnapshot() throws {
        try checkLocation()
        guard !isDirty, let savedBytes, try matchesDisk(savedBytes) else { throw conflict("Save the current IK resource before binding it to a scene.") }
    }

    func reload(_ data: Data, expectedRevision: String, discardChanges: Bool) throws {
        try checkRevision(expectedRevision)
        guard !isDirty || discardChanges else { throw conflict("Reload would discard local IK edits; request discardChanges explicitly.") }
        let candidate = try Value.decode(data)
        guard isDirty || data != savedBytes else {
            return
        }
        savedValue = candidate
        savedBytes = data
        undoStack.removeAll(); redoStack.removeAll()
        adopt(candidate)
    }

    func discard() { isDiscarded = true; onChange = nil }

    private func adopt(_ candidate: Value) {
        value = candidate
        revision = UUID().uuidString
        isDirty = value != savedValue
        onChange?()
    }

    private func checkLocation() throws {
        guard resourceRoot.resolvingSymlinksInPath().standardizedFileURL == resourceRoot,
            EditorAnimationAuthoringService.canonicalDestination(url) == url, url.path.hasPrefix(resourceRoot.path + "/")
        else {
            throw conflict("IK resource location changed; reopen a project-owned path.")
        }
    }

    private func matchesDisk(_ bytes: Data) throws -> Bool {
        guard try url.resourceValues(forKeys: [.fileSizeKey]).fileSize == bytes.count else {
            return false
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: bytes.count + 1) == bytes
    }

    private func conflict(_ message: String) -> AnimationAuthoringError { .init(.conflict, itemID: relativePath, message: message) }
}

extension EditorAnimationRigDraft where Value == AnimationModifierStack {
    var stack: AnimationModifierStack { value }

    convenience init(url: URL, relativePath: String, stack: AnimationModifierStack, savedBytes: Data?, resourceRoot: URL) throws {
        try self.init(url: url, relativePath: relativePath, value: stack, savedBytes: savedBytes, resourceRoot: resourceRoot)
    }
}
