import AdaUI
import Dispatch
import Foundation
import Math

private struct Measurements: Encodable {
    var times: [UInt64] = []
    var iters: [Int] = []
    var submissions: [Int] = []
    var startSteps: [Int] = []
    var warmupNS: UInt64 = 0
    var warmupActions = 0
}

@main
@MainActor
struct Benchmark {
    let output: URL
    let renderer: Renderer
    let assets: Assets

    static func main() async throws {
        #if DEBUG
        throw Failure("Use release configuration")
        #else
        let args = CommandLine.arguments
        guard args.count == 4 else { throw Failure("Usage: RealisticUI assets output smoke|all|case") }
        let output = URL(fileURLWithPath: args[2], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let renderer = try await Renderer()
        let assets = try Assets(directory: URL(fileURLWithPath: args[1], isDirectory: true))
        let bench = Self(output: output, renderer: renderer, assets: assets)
        try bench.validate()
        let smoke = args[3] == "smoke"
        let cases = Scenario.allCases.filter { smoke || args[3] == "all" || args[3] == $0.rawValue }
        guard !cases.isEmpty else { throw Failure("Unknown case") }
        for scenario in cases {
            if smoke { try await bench.smoke(scenario) } else { try await bench.measure(scenario) }
        }
        #endif
    }

    private func validate() throws {
        let data = assets.source
        guard data.files.map(\.count) == [2000, 2000], data.tabs.map(\.count) == [7, 7],
              data.entries.count == 600, data.messages.count == 24, data.completions.count == 8,
              data.files[0][140].text == "pub fn insert(&self, selection: Window) -> SharedString<Task> {",
              data.files[0][120].text != data.files[1][120].text, assets.icons.count == 22 else {
            throw Failure("Incomplete fixture")
        }
        for scenario in Scenario.allCases {
            let model = Session(assets, scenario)
            guard model.lineCount == 45, model.selected == 40, model.top == 120,
                  model.row == 140, model.column == 16 else { throw Failure("Incorrect initial state") }
            var expected = data.messages[23].paragraphs.last ?? ""
            for step in 1...660 {
                model.advance()
                let valid: Bool
                switch scenario {
                case .blink: valid = model.caret == step.isMultiple(of: 2)
                case .scroll: valid = model.top == (120 + step * 3) % 1955
                case .navigate: valid = model.selected == (40 + step) % 600
                case .typing:
                    let burst = step < 32 ? step : step % 32 + 1
                    let previous = 140 + (step / 32 + 7) % 8
                    valid = model.row == 140 + (step / 32) % 8 && model.column == 16 + burst
                        && model.first[model.row].text.count == data.files[0][model.row].text.count + burst
                        && model.first[previous].text == data.files[0][previous].text && model.query.count == burst % 7
                case .stream:
                    expected += " " + data.words[(step - 1) % data.words.count]
                    valid = model.messages[23].paragraphs.last == expected
                case .zoom: valid = model.fontSize == Float(20 - abs(9 - step % 18))
                case .resize:
                    let distance = Float(abs(16 - step % 32))
                    valid = model.width == 1344 + distance * 24 && model.height == 888 + distance * 12
                case .hover:
                    valid = step % 48 >= 24
                        ? model.point.y == 50 && model.point.x == Float(340 + step % 24 * 40)
                        : model.point.x == 120 && model.point.y == Float(47 + step % 24 * 26)
                case .refresh: valid = model.top == 120 && model.first[140].text == data.files[0][140].text
                }
                guard valid else { throw Failure("Invalid \(scenario.rawValue) at \(step)") }
            }
        }
    }

    private func mount(_ scenario: Scenario, startStep: Int = 0) async throws -> Sample {
        let session = Session(assets, scenario)
        for _ in 0..<startStep { session.advance() }
        let sample = Sample(session)
        try await renderer.draw(sample.host)
        try renderer.drain()
        let bindings = sample.revisions
        guard bindings.project != nil, bindings.editor != nil, bindings.status != nil, bindings.chat != nil,
              scenario != .blink || bindings.caret != nil, scenario != .typing || bindings.popup != nil else {
            throw Failure("Unmounted section")
        }
        return sample
    }

    private func smoke(_ scenario: Scenario) async throws {
        let sample = try await mount(scenario)
        defer { sample.revisions.disconnect() }
        let capture = output.appendingPathComponent(scenario.rawValue + ".png")
        try await renderer.inspect(sample.host, capture: scenario == .refresh ? capture : nil, popup: scenario == .typing)
        let count: Int
        switch scenario {
        case .hover: count = 48
        case .resize: count = 16
        case .zoom: count = 9
        case .typing: count = 4
        case .stream: count = 40
        default: count = 1
        }
        var builtRows: [Int] = []
        sample.revisions.recordEditorRow = { builtRows.append($0) }
        let start = renderer.submissions
        for _ in 0..<count {
            sample.perform()
            try await renderer.draw(sample.host)
        }
        try renderer.drain()
        try check(sample, count, renderer.submissions - start)
        if scenario != .refresh { try await renderer.capture(to: capture) }
        let expectedRows: [Int]?
        switch scenario {
        case .blink: expectedRows = []
        case .scroll:
            let end = sample.state.top + sample.state.lineCount
            expectedRows = Array((end - 3)..<end)
        case .typing: expectedRows = Array(repeating: sample.state.row, count: count)
        default: expectedRows = nil
        }
        if let expectedRows, builtRows != expectedRows {
            throw Failure("Unexpected editor rebuilds during \(scenario.rawValue): \(builtRows)")
        }
        print("PASS \(scenario.rawValue) actions=\(count) draws=\(renderer.submissions - start) hover=\(sample.revisions.hoverEvents)")
    }

    private func check(_ sample: Sample, _ actions: Int, _ draws: Int, startStep: Int = 0) throws {
        let model = sample.state
        guard model.step == startStep + actions, draws == actions, sample.host.bounds.width == model.width,
              sample.host.bounds.height == model.height else { throw Failure("Lost action or draw") }
        if model.scenario == .blink && sample.revisions.caret?.wrappedValue != model.caret {
            throw Failure("Missed caret update")
        }
        if model.scenario == .hover && sample.revisions.hoverEvents == 0 { throw Failure("No pointer delivery") }
    }

    private func run(_ scenario: Scenario, count: Int, startStep: Int = 0, inspect: Bool = false) async throws -> (UInt64, Int, Int) {
        let sample = try await mount(scenario, startStep: startStep)
        defer { sample.revisions.disconnect() }
        if inspect { try await renderer.inspect(sample.host, capture: nil, popup: scenario == .typing) }
        let initial = renderer.submissions
        let start = DispatchTime.now().uptimeNanoseconds
        for _ in 0..<count {
            sample.perform()
            try await renderer.draw(sample.host)
        }
        let elapsed = DispatchTime.now().uptimeNanoseconds - start
        try renderer.drain()
        let draws = renderer.submissions - initial
        try check(sample, count, draws, startStep: startStep)
        return (elapsed, sample.state.step - startStep, draws)
    }

    private func measure(_ scenario: Scenario) async throws {
        var result = Measurements()
        var batch = 1
        while result.warmupNS <= 1_000_000_000 {
            let warm = try await run(scenario, count: batch, inspect: batch == 1)
            result.warmupNS += warm.0
            result.warmupActions += warm.1
            batch *= 2
        }
        let target = 4e9 * Double(result.warmupActions) / Double(result.warmupNS)
        let linear = ceil(target / 210) * 210 <= 2 * target
        let stride = max(1, Int(ceil(target / (linear ? 210 : 20))))
        var counts = (1...20).map { linear ? $0 * stride : stride }
        if scenario == .stream, let path = ProcessInfo.processInfo.environment["REALISTIC_UI_STREAM_SAMPLES"] {
            struct Reference: Decodable { let iters: [Int] }
            let data = try Data(contentsOf: URL(fileURLWithPath: path))
            counts = try JSONDecoder().decode(Reference.self, from: data).iters
            guard counts.count == 20, counts.allSatisfy({ (1...100_000).contains($0) }) else {
                throw Failure("Invalid streaming sample counts")
            }
        }
        // Very short flat samples would otherwise repeat just the first one or two steps.
        // Seed independent fixtures at successive phases without timing the setup.
        let period: Int = switch scenario {
        case .resize, .typing: 32
        case .zoom: 18
        case .hover: 48
        default: 0
        }
        let distribute = (counts.max() ?? 0) < period
        var phase = 0
        for planned in counts {
            let count = distribute ? max(planned, (period + 19) / 20) : planned
            let (elapsed, actions, draws) = try await run(scenario, count: count, startStep: phase)
            result.startSteps.append(phase)
            if distribute { phase = (phase + count) % period }
            result.times.append(elapsed)
            result.iters.append(actions)
            result.submissions.append(draws)
        }
        let file = output.appendingPathComponent(scenario.rawValue + ".json")
        try JSONEncoder().encode(result).write(to: file)
        print("PASS \(scenario.rawValue) actions=\(result.iters.reduce(0, +)) draws=\(result.submissions.reduce(0, +))")
    }
}
