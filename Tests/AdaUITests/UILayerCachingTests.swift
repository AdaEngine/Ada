//
//  UILayerCachingTests.swift
//  AdaEngine
//

@testable import AdaUI
import AdaUtils
import Math
import Testing

@MainActor
struct UILayerCachingTests {
    @Test
    func nestedLayersRetainTheirContentsWithoutCopyingCommandsIntoTheParent() throws {
        let frame = Rect(x: 0, y: 0, width: 100, height: 50)
        var color = Color.white
        let child = UILayer(frame: frame) { context, _ in
            for _ in 0..<32 {
                context.drawRect(frame, color: color)
            }
        }
        let parent = UILayer(frame: frame) { context, _ in
            context.pushClipRect(frame)
            child.drawLayer(in: context)
            context.popClipRect()
        }
        let first = UIGraphicsContext()
        parent.drawLayer(in: first)
        let count = first.commandQueue.snapshot().entries.count
        #expect(count == 1)

        color = .black
        child.invalidate()
        let second = UIGraphicsContext()
        parent.drawLayer(in: second)
        for (context, expected) in [(first, Color.white), (second, Color.black)] {
            let commands = context.getDrawCommands()
            #expect(commands.count == 40)
            guard case .beginLayer(parent.id, _, false) = commands[0],
                case .pushClipRect = commands[1],
                case .beginLayer(child.id, _, true) = commands[2],
                case .commit = commands[35],
                case .endLayer(child.id) = commands[36],
                case .popClipRect = commands[37],
                case .commit = commands[38],
                case .endLayer(parent.id) = commands[39] else {
                Issue.record("Nested commands lost ordering or clip boundaries")
                return
            }
            let colors = commands.compactMap { command -> Color? in
                if case let .drawQuad(_, _, value) = command {
                    return value
                }
                return nil
            }
            #expect(colors == Array(repeating: expected, count: 32))
        }
    }

    @Test
    func unchangedCacheableLayerReusesRecordedDisplayList() throws {
        var recordingCount = 0
        let layer = UILayer(frame: Rect(x: 0, y: 0, width: 100, height: 50)) { context, size in
            recordingCount += 1
            context.drawRect(Rect(origin: .zero, size: size), color: .white)
        }

        let firstContext = UIGraphicsContext()
        layer.drawLayer(in: firstContext)

        let secondContext = UIGraphicsContext()
        layer.drawLayer(in: secondContext)

        #expect(recordingCount == 1)

        let firstMarker = try #require(layerMarker(in: firstContext.getDrawCommands()))
        let secondMarker = try #require(layerMarker(in: secondContext.getDrawCommands()))
        #expect(firstMarker.id == secondMarker.id)
        #expect(firstMarker.version == secondMarker.version)
        #expect(firstMarker.isCacheable)
        #expect(secondMarker.isCacheable)
    }

    @Test
    func invalidatedLayerRecordsCommandsWithNewVersion() throws {
        var recordingCount = 0
        let layer = UILayer(frame: Rect(x: 0, y: 0, width: 100, height: 50)) { context, size in
            recordingCount += 1
            context.drawRect(Rect(origin: .zero, size: size), color: .white)
        }

        let firstContext = UIGraphicsContext()
        layer.drawLayer(in: firstContext)
        let firstMarker = try #require(layerMarker(in: firstContext.getDrawCommands()))

        layer.invalidate()

        let secondContext = UIGraphicsContext()
        layer.drawLayer(in: secondContext)
        let secondMarker = try #require(layerMarker(in: secondContext.getDrawCommands()))

        #expect(recordingCount == 2)
        #expect(secondMarker.id == firstMarker.id)
        #expect(secondMarker.version == firstMarker.version + 1)
    }

    @Test
    func changedTransformRecordsCommandsWithNewVersion() throws {
        var recordingCount = 0
        let layer = UILayer(frame: Rect(x: 0, y: 0, width: 100, height: 50)) { context, size in
            recordingCount += 1
            context.drawRect(Rect(origin: .zero, size: size), color: .white)
        }

        let firstContext = UIGraphicsContext()
        layer.drawLayer(in: firstContext)
        let firstMarker = try #require(layerMarker(in: firstContext.getDrawCommands()))

        var translatedContext = UIGraphicsContext()
        translatedContext.translateBy(x: 12, y: 8)
        layer.drawLayer(in: translatedContext)
        let translatedMarker = try #require(layerMarker(in: translatedContext.getDrawCommands()))

        #expect(recordingCount == 2)
        #expect(translatedMarker.id == firstMarker.id)
        #expect(translatedMarker.version == firstMarker.version + 1)
    }

    @Test
    func changedOpacityRecordsCommandsWithNewVersion() throws {
        var recordingCount = 0
        let layer = UILayer(frame: Rect(x: 0, y: 0, width: 100, height: 50)) { context, size in
            recordingCount += 1
            context.drawRect(Rect(origin: .zero, size: size), color: .white)
        }

        let firstContext = UIGraphicsContext()
        layer.drawLayer(in: firstContext)
        let firstMarker = try #require(layerMarker(in: firstContext.getDrawCommands()))

        var translucentContext = UIGraphicsContext()
        translucentContext.opacity = 0.5
        layer.drawLayer(in: translucentContext)
        let translucentMarker = try #require(layerMarker(in: translucentContext.getDrawCommands()))

        #expect(recordingCount == 2)
        #expect(translucentMarker.id == firstMarker.id)
        #expect(translucentMarker.version == firstMarker.version + 1)
    }

    @Test
    func changedEnvironmentRecordsCommandsWithNewVersion() throws {
        var recordingCount = 0
        let layer = UILayer(frame: Rect(x: 0, y: 0, width: 100, height: 50)) { context, size in
            recordingCount += 1
            context.drawRect(Rect(origin: .zero, size: size), color: .white)
        }

        let firstContext = UIGraphicsContext()
        layer.drawLayer(in: firstContext)
        let firstMarker = try #require(layerMarker(in: firstContext.getDrawCommands()))

        var changedContext = UIGraphicsContext()
        changedContext.environment[LayerCacheTestEnvironmentKey.self] = 1
        layer.drawLayer(in: changedContext)
        let changedMarker = try #require(layerMarker(in: changedContext.getDrawCommands()))

        #expect(recordingCount == 2)
        #expect(changedMarker.id == firstMarker.id)
        #expect(changedMarker.version == firstMarker.version + 1)
    }

    @Test
    func disabledCachingNeverReplaysTheOldLayer() throws {
        var recordings = 0
        let rect = Rect(x: 0, y: 0, width: 40, height: 20)
        let layer = UILayer(frame: rect) { context, _ in
            recordings += 1
            context.drawRect(rect, color: recordings == 1 ? .red : .blue)
        }
        let first = UIGraphicsContext()
        layer.drawLayer(in: first)
        let before = try #require(layerMarker(in: first.getDrawCommands()))

        layer.allowsCaching = false
        let next = UIGraphicsContext()
        layer.drawLayer(in: next)
        let after = try #require(layerMarker(in: next.getDrawCommands()))
        #expect(recordings == 2)
        #expect(!after.isCacheable)
        #expect(after.version > before.version)

        layer.allowsCaching = true
        let final = UIGraphicsContext()
        layer.drawLayer(in: final)
        layer.drawLayer(in: final)
        #expect(recordings == 3)
        #expect(layerMarker(in: first.getDrawCommands())?.version == before.version)
    }

    private func layerMarker(
        in commands: [UIGraphicsContext.DrawCommand]
    ) -> (id: UInt64, version: UInt64, isCacheable: Bool)? {
        for command in commands {
            if case let .beginLayer(id, version, isCacheable) = command {
                return (id, version, isCacheable)
            }
        }
        return nil
    }
}

private struct LayerCacheTestEnvironmentKey: EnvironmentKey {
    static let defaultValue = 0
}
