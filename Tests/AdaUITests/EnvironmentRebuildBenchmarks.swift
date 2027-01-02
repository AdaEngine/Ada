@testable import AdaPlatform
@testable import AdaUI
@testable import AdaUtils
import Foundation
import Math
import Testing

private extension EnvironmentValues {
    @Entry var rowInset: Float = 0
    @Entry var rowPrefix: String = ""
    @Entry var rowSelection: Int = -1
    @Entry var rowGeneration: Int = 0
}

@MainActor
private struct ProjectEntry: View {
    @Environment(\.rowInset) private var inset
    @Environment(\.rowPrefix) private var prefix
    @Environment(\.rowSelection) private var selection
    let index: Int

    var body: some View {
        HStack(spacing: inset) {
            Text(index == selection ? "Active" : "File")
            Text("\(prefix)\(index).ada")
            Spacer()
        }
        .frame(height: 24)
    }
}

@MainActor
struct EnvironmentRebuildBenchmarks {
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ADA_PERFORMANCE_BENCHMARK"] == "1"))
    func rebuiltTree() throws {
        try Application.prepareForTest()
        let rows = 96
        let tester = ViewTester {
            VStack(spacing: 0) {
                ForEach(0..<rows, id: \.self) { index in ProjectEntry(index: index) }
            }
        }
        .setSize(Size(width: 350, height: Float(rows * 24)))
        .performLayout()
        let root = tester.containerView.viewTree.rootNode
        let seed = root.environment
        func rebuilt(_ generation: Int) -> EnvironmentValues {
            var next = seed
            next.rowInset = 7
            next.rowPrefix = "Control"
            next.rowSelection = 4
            next.rowGeneration = generation
            return next
        }

        // Two separate visits to the same mounted rows. The generation changes
        // in between so children get fresh assignments of equal values.
        root.updateEnvironment(rebuilt(1))
        let nodes = root.uiCollectNodes { _ in true }
        let first = nodes.map(\.environment)
        root.updateEnvironment(rebuilt(2))
        root.updateEnvironment(rebuilt(1))
        let second = nodes.map(\.environment)
        var subscriptions: [(Int, Set<ObjectIdentifier>)] = []
        for (index, node) in nodes.enumerated() {
            node.storages.forEach { storage in
                if let storage = storage as? ViewContextStorage, !storage.subscribedKeyIDs.isEmpty {
                    subscriptions.append((index, storage.subscribedKeyIDs))
                }
            }
        }
        try #require(subscriptions.count >= rows * 3)
        print("AdaUI environment rows=\(rows) nodes=\(nodes.count) subscriptions=\(subscriptions.count)")
        let ignored = EnvironmentValues.viewProxyKeyID
        measure("subscriptions", expected: subscriptions.count) { _ in
            var matches = 0
            for (index, keys) in subscriptions where !first[index].hasChangedValues(forKeyIDs: keys, comparedTo: second[index]) {
                matches += 1
            }
            return matches
        }
        measure("whole", expected: nodes.count) { _ in
            first.indices.reduce(into: 0) { count, index in
                if first[index].hasEquivalentValues(as: second[index]) { count += 1 }
            }
        }
        measure("excluding-proxy", expected: nodes.count) { _ in
            first.indices.reduce(into: 0) { count, index in
                if first[index].hasEquivalentValues(as: second[index], ignoringKeyID: ignored) { count += 1 }
            }
        }
        measure("propagation", expected: 4) { generation in
            root.updateEnvironment(rebuilt(generation + 3))
            return root.environment.rowSelection
        }
        #expect(nodes.allSatisfy { $0.environment.rowGeneration == root.environment.rowGeneration })
        withExtendedLifetime(tester) {}
    }

    private func measure(_ name: String, expected: Int, _ run: (Int) -> Int) {
        var samples: [Duration] = []
        var verified = 0
        for index in 0..<72 {
            let start = ContinuousClock.now
            let count = run(index)
            let duration = start.duration(to: .now)
            if index >= 8 { samples.append(duration) }
            verified += count
        }
        #expect(verified == 72 * expected)
        samples.sort()
        print("AdaUI environment \(name) n=\(samples.count) p50=\(samples[31]) p95=\(samples[60]) max=\(samples[63])")
    }
}
