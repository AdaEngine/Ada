//
//  AudioResource.swift
//  AdaEngine
//
//  Created by v.prusakov on 5/6/23.
//

import AdaAssets
import AdaUtils
import Foundation

/// An audio resource that can be played.
/// The AudioResource class stores audio data that you can play in your scene or entire app.
public final class AudioResource: Asset, @unchecked Sendable {
    public var assetMetaInfo: AssetMetaInfo?

    private enum Source {
        case bytes(Data)
        case file(URL)

        func makeSound(using engine: AudioEngine) throws -> Sound {
            switch self {
            case let .bytes(data): try engine.makeSound(from: data)
            case let .file(url): try engine.makeSound(from: url)
            }
        }
    }

    private let source: Source
    private let prototype: (server: AudioServer, sound: Sound)?

    public required init(from decoder: AssetDecoder) async throws {
        // Decode from the bytes the asset system read, so virtual `@res://` paths and bundles work like files.
        let data = decoder.assetData
        if decoder.assetMeta.filePath.pathExtension.lowercased() == "ogg", !OggContainer.hasSignature(data) {
            throw AssetDecodingError.decodingProblem("Invalid Ogg container")
        }
        if OggContainer.hasSignature(data), !OggContainer.isComplete(data) {
            throw AssetDecodingError.decodingProblem("Invalid or incomplete Ogg container")
        }
        // Validate the file without creating a sound on a specific mixer. Cached
        // resources can be used by previews, offline recording and live worlds.
        unsafe _ = try MiniAudioMemorySource(data: data)
        source = .bytes(data)
        prototype = nil
    }

    public static func extensions() -> [String] {
        ["audiores", "wav", "mp3", "flac", "ogg"]
    }

    private init(source: Source, server: AudioServer) throws {
        self.source = source
        self.prototype = (server, try source.makeSound(using: server.engine))
    }

    convenience init(data: Data, server: AudioServer) throws {
        try self.init(source: .bytes(data), server: server)
    }

    public func encodeContents(with _: AssetEncoder) throws {
        fatalErrorMethodNotImplemented()
    }

    /// Creates a sound on the requested mixer, regardless of where the resource was first loaded.
    func getSound(using server: AudioServer) throws -> Sound {
        if let prototype, prototype.server === server {
            return try prototype.sound.copy()
        }
        return try source.makeSound(using: server.engine)
    }

    // MARK: - Public

    /// Create a new instance of audio resource from a file.
    /// Supports WAV, MP3, FLAC and Ogg Vorbis.
    public static func create(from url: URL) throws -> AudioResource {
        guard let server = AudioServer.shared else {
            throw AudioError.engineInitializationFailed
        }
        return try AudioResource(source: .file(url), server: server)
    }

    /// Create a new instance of audio resource from a data.
    public static func create(from data: Data) throws -> AudioResource {
        guard let server = AudioServer.shared else {
            throw AudioError.engineInitializationFailed
        }
        return try AudioResource(data: data, server: server)
    }
}
