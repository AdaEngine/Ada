#if os(Windows)
    @_spi(Internal) import AdaPlatform
#endif
import Foundation
import Observation

/// Binds a native file drag to the exact prompt and draft that accepted it.
@MainActor
@Observable
final class EditorAgentFileDrop {
    private struct MacDrag {
        let sequence: Int
        let prompt: UUID
        let revision: UInt64
        let hasFiles: Bool
    }

    private(set) var revision: UInt64 = 0
    private(set) var targetedPromptID: UUID?
    private(set) var focusRequest: Int?
    @ObservationIgnored private var nextFocusRequest = 0
    @ObservationIgnored private var mountedPromptID: UUID?
    @ObservationIgnored private var macDrag: MacDrag?
    #if os(Windows)
        @ObservationIgnored weak var windowsDestination: WindowsNativeFileDrop?
    #endif

    func mount(_ prompt: UUID) {
        guard mountedPromptID != prompt else {
            return
        }
        invalidateDraft()
        mountedPromptID = prompt
    }

    func unmount(_ prompt: UUID) {
        #if os(Windows)
            windowsDestination?.clearTarget(id: prompt)
        #endif
        guard mountedPromptID == prompt else {
            return
        }
        mountedPromptID = nil
        invalidateDraft()
    }

    func invalidateDraft() {
        revision &+= 1
        targetedPromptID = nil
        focusRequest = nil
    }

    func requestFocus() {
        nextFocusRequest &+= 1
        focusRequest = nextFocusRequest
    }

    func isCurrent(_ prompt: UUID, revision: UInt64) -> Bool {
        mountedPromptID == prompt && self.revision == revision
    }

    func setTargeted(_ targeted: Bool, prompt: UUID, revision: UInt64) {
        guard isCurrent(prompt, revision: revision) else {
            return
        }
        let next = targeted ? prompt : nil
        if targetedPromptID != next { targetedPromptID = next }
    }

    func updateMacDrag(_ sequence: Int, urls: [URL], prompt: UUID, canCopy: Bool) -> Bool {
        if macDrag?.sequence != sequence {
            macDrag = MacDrag(sequence: sequence, prompt: prompt, revision: revision, hasFiles: Self.hasReadableFiles(urls))
        }
        let accepted = canCopy && acceptsMacDrop(sequence, prompt: prompt)
        setTargeted(accepted, prompt: prompt, revision: revision)
        return accepted
    }

    func acceptsMacDrop(_ sequence: Int, prompt: UUID) -> Bool {
        guard let drag = macDrag, drag.sequence == sequence, drag.prompt == prompt else {
            return false
        }
        return drag.hasFiles && isCurrent(prompt, revision: drag.revision)
    }

    nonisolated static func hasReadableFiles(_ urls: [URL]) -> Bool {
        urls.contains(where: isReadableFile)
    }

    nonisolated static func isReadableFile(_ url: URL) -> Bool {
        guard url.isFileURL else {
            return false
        }
        let fileManager = FileManager.default
        let path = url.standardizedFileURL.path
        let attributes = try? fileManager.attributesOfItem(atPath: path)
        return attributes?[.type] as? FileAttributeType == .typeRegular && fileManager.isReadableFile(atPath: path)
    }
}
