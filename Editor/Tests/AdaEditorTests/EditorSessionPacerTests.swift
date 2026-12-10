//
//  EditorSessionPacerTests.swift
//  AdaEditorTests
//
//  The relay disconnects a sender above 1 MiB/s, so every frame the host sends
//  passes one token bucket. Time is passed in, so nothing here sleeps.
//

import Foundation
import Testing

@testable import AdaEditor

@Suite("Session pacer")
struct EditorSessionPacerTests {
    private let peerA = UUID(uuidString: "00000000-0000-0000-0000-00000000000A")!
    private let peerB = UUID(uuidString: "00000000-0000-0000-0000-00000000000B")!

    private func frame(_ size: Int) -> Data { Data(repeating: 7, count: size) }

    /// Takes everything that may be sent at `now`.
    private func drain(_ pacer: inout EditorSessionPacer, at now: TimeInterval) -> [EditorSessionPacer.Outgoing] {
        var sent: [EditorSessionPacer.Outgoing] = []
        while let next = pacer.next(at: now) {
            sent.append(next)
        }
        return sent
    }

    @Test("a burst is sent at once and the rest waits for tokens")
    func burstThenWait() {
        var pacer = EditorSessionPacer(rate: 512 * 1024, burst: 192 * 1024)
        for _ in 0..<10 {
            pacer.enqueue(frame(48 * 1024), to: peerA, kind: .data, at: 0)
        }
        let first = drain(&pacer, at: 0)
        let sentBytes = first.reduce(0) { $0 + EditorSessionPacer.cost(of: $1.frame) }
        #expect(first.count < 10)
        #expect(sentBytes <= 192 * 1024 + EditorSessionPacer.cost(of: frame(48 * 1024)))
        #expect(pacer.delay(at: 0) ?? 0 > 0)
    }

    @Test("tokens return over time and never exceed the burst")
    func refill() {
        var pacer = EditorSessionPacer(rate: 100_000, burst: 100_000)
        pacer.enqueue(frame(60_000), to: peerA, kind: .data, at: 0)
        pacer.enqueue(frame(60_000), to: peerA, kind: .data, at: 0)
        #expect(drain(&pacer, at: 0).count == 1)
        #expect(drain(&pacer, at: 0.1).isEmpty)
        #expect(drain(&pacer, at: 1.0).count == 1)
        // A long idle period does not bank more than one burst.
        for _ in 0..<5 {
            pacer.enqueue(frame(60_000), to: peerA, kind: .data, at: 1_000)
        }
        #expect(drain(&pacer, at: 1_000).count <= 2)
    }

    @Test("long-run throughput never exceeds the rate plus one burst")
    func throughputBound() {
        let rate = 512 * 1024
        var pacer = EditorSessionPacer(rate: rate, burst: 192 * 1024)
        for _ in 0..<400 {
            pacer.enqueue(frame(96 * 1024), to: peerA, kind: .data, at: 0)
        }
        var total = 0
        var now: TimeInterval = 0
        while now <= 10 {
            total += drain(&pacer, at: now).reduce(0) { $0 + EditorSessionPacer.cost(of: $1.frame) }
            now += 0.05
        }
        #expect(total <= rate * 10 + 192 * 1024 + EditorSessionPacer.cost(of: frame(96 * 1024)))
        #expect(total > rate * 8)
    }

    @Test("session control goes before queued project data")
    func controlFirst() {
        var pacer = EditorSessionPacer(rate: 1_000_000, burst: 1_000_000)
        pacer.enqueue(frame(1_000), to: peerA, kind: .data, at: 0)
        pacer.enqueue(frame(2_000), to: peerA, kind: .data, at: 0)
        pacer.enqueue(frame(10), to: peerB, kind: .control, at: 0)
        let sent = drain(&pacer, at: 0)
        #expect(sent.first?.recipient == peerB)
        #expect(sent.map(\.frame.count) == [10, 1_000, 2_000])
    }

    @Test("project data keeps its order")
    func dataOrder() {
        var pacer = EditorSessionPacer(rate: 1_000_000, burst: 1_000_000)
        for size in [1, 2, 3, 4] {
            pacer.enqueue(frame(size), to: peerA, kind: .data, at: 0)
        }
        #expect(drain(&pacer, at: 0).map(\.frame.count) == [1, 2, 3, 4])
    }

    @Test("only the newest presence per recipient is kept")
    func newestPresence() {
        var pacer = EditorSessionPacer(rate: 1_000_000, burst: 1_000_000)
        pacer.enqueue(frame(11), to: peerA, kind: .presence, at: 0)
        pacer.enqueue(frame(12), to: peerA, kind: .presence, at: 0)
        pacer.enqueue(frame(13), to: peerB, kind: .presence, at: 0)
        let sent = drain(&pacer, at: 0)
        #expect(sent.count == 2)
        #expect(sent.first { $0.recipient == peerA }?.frame.count == 12)
        #expect(sent.first { $0.recipient == peerB }?.frame.count == 13)
    }

    @Test("presence to one recipient is spaced, and spaced further while data waits")
    func presenceSpacing() {
        var pacer = EditorSessionPacer(rate: 1_000_000, burst: 1_000_000)
        pacer.enqueue(frame(11), to: peerA, kind: .presence, at: 0)
        #expect(drain(&pacer, at: 0).count == 1)
        pacer.enqueue(frame(12), to: peerA, kind: .presence, at: 0.01)
        #expect(drain(&pacer, at: 0.01).isEmpty)
        #expect(drain(&pacer, at: 0.07).count == 1)

        pacer.enqueue(frame(1_000), to: peerB, kind: .data, at: 0.07)
        pacer.enqueue(frame(13), to: peerA, kind: .presence, at: 0.08)
        // Data to another peer is waiting, so the longer spacing applies.
        let sent = drain(&pacer, at: 0.2)
        #expect(sent.contains { $0.recipient == peerB })
        #expect(!sent.contains { $0.frame.count == 13 })
        #expect(drain(&pacer, at: 0.4).contains { $0.frame.count == 13 })
    }

    @Test("a frame larger than the burst is still sent, and its debt delays the next one")
    func largeFrame() {
        var pacer = EditorSessionPacer(rate: 100_000, burst: 50_000)
        pacer.enqueue(frame(80_000), to: peerA, kind: .data, at: 0)
        pacer.enqueue(frame(10), to: peerA, kind: .data, at: 0)
        #expect(drain(&pacer, at: 0).count == 1)
        #expect(drain(&pacer, at: 0.1).isEmpty)
        #expect(drain(&pacer, at: 2).count == 1)
    }

    @Test("a recipient that left has its queued frames dropped")
    func dropRecipient() {
        var pacer = EditorSessionPacer(rate: 1_000_000, burst: 1_000_000)
        pacer.enqueue(frame(5), to: peerA, kind: .data, at: 0)
        pacer.enqueue(frame(6), to: peerB, kind: .data, at: 0)
        pacer.drop(peerA)
        #expect(drain(&pacer, at: 0).map(\.recipient) == [peerB])
    }
}
