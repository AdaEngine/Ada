struct Options: Encodable, Sendable {
    enum Invalid: Error, CustomStringConvertible {
        case option(String)

        var description: String {
            switch self {
            case .option(let flag):
                return "Invalid argument for \(flag). Use --enemies 100000|200000 --camera follow|overview --seed N --profile --reference --no-effects --no-shake"
            }
        }
    }

    static let populations = [100_000, 200_000]
    var enemies = 100_000
    var seed: UInt64 = 42
    var camera = "follow"
    var profile = false
    var reference = false
    var effects = true
    var shake = true

    init(_ arguments: [String]) throws {
        var input = arguments.makeIterator()
        while let flag = input.next() {
            switch flag {
            case "--enemies":
                guard let raw = input.next(), let value = Int(raw), Self.populations.contains(value) else {
                    throw Invalid.option(flag)
                }
                enemies = value
            case "--camera":
                guard let value = input.next(), ["overview", "follow"].contains(value) else { throw Invalid.option(flag) }
                camera = value
            case "--seed":
                guard let value = input.next(), let number = UInt64(value) else { throw Invalid.option(flag) }
                seed = number
            case "--profile": profile = true
            case "--reference": reference = true
            case "--no-effects": effects = false
            case "--no-shake": shake = false
            default: throw Invalid.option(flag)
            }
        }
    }
}
