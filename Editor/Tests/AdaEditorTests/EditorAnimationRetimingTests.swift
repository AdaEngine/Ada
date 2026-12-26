import AdaEngine
import Foundation
import Testing

@testable import AdaEditor

@MainActor
@Suite("Animation key retiming")
struct EditorAnimationRetimingTests {
    @Test("Retiming neighboring cubic morph keys preserves all value and derivative rows")
    func morphDerivativeRows() throws {
        let document = try makeDocument()
        let before = document.library
        let rig = try before.binding.makeRig()
        let clips = try before.compiledClips(for: rig)
        let move = try EditorAnimationKeyMove(
            in: document, clipID: "clip", selection: ["face": ["a", "b"]], offset: 1.25
        )
        let edited = try #require(try move.applying(to: clips))
        let expected = try move.updated.compiledClips(for: rig)
        let weights = try #require(edited.first?.morphTracks.first)
        #expect(weights.times == [1.25, 2.25, 3])
        #expect(clips.first?.morphTracks.first?.times == [0, 1, 3])
        #expect(weights.values == expected.first?.morphTracks.first?.values)
        #expect(weights.times == expected.first?.morphTracks.first?.times)
        #expect(weights.targetCount == 2)
        #expect(document.library == before)
        #expect(try move.applying(to: []) == nil)
        var shorter = before
        shorter.clips[0].tracks[0].interpolation = .linear
        shorter.clips[0].tracks[0].keys.removeLast(2)
        let changed = try shorter.compiledClips(for: rig)
        #expect(try move.applying(to: changed) == nil)
    }

    @Test("Formats with temporal curves or rig tracks use the full compiler", arguments: [2, 3])
    func fullValidationForNewFormats(version: Int) throws {
        let document = try makeDocument(version: version)
        let library = document.library
        let rig = try library.binding.makeRig()
        let move = try EditorAnimationKeyMove(
            in: document, clipID: "clip", selection: ["face": ["b"]], offset: 0.125
        )
        let original = try library.compiledClips(for: rig)
        #expect(try move.applying(to: original) == nil)
        let latest = try move.updated.compiledClips(for: rig)
        #expect(latest.first?.morphTracks.first?.times == [0, 1.125, 3])
    }

    private func makeDocument(version: Int = 1) throws -> EditorAnimationLibraryDocument {
        let track = AnimationLibraryTrack(id: "face", nodeID: "head", channel: .weights, interpolation: .cubicSpline, keys: [
            .init(id: "a", time: 0, value: [0, 0], incoming: [0, 0], outgoing: [0.1, 0]),
            .init(id: "b", time: 1, value: [1, 0], incoming: [0.7, 0], outgoing: [0, 0.2]),
            .init(id: "c", time: 3, value: [0, 1], incoming: [0, 1], outgoing: [0, 0]),
        ])
        let library = AnimationLibrary(
            binding: .init(sourceAsset: "Head.glb", nodes: [.init(id: "head", morphRestWeights: [0, 0])]),
            clips: [.init(id: "clip", name: "Face", duration: 3, tracks: [track])],
            version: version
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".animlib")
        return try EditorAnimationLibraryDocument(url: url, relativePath: url.lastPathComponent, library: library, savedBytes: nil)
    }
}
