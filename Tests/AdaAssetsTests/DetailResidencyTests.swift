import AdaAssets
import Testing

@Suite
struct DetailResidencyTests {
    @Test
    func supersededCellsCannotPublish() async throws {
        let queue = DetailResidency<Int, Int>(limit: 3, concurrency: 1) { $0 * 10 }
        queue.update([1, 2, 3, 4])
        #expect(queue.pendingCount == 3)
        queue.update([8, 9])
        var values: [Int] = []
        let deadline = ContinuousClock.now + .seconds(2)
        while queue.pendingCount > 0 && ContinuousClock.now < deadline {
            if let (_, result) = queue.consume() { values.append(result) }
            try await Task.sleep(for: .milliseconds(1))
        }
        #expect(values == [80, 90])
        #expect(queue.pendingCount == 0)
    }
}
