import AdaAnimation

/// A reusable `.rig3d` graph. Scene markers remain on the individual model reference.
public struct AnimationRigResource: Asset, Sendable {
    public static var maximumEncodedBytes: Int? { AnimationRigGraph.maximumEncodedBytes }
    public let graph: AnimationRigGraph
    public var assetMetaInfo: AssetMetaInfo?

    public init(graph: AnimationRigGraph) throws {
        try graph.validate()
        self.graph = graph
    }

    public init(from assetDecoder: any AssetDecoder) async throws {
        if assetDecoder.decoder != nil {
            try self.init(graph: assetDecoder.decode(AnimationRigGraph.self))
        } else {
            try self.init(graph: AnimationRigGraph.decode(assetDecoder.assetData))
        }
    }

    public func encodeContents(with assetEncoder: any AssetEncoder) async throws {
        if assetEncoder.encoder != nil {
            try graph.validate()
            try assetEncoder.encode(graph)
        } else {
            try assetEncoder.encode(graph.encodedData())
        }
    }

    public static func extensions() -> [String] { ["rig3d"] }
}
