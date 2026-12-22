#if SAGA_RENDER && canImport(SAGACompiler)
    import SAGACore
    import SAGATypes

    /// Optional profiling work. The timestamps bracket the first and last eligible passes and include GPU work between them.
    struct SAGAGPUTiming: Sendable {
        private let query: ResourceID
        private let resolve: ResourceID
        private let readback: ResourceID
        private let endWordIndex: Int
        let commands: [BufferCommand]

        static func prepare(_ commands: [BufferCommand], on device: Device, pairsAtEndpoints: Bool) async -> Self? {
            guard device.capabilities.features.contains(.timestampQuery),
                let first = commands.indices.first(where: { Self.supportsTimestamp(commands[$0]) }),
                let last = commands.indices.last(where: { Self.supportsTimestamp(commands[$0]) })
            else {
                return nil
            }
            // Apple GPUs can omit an end-only sample. Request both samples at each boundary on Metal.
            let usePairs = pairsAtEndpoints && first != last
            let lastSample: UInt32 = usePairs ? 3 : 1
            let sampleCount = lastSample + 1
            let byteCount = UInt64(sampleCount) * 8
            guard let query = try? await device.createQuerySet(.init(type: .timestamp, count: sampleCount)) else {
                return nil
            }
            guard let resolve = try? await device.createBuffer(.init(size: byteCount, usage: [.queryResolve, .copySource])) else {
                try? await device.destroyQuerySet(query)
                return nil
            }
            guard let readback = try? await device.createBuffer(.init(size: byteCount, usage: [.copyDestination, .mapRead])) else {
                try? await device.destroyBuffer(resolve)
                try? await device.destroyQuerySet(query)
                return nil
            }
            var measured = commands
            measured[first] = .timestamped(
                pass: commands[first],
                writes: .init(querySet: query, beginningOfPassWriteIndex: 0, endOfPassWriteIndex: first == last || usePairs ? 1 : nil)
            )
            if first != last {
                measured[last] = .timestamped(pass: commands[last], writes: .init(
                    querySet: query, beginningOfPassWriteIndex: usePairs ? 2 : nil, endOfPassWriteIndex: lastSample
                ))
            }
            measured.append(.resolveQuerySet(querySet: query, firstQuery: 0, queryCount: sampleCount, destination: resolve))
            measured.append(.copy(source: resolve, destination: readback, byteCount: byteCount))
            measured.append(.read(buffer: readback, byteCount: byteCount))
            return Self(query: query, resolve: resolve, readback: readback, endWordIndex: Int(lastSample) * 2, commands: measured)
        }

        func complete(_ ticket: CommandTicket, on device: Device) async throws -> Double? {
            let results: [[UInt32]]
            do {
                results = try await ticket.wait()
            } catch {
                await release(on: device)
                throw error
            }
            await release(on: device)
            guard let words = results.last, words.count == endWordIndex + 2 else {
                return nil
            }
            let start = UInt64(words[0]) | UInt64(words[1]) << 32
            let end = UInt64(words[endWordIndex]) | UInt64(words[endWordIndex + 1]) << 32
            // Metal uses UInt64.max to report a failed counter sample.
            guard end > start, end != UInt64.max else {
                return nil
            }
            return Double(end - start) * device.capabilities.timestampPeriodNanoseconds / 1_000_000_000
        }

        func release(on device: Device) async {
            try? await device.destroyBuffer(readback)
            try? await device.destroyBuffer(resolve)
            try? await device.destroyQuerySet(query)
        }

        private static func supportsTimestamp(_ command: BufferCommand) -> Bool {
            switch command {
            case .dispatchCompute, .dispatchComputeRanges, .dispatchComputeIndirect, .render, .renderIndexed, .renderIndirect, .drawMesh:
                true
            default:
                false
            }
        }
    }
#endif
