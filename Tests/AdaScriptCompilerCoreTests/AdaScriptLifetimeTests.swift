import AdaScriptCompilerCore
import Foundation
import Testing

@Suite("AdaScript lifetime contracts")
struct AdaScriptLifetimeTests {
    @Test func signatures() throws {
        let source = """
        @frame class DamageBuffer { var values = [0, 0]; }
        @scene var history = [0];
        func use(data: @borrow DamageBuffer, pairs: @borrow [Int],
              read: @noescape () -> Int, scale: @noescape(Int, Float) -> Bool) -> Int {
            @frame var scratch = [data.values[0], pairs[1]];
            return read();
        }
        func original(borrow: Int, noescape: Bool) -> Int { return borrow; }
        """
        let tree = AdaScriptSyntax.parse(source: source, path: "Game.ada")
        let use = try #require(tree.functions.first { $0.name == "use" })
        #expect(use.parameters.map(\.name) == ["data", "pairs", "read", "scale"])
        #expect(use.parameters.map(\.declaredType) == [
            .named("DamageBuffer"), .list(.int), .viewBuilder(parameters: [], result: .int),
            .viewBuilder(parameters: [.int, .float], result: .bool)
        ])
        #expect(use.returnType == .int)
        #expect(tree.annotationUses.filter { $0.target == .parameter }.compactMap(\.targetName) == [
            "data", "pairs", "read", "scale"
        ])
        #expect(tree.annotations.filter { $0.name == "noescape" }.allSatisfy { $0.arguments.isEmpty })
        #expect(AdaScriptAnnotationCatalog.problems(in: tree.annotationUses).isEmpty)
        let original = try #require(tree.functions.first { $0.name == "original" })
        #expect(original.parameters.map(\.declaredType) == [.int, .bool])
    }

    private func blocking(_ text: String, _ mode: AdaScriptContractMode = .off) -> [AdaScriptDraftAnalysis.Finding] {
        AdaScriptContractReport.analyze(sources: [.init(path: "Cases.ada", source: text)], mode: mode)
            .findings.filter(\.blocking)
    }

    @Test func invalidParameterPositionsAndKinds() {
        let cases = [
            "@borrow func f(v: [Int]) -> Int { return 1; }",
            "func f(@borrow v: [Int]) -> Int { return 1; }",
            "func f(borrow v: [Int]) -> Int { return 1; }",
            "func f(v: borrow Buffer) -> Int { return 1; }",
            "func f(v: @borrow Int) -> Int { return v; }",
            "func f(v: @borrow Any) -> Int { return 1; }",
            "func f(v: @borrow () -> Int) -> Int { return 1; }",
            "func f(v: @noescape Buffer) -> Int { return 1; }",
            "func f(v: @noescape (String) -> Int) -> Int { return 1; }",
            "func f(v: @noescape (Int) -> [Int]) -> Int { return 1; }",
            "func f(v: @noescape ()) -> Int { return 1; }",
            "func f(v: @noescape () -> Int = foo) -> Int { return 1; }",
            "func f(v: @borrow [Int]...) -> Int { return 1; }",
            "func f(v: @borrow @borrow Buffer) -> Int { return 1; }",
            "func f(v: @borrow [Int]) { return 1; }",
            "func f(v: @borrow [Int], w) -> Int { return 1; }",
            "async func f(v: @borrow [Int]) -> Int { return 1; }",
            "func f() -> @borrow Buffer { return Buffer(); }",
            "func f(v: [@borrow Buffer]) -> Int { return 1; }",
            "func f() { var x: @borrow Buffer = Buffer(); }",
            "func f() { consume(@borrow x); }",
            "class Holder { var value: @borrow Buffer; }"
        ]
        for source in cases {
            for mode in AdaScriptContractMode.allCases {
                let findings = blocking("class Buffer { var n = 0; }\n" + source, mode)
                #expect(findings.contains { $0.category == "lifetime.signature" && $0.range != nil && !$0.hint.isEmpty },
                        "Expected an invalid lifetime signature in \(source) with \(mode)")
            }
        }
        #expect(blocking("""
        func f(borrow: Int, noescape: Bool) -> Int { return borrow; }
        func pass(visit: @noescape (Int, Bool) -> Void) -> Void { visit(4, true); }
        class Scale { func apply(data: @borrow [Int]) -> Int { return data[0]; } }
        """).isEmpty)
    }

    private let helpers = """
    class Buffer { var values = [1, 2]; }
    var saved = null;
    func plain(v: Buffer) -> Int { return v.values.count; }
    func size(v: @borrow [Int]) -> Int { return v.count; }
    func sum(v: @borrow Buffer) -> Int { return size(v.values) + v.values[0]; }
    func twice(read: @noescape () -> Int) -> Int { return read() + read(); }
    func skip(read: @noescape () -> Int) -> Int { return 0; }
    func two() -> Int { return 2; }
    func by(read: @noescape (Int, Bool) -> Int) -> Int { return read(2, true); }
    """

    @Test func checkedForwarding() {
        let source = helpers + """

        func forward(data: @borrow Buffer, read: @noescape () -> Int) -> Int {
            var alias = data;
            var count = size(alias.values);
            return twice(read) + count + twice(func() { return sum(alias); });
        }
        func main() -> Int {
            var data = Buffer();
            var calls = 0;
            var value = forward(data, func() { calls += 1; return 2; });
            data.values[0] = 4;
            return value + twice(two) + skip(two) + calls;
        }
        """
        for mode in AdaScriptContractMode.allCases {
            #expect(blocking(source, mode).map(\.message).isEmpty)
        }
    }

    @Test func loanAndCallbackFailures() {
        let bodies: [(String, String)] = [
            ("data.values[0] = 9;", "mutation"),
            ("var b = data.values; b[1] += 1;", "mutation"),
            ("var b = data; b.values.push(3);", "mutation"),
            ("data = Buffer();", "mutation"),
            ("saved = data.values;", "escape"),
            ("return data;", "escape"),
            ("var alias = data; return alias.values;", "escape"),
            ("var other = Buffer(); other.values = data.values;", "escape"),
            ("var keep = [data];", "escape"),
            ("plain(data);", "escape"),
            ("return read;", "escape"),
            ("read = two;", "mutation"),
            ("var closure = read;", "escape"),
            ("var later = func() { return data.values[0]; };", "escape"),
            ("Tasks.start(func() { return read(); });", "escape"),
            ("var different = read == two;", "unverified"),
            ("data.unknown();", "unverified"),
            ("unknown(data);", "unverified"),
            ("twice(data);", "signature"),
            ("size(data);", "signature"),
            ("by(two);", "signature"),
            ("by(func(x) { return x; });", "signature"),
            ("twice(func() { return true; });", "signature"),
            ("read(1);", "signature")
        ]
        for (body, reason) in bodies {
            let code = helpers + "\nfunc test(data: @borrow Buffer, read: @noescape () -> Int) -> Int {\n" + body + "\nreturn 0; }"
            let errors = blocking(code)
            #expect(errors.contains { $0.category == "lifetime." + reason && $0.path == "Cases.ada" && $0.range?.start.line == 10 },
                    "Expected \(reason) in \(body), got \(errors.map(\.message))")
        }
    }

    @Test func unmarkedImportCaller() throws {
        let library = AdaScriptCompilerSource(path: "Lib.ada", source: helpers)
        let bad = AdaScriptCompilerSource(
            path: "Game.ada",
            source: """
            import { twice as evaluate } from "./Lib.ada";
            func score() -> Int { return evaluate(func(x) { return x; }); }
            """
        )
        for mode in AdaScriptContractMode.allCases {
            let sources = [bad, library]
            let finding = try #require(AdaScriptContractReport.analyze(sources: sources, mode: mode).findings.first)
            #expect(finding.category == "lifetime.signature")
            #expect(finding.path == "Game.ada")
            #expect(finding.range?.start.line == 1)
            #expect(throws: (any Error).self) { try AdaScriptContractReport.prepare(sources, mode: mode) }
        }
    }

    private let storage = """
    @frame class Hit { var points = [0, 0]; var next = null; }
    class Packet { var number = 4; }
    @scene var history = [0, 1];
    @frame var shared = [0];
    """

    @Test func checkedRegionsAndNestedLists() throws {
        let code = storage + """

        func hits() -> Int {
            @frame var local = [[2, 3], [4, 5]];
            var first = Hit();
            @frame var second = Hit();
            var alias = local;
            first.next = second;
            second.next = first;
            first.points = alias[0];
            var count = alias.push([6, 7]);
            var last = alias.pop();
            var sum = first.points[0] + last[1];
            for (var item in local) { sum += item[0]; }
            shared[0] = sum;
            history[0] = shared[0];
            @frame var copy = Packet();
            copy = Packet();
            @frame var other = Packet();
            copy = other;
            return history[0] + count + copy.number;
        }
        """
        #expect(blocking(code).map(\.message).isEmpty)
        let sources = [AdaScriptCompilerSource(path: "Cases.ada", source: code)]
        let selected = try AdaScriptContractReport.prepare(sources, mode: .off)
        let vm = AdaScriptTypeAnnotationLowerer.lower(source: try #require(selected.first).source)
        let native = try AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:]).map(\.source).joined()
        for result in [vm, native] {
            #expect(!result.contains("@frame"))
            #expect(!result.contains("@scene"))
            #expect(result.contains("__adaLifetime"))
        }
    }

    @Test func storageOriginsAndInvalidPayloads() {
        let invalid = [
            "@frame @scene class Clash { var a = 0; }",
            "@scene class Bad { var label = \"persistent\"; }",
            "@frame class Child: Packet { var i = 1; }",
            "@frame class Bad { func __deinit() {} }",
            "@frame class Bad { var values = [:]; }",
            "@scene class Bad { var shorter = Hit(); }",
            "@scene var aliases = history;",
            "@frame var uninitialized;",
            "@frame var a = [0], b = [0];",
            "class Durable { @frame var leak = [0]; }",
            "@system class Game { @export @scene var sketch = [0]; }",
            "func f() { @scene var wrong = Hit(); }",
            "func f() { @frame var value = 2; }",
            "func f() { @frame var x = [\"unsuitable\"]; }",
            "func f() { @frame var x = [[1], history]; }",
            "func f() { var x = [1]; @frame var y = x; }",
            "func f() { var x = [1]; shared = x; }",
            "func f() { shared = history; }",
            "func f() { history.push(shared); }",
            "func f() { @frame var x = [0]; x[0] = [\"long\"]; }",
            "func f() { var data = Hit(); var permanent = Packet(); permanent.number = data; }",
            "func f() { @frame var list = []; var plain = [1]; list.push(plain); }",
            "func f() { @frame var list = [1]; var alias = list; for (var n in list) { alias.pop(); } }",
            "func f() { var value = Hit(); return value; }",
            "func f() { @frame var list = [[1]]; return list.pop(); }",
            "func f() { var value: Any = Hit(); }",
            "func f() { @scene var a = []; @scene var b = [[1]]; a = b; shared = a; }",
            "func f() { @frame var list = [1]; var other = [list]; }",
            "var permanent = Hit();",
            "var early = shared[0];"
        ]
        for source in invalid {
            let findings = blocking(storage + "\n" + source)
            #expect(findings.contains { $0.category.hasPrefix("lifetime.") && $0.range != nil && !$0.hint.isEmpty },
                    "Unchecked regional use in \(source)")
        }
    }

    @Test func noAllocationStillCountsScopedWork() {
        for operation in [
            "var hit = Hit();", "@frame var pair = [0];", "var n = shared[0];",
            "history.push(2);", "fresh();"
        ] {
            let source = "@contracts\n" + storage + "\nfunc fresh() -> Int { var x = Hit(); return 1; }\n" +
                "@noAlloc func f() -> Int { " + operation + " return 0; }"
            #expect(!blocking(source, .auto).isEmpty, "Missed allocation in \(operation)")
            #expect(blocking(source, .off).isEmpty)
        }
        #expect(blocking("@contracts\n@noAlloc func first(data: @borrow [Int]) -> Int { return data[0]; }", .auto).isEmpty)
    }

    @Test func reflectedComponentLoans() throws {
        let source = """
        func key(actor: @borrow Actor) -> Int { return actor.key; }
        @system(scheduler: "update") @access(write: [Actor])
        class Damage {
            @query(Actor) var actors;
            @scene var cache = [0];
            func update(context) {
                for (var row in actors) {
                    var actor = row.actor;
                    var value = actor.score;
                    var phase = actor.visits % 4;
                    value = value + 1;
                    @frame var pair = [value, 1];
                    actor.score = pair[0] + pair[1] + key(actor);
                    cache[0] = cache[0] + phase;
                }
            }
        }
        """
        for mode in AdaScriptContractMode.allCases {
            #expect(blocking(source, mode).isEmpty)
            for operation in ["actor.key = 1;", "var a = actor; a.key = 1;", "return actor;", "return actor.get;"] {
                let invalid = source.replacingOccurrences(of: "return actor.key;", with: operation)
                #expect(!blocking(invalid, mode).isEmpty, "Missed a component escape in \(operation)")
            }
        }
        let input = AdaScriptCompilerSource(path: "Game.ada", source: source)
        let lowered = try AdaScriptLifetimeLowerer.storage(in: [input])
        let script = try #require(lowered.first?.source)
        #expect(script.contains("__adaLifetimeRuntime.__adaLifetimeScalar(actor.key)"))
        #expect(script.contains("actor.score ="))
        #expect(!script.contains("__adaLifetimeRuntime.__adaLifetimeScalar(actor.score) ="))
        let native = try AdaScriptNativeSourceBuilder.prepare(sources: [input], constructors: [:])
        #expect(native.contains { $0.source.contains("__adaLifetimeRuntime.__adaLifetimeScalar(actor.key)") })
    }

    @Test func mandatoryReasonsAndRanges() throws {
        let prefix = "    /* 🎮 */ "
        let cases: [(String, String)] = [
            ("_args;", "unverified"),
            ("var alias = _func;", "unverified"),
            ("var message = \"\\(data)\";", "unverified"),
            ("var flag = data.values[0]; flag = data; return flag;", "escape"),
            ("var erased: Any = null; erased = data;", "unverified"),
            ("(data).values[0] = 3;", "mutation"),
            ("++data.values[0];", "mutation"),
            ("var other = Buffer(); if (true) { other = data; } other.values[0] = 0;", "mutation"),
            ("var other = Buffer(); while (true) { other = data; } saved = other.values;", "escape"),
            ("var deferred = func() { return read(); };", "escape"),
            ("var args = [\"payload\": data];", "escape"),
            ("var getter = data.values.push;", "unverified"),
            ("return twice(func() { if (false) { return 1; } });", "signature"),
            ("var alias = data; Tasks.start(later(alias));", "unverified"),
            ("var payload = func() { return self; };", "unverified"),
            ("var check = read is Closure;", "unverified"),
            ("var closure = Fiber.create(read);", "unverified")
        ]
        for (body, reason) in cases {
            let code = helpers + "\nfunc test(data: @borrow Buffer, read: @noescape () -> Int) -> Int {\n" + prefix + body + "\nreturn 0; }"
            let module = [AdaScriptCompilerSource(path: "Cases.ada", source: code)]
            for policy in AdaScriptContractMode.allCases {
                let findings = blocking(code, policy)
                let expected = "lifetime." + reason
                let match = findings.first { $0.category == expected && $0.range?.start.line == 10 }
                #expect(match != nil, "Missing \(expected) for \(body) under \(policy), got \(findings.map(\.message))")
                guard let match else { continue }
                if body.hasPrefix("_args") {
                    #expect(match.range?.start.utf16Column == prefix.utf16.count)
                    #expect(match.range?.end.utf16Column == prefix.utf16.count + 5)
                }
                for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
                    let draft = try AdaScriptDraftAnalysis.analyzeSerial(sources: module, mode: mode, contracts: policy)
                    #expect(draft.findings.contains(match))
                }
            }
        }
    }

    @Test func deadlinesSurviveAliases() {
        let examples = [
            "func bad() { @frame var a = [1]; @frame var b = [[2]]; a[0] = b; return a[0]; }",
            "func bad() { @frame var a = [1]; @frame var b = [2]; a.push(b); return a.pop(); }",
            "func bad() { @frame var a = [null]; @frame var b = [2]; a[0] = b; return a[0]; }",
            "func bad() { var alias = shared; @frame var other = [3]; other = alias; for (var n in other) { shared.push(5); } }",
            "func bad() { var alias = shared; @frame var other = [3]; if (true) { other = alias; } for (var n in other) { shared.pop(); } }",
            "func bad() { var keep = null; for (var row in actors) { keep = row.actor; } keep.score = 0; }",
            "func bad() { var keep = null; for (var row in actors) { keep = row; break; } }",
            "async func bad() { @frame var a = [1]; await Tasks.nextFrame(); var x = a[0]; }",
            "async func bad() { var a = history; await Tasks.nextFrame(); var x = a.count; }",
            "func bad() { var later = func() { return shared[0]; }; }",
            "func bad() { var d = Hit; var x = d(); return x; }",
            "func bad() { var indirection = take; indirection(shared); }",
            "func bad() { var x = Hit(); x.points[0] = x; return x.points[0]; }",
            "func bad() { var x = Hit(); x.points.clear(); }"
        ]
        for example in examples {
            let code = storage + "\nfunc take(v: @borrow [Int]) -> Int { return v.count; }\n" +
                "@system class Game { @query(Actor) var actors; " + example + " }"
            #expect(blocking(code).contains { $0.category.hasPrefix("lifetime.") }, "Unchecked use in \(example)")
        }
    }

    @Test func callbacksCannotHideBehindIndirectCallsOrRecursion() throws {
        let prefix = helpers + "\n"
        for declaration in [
            "func recurse(v: @borrow Buffer) -> Int { return recurse(v); }",
            "func recurse(v: @borrow Buffer) -> Int { return chain(v); } func chain(v: @borrow Buffer) -> Int { return recurse(v); }",
            "func bad() -> Int { var other = twice; return other(two); }",
            "func bad() -> Int { return twice(func() { var backup = _func; return 0; }); }",
            "func bad() -> Int { return twice(func() { var backup = _args; return 0; }); }",
            "func bad(p: @borrow Buffer) -> Int { var later = func() { return p.values[0]; }; return later(); }"
        ] {
            #expect(!blocking(prefix + declaration).isEmpty, "Unverified call accepted in \(declaration)")
        }
        let live = prefix + """
        func ok(v: @borrow Buffer) -> Int {
            return twice(func() { if (v.values[0] > 0) { return 1; } else { return 0; } });
        }
        """
        #expect(blocking(live).map(\.message).isEmpty)
    }

    @Test func hiddenMutationAndLostOrigins() throws {
        let cases = [
            "func bad(v: @borrow [Int]) -> Int { var n = (v[0] = 9); return n; }",
            "func bad(v: @borrow [Int]) -> Int { if (v[0] = 8) { return 3; } return 0; }",
            "func bad(v: @borrow [Int]) -> Int { var n = v[0]++; return n; }",
            "func bad() { var alias = null; var later = func() { return alias; }; alias = Hit(); }",
            "func bad() { var later = func() { return Hit(); }; }",
            "func bad() { @frame var a = [1]; twice(func() { a[0] = 2; return 0; }); }",
            "func bad() { @frame var a = [1]; twice(func() { var b = a; b.pop(); return 0; }); }",
            "func bad() { @frame var a = [1]; twice(func() { a = [2]; return 0; }); }",
            "func bad() { @frame var a = [[1]]; @frame var b = []; @frame var c = [3]; b.push(c); a[0] = b; return a[0][0]; }",
            "func bad() { @frame var x = []; @frame var y = [2]; x.push(y); return first(x); }",
            "func bad() { var x = [2, \"three\"]; return first(x); }",
            "func bad() { var x = [2]; x[0] = [3]; return first(x); }",
            "func bad() { var x = Buffer(); var y = Buffer(); x.values[0] = y; return sum(x); }",
            "func bad() { var x = Hit(); @frame var data = [1]; x.points = data; for (var item in x.points) { data.pop(); } }",
            "func bad() { @frame var nested = []; @frame var data = [1]; nested.push(data); for (var item in nested[0]) { data.pop(); } }",
            "func compute() -> Int { return shared[0]; } func relay() -> Int { return compute(); } var early = relay();",
            "class Action { func run(read: @noescape () -> Int) -> Int { return read(); } } func bad(x) { x.run(two); }"
        ]
        for body in cases {
            let code = helpers + "\n" + storage + "\nfunc first(v: @borrow [Int]) -> Int { return v[0]; }\n" + body
            let files = [AdaScriptCompilerSource(path: "Cases.ada", source: code)]
            for policy in AdaScriptContractMode.allCases {
                let findings = blocking(code, policy)
                #expect(findings.contains { $0.category.hasPrefix("lifetime.") }, "Unverified \(body) under \(policy)")
                #expect(throws: (any Error).self) { try AdaScriptContractReport.prepare(files, mode: policy) }
                #expect(throws: (any Error).self) {
                    try AdaScriptNativeSourceBuilder.prepare(sources: files, constructors: [:], contracts: policy)
                }
            }
        }
        let allowed = helpers + "\n" + storage + """
        \nfunc good() -> Int {
            @frame var a = [1];
            var calls = 0;
            var result = twice(func() { calls += 1; return a[0]; });
            a[0] = 9;
            return result + calls;
        }
        """
        #expect(blocking(allowed).isEmpty)
    }

    @Test func strictListsAndNamespacedCalls() throws {
        let library = AdaScriptCompilerSource(path: "Lib.ada", source: """
        @frame class Hit { var n = 6; }
        @frame var buffer = [1, 2];
        func first(data: @borrow [Int]) -> Int { return data[0]; }
        func read(data: @borrow Hit) -> Int { return data.n; }
        func two() -> Int { return 2; }
        func twice(callback: @noescape () -> Int) -> Int { return callback() + callback(); }
        """)
        let programs = [
            """
            import { Hit as H, read, first, buffer as pair } from "./Lib.ada";
            func score(hit: @borrow H) -> Int { return hit.n; }
            func main() -> Int {
                var h = H();
                pair.push(9);
                var b = pair.pop();
                return score(h) + read(h) + b + first(pair);
            }
            """,
            """
            import * as L from "./Lib.ada";
            func main() -> Int {
                var h = L.Hit();
                L.buffer[0] = 4;
                return L.read(h) + L.first(L.buffer) + L.twice(L.two);
            }
            """,
            """
            import { first } from "./Lib.ada";
            func main() -> Int {
                @frame var nested = [[2, 3], [4, 5]];
                nested.push([6, 7]);
                var popped = nested.pop();
                return first(nested[0]) + popped[1] + nested[1][1];
            }
            """
        ]
        for text in programs {
            let sources = [AdaScriptCompilerSource(path: "Game.ada", source: text), library]
            for policy in AdaScriptContractMode.allCases {
                for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
                    let analysis = try AdaScriptDraftAnalysis.analyzeSerial(sources: sources, mode: mode, contracts: policy)
                    let issues = analysis.findings.filter(\.blocking).map(\.message)
                    #expect(issues.isEmpty, "Unexpected \(mode) issues for \(text)")
                }
                let storage = try? AdaScriptLifetimeLowerer.storage(in: sources)
                let native = try? AdaScriptNativeSourceBuilder.prepare(sources: sources, constructors: [:], contracts: policy)
                #expect(storage != nil && native != nil)
                if text.contains("L.Hit()") {
                    #expect(storage?.first?.source.contains("__adaLifetimeRecord") == true)
                    #expect(storage?.first?.source.contains("L.Hit()") == false)
                }
            }
        }
        let shadow = "@frame var shared = [2]; func main(other) -> Int { return other.shared[0]; }"
        let lowered = try AdaScriptLifetimeLowerer.storage(in: [.init(path: "Game.ada", source: shadow)])
        #expect(lowered.first?.source.contains("other.shared[0]") == true)
    }

    @Test func typedEmptyListsAndImportedSlots() throws {
        let library = AdaScriptCompilerSource(path: "Lib.ada", source: """
        @frame class Hit { var n = 6; }
        func read(value: @borrow Hit) -> Int { return value.n; }
        func first(data: @borrow [Int]) -> Int { return data[0]; }
        """)
        let programs = [
            "@frame var hits = L.Hit(); func main() -> Int { return L.read(hits); }",
            "@scene var a: [Int] = []; func main() -> Int { a.push(9); return L.first(a); }",
            "func main() -> Int { @frame var a: [Int] = []; a.push(9); return L.first(a); }",
            "func main() -> Int { @scene var a: [[Int]] = [[]]; a[0].push(9); return L.first(a[0]); }",
            "func main() -> Int { var a: [Int] = []; a.push(9); return L.first(a); }"
        ]
        for body in programs {
            let code = "import * as L from \"./Lib.ada\";\n" + body
            let files = [AdaScriptCompilerSource(path: "Game.ada", source: code), library]
            for policy in AdaScriptContractMode.allCases {
                for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
                    let analysis = try AdaScriptDraftAnalysis.analyzeSerial(sources: files, mode: mode, contracts: policy)
                    let issues = analysis.findings.filter(\.blocking).map(\.message)
                    #expect(issues.isEmpty, "Unexpected \(mode) issues for \(body)")
                }
                let storage = try? AdaScriptLifetimeLowerer.storage(in: files)
                #expect(storage?.first?.source.contains(": [") == false)
                #expect(storage?.first?.source.contains("L.Hit()") == false)
                #expect(throws: Never.self) {
                    try AdaScriptNativeSourceBuilder.prepare(sources: files, constructors: [:], contracts: policy)
                }
            }
        }
        for body in ["var eager = L.Hit();", "func bad() { var alias = L.Hit; alias(); }"] {
            let code = "import * as L from \"./Lib.ada\";\n" + body
            let files = [AdaScriptCompilerSource(path: "Game.ada", source: code), library]
            #expect(throws: (any Error).self) { try AdaScriptContractReport.prepare(files, mode: .off) }
        }
    }

    @Test func checkedShapesAndDirectCallbacks() {
        let common = """
        func first(data: @borrow [Int]) -> Int { return data[0]; }
        func twice(f: @noescape () -> Int) -> Int { return f() + f(); }
        """
        let invalid = [
            "@scene var x: Any = [1];",
            "@scene var a: [Int] = [[2]];",
            "func bad() { @frame var a: [Int] = [1, [2]]; return first(a); }",
            "func bad() { @frame var a: [Int] = []; a.push([2]); return first(a); }",
            "func bad() { var a = [1]; if (true) { a = [[2]]; } return first(a); }",
            "func bad() { var a = [1]; var b = [a]; b[0][0] = [5]; return first(a); }",
            "func change(x) { x[0] = [2]; } func bad() { var a = [1]; change(a); return first(a); }",
            "func change(x) { x[0] = [2]; } func bad() { var a = [1]; var alias = a; change(alias); return first(a); }",
            "func bad() { @frame var a = [1]; return twice(func() { (a)[0] = 9; return a[0]; }); }",
            "func wrong() -> Int { return [1]; } func bad() { return twice(wrong); }",
            "func wrong() -> Int { if (false) { return 1; } } func bad() { return twice(wrong); }"
        ]
        for body in invalid {
            let source = common + "\n" + body
            let files = [AdaScriptCompilerSource(path: "Game.ada", source: source)]
            for policy in AdaScriptContractMode.allCases {
                #expect(blocking(source, policy).contains { $0.category.hasPrefix("lifetime.") }, "Accepted \(body)")
                #expect(throws: (any Error).self) { try AdaScriptContractReport.prepare(files, mode: policy) }
                #expect(throws: (any Error).self) {
                    try AdaScriptNativeSourceBuilder.prepare(sources: files, constructors: [:], contracts: policy)
                }
            }
        }
        #expect(blocking(common + "\nfunc ok() { var a = [1]; var b = a; b[0] = 2; return first(a); }").isEmpty)
    }

    @Test func factsAcrossCalls() throws {
        let common = """
        class Box {
            var values = [5];
            func set() { values[0] = 4; }
            func change() { values[0] = [3]; }
        }
        func read(value: @borrow Box) -> Int { return value.values[0]; }
        func first(data: @borrow [Int]) -> Int { return data[0]; }
        func use(f: @noescape () -> Int) -> Int { return f(); }
        """
        let invalid = [
            "func get() -> [Int] { return [[5]]; } func run() { return first(get()); }",
            "func lie() -> Int { return [1]; } func run() { return use(func() { return lie(); }); }",
            "func f(x: Int) -> Int { return x; } func run() { return use(func() { return f([1]); }); }",
            "func pass(x: [Int]) -> Int { return first(x); } func run() { return pass([[2]]); }",
            "func pass(x: [Int]) -> Int { return first(x); } func run() { var x = [2]; x[0] = [3]; return pass(x); }",
            "func run() { var x = Box(); x.change(); return read(x); }",
            "func run() { var x = [1]; var f = func() { x[0] = [3]; }; f(); return first(x); }",
            "var x = [1]; func mutate() { x[0] = [3]; } func run() { mutate(); return first(x); }",
            "@frame class Hit { var n = 1; } func run(Hit) { var h = Hit(); return h.n; }"
        ]
        for body in invalid {
            let code = common + "\n" + body
            let inputs = [AdaScriptCompilerSource(path: "Calls.ada", source: code)]
            for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
                for policy in AdaScriptContractMode.allCases {
                    let draft = try AdaScriptDraftAnalysis.analyzeSerial(sources: inputs, mode: mode, contracts: policy)
                    #expect(draft.findings.contains { $0.blocking && $0.category.hasPrefix("lifetime.") }, "\(mode) \(policy) \(body)")
                }
            }
        }
        let source = common + """

        func pass(x: [Int]) -> Int { return first(x); }
        func scalar(x: Int) -> Int { return x; }
        func main() -> Int {
            var box = Box();
            box.set();
            var a = [5];
            return read(box) + pass(a) + use(func() { return scalar(1); });
        }
        """
        #expect(blocking(source).isEmpty)
        let lowered = try AdaScriptLifetimeLowerer.storage(in: [.init(path: "Calls.ada", source: source)])
        #expect(lowered.first?.source.contains("pass(x: List)") == true)
    }

    @Test func traversalEffectsAcrossCalls() {
        let common = """
        @frame var shared = [1];
        @frame var other = [2];
        func change() { shared.push(5); }
        func indirect() { change(); }
        func unrelated() { other.push(1); }
        func inspect(data: @borrow [Int]) -> Int { return data.count; }
        """
        let invalid = [
            "func run() { for (var n in shared) { indirect(); } }",
            "func run() { var a = shared; for (var n in a) { change(); } }",
            "func run() { other = shared; for (var n in other) { indirect(); } }",
            "func run(x: @borrow [Int]) -> Void { for (var n in x) { change(); } } func main() { run(shared); }",
            "func run() { for (var n in shared) { var f = change; f(); } }"
        ]
        for body in invalid {
            let errors = blocking(common + "\n" + body, .off)
            #expect(errors.contains { $0.category == "lifetime.mutation" || $0.category == "lifetime.unverified" }, "\(body)")
        }
        let valid = """
        func run() {
            for (var n in shared) { unrelated(); inspect(shared); }
            change();
        }
        """
        #expect(blocking(common + "\n" + valid).isEmpty)
    }

    @Test func checkedProjectionsAndSuspension() throws {
        let cases = [
            "func f(a: @borrow [Int]) -> Int { switch(a[0]) { case 1: a[0]=3; } return 1; }",
            "func f(a: @borrow [Int]) -> Int { switch(a[0]) { default: a[0]=3; } return 1; }",
            "func f(a: @borrow [Int]) -> Int { var k=1\na[0]=2; return 1; }",
            "func f(a: @borrow [Int]) -> Int { var k=1 a[0]=2; return 1; }",
            "func f() { @frame var a=[1]; a.count=99; }",
            "@system class K { @frame var a = [[1]]; func update(ctx){var l=[1];self.a[0]=l;} }",
            "@frame class Q {var f=null;} func main() {var q=Q(); var l=[1]; (q).f=l;}",
            "@scene var a=[1]; func main() { (a)[0]=true; }",
            "@frame class Q {var f=null;} @system class K {@frame var q=Q();func update(ctx){var l=[2];self.q.f=l;}}",
            "func leak(data: @borrow [Int]) -> Int { return data[\"push\"]; }",
            "func leak(data: @borrow [Int], key: String) -> Int { return data[key]; }",
            "func leak(data: @borrow [Int], key) -> Int { return data[key]; }",
            "func leak(data: @borrow [Int]) -> Int { return data[true]; }",
            "func leak(data: @borrow [Int]) -> Int { return data[0.0]; }",
            "func leak(data: @borrow [Int]) -> Int { return data[0]; } func f() { @frame var a = [1]; a[\"count\"] = 1; }",
            "func f() -> Int { @frame var a = [1]; return a[\"push\"]; }",
            "func f() { @frame var a = [1]; var unknown = a.missing; }",
            "@frame class Hit { var x = 1; } func f() { var h = Hit(); h.unknown = 3; }",
            "func read(data: @borrow [Int], index: Int) -> Int { return data[index]; } func f() { read([1], \"pop\"); }",
            """
            @frame var slot = [1];
            func use(data: @borrow [Int], n: Int) -> Int { return data[0] + n; }
            async func task() { use(slot, await Tasks.nextFrame()); }
            """,
            """
            func use(f: @noescape () -> Int, n: Int) -> Int { return f() + n; }
            async func task() { use(func() { return 1; }, await Tasks.nextFrame()); }
            """,
            """
            func use(f: @noescape () -> Int) -> Int { return f(); }
            func f() { use(func() { await Tasks.nextFrame(); return 1; }); }
            """
        ]
        for body in cases {
            let inputs = [AdaScriptCompilerSource(path: "Checked.ada", source: body)]
            for mode in [AdaScriptTypeCheckingMode.dynamic, .strict] {
                for policy in AdaScriptContractMode.allCases {
                    let draft = try AdaScriptDraftAnalysis.analyzeSerial(sources: inputs, mode: mode, contracts: policy)
                    #expect(draft.findings.contains { $0.blocking && $0.category.hasPrefix("lifetime.") }, "\(mode) \(policy) \(body)")
                }
            }
        }
        let allowed = """
        func read(data: @borrow [Int], index: Int) -> Int { return data[index]; }
        func use(f: @noescape () -> Int) -> Int { return f(); }
        async func task() {
            var n = use(func() { return 1; });
            await Tasks.nextFrame();
            @frame var values = [1, 2];
            var result = read(values, n);
        }
        """
        #expect(blocking(allowed).isEmpty)
        #expect(blocking("func f(a: @borrow [Int]) -> Int { var t=0; for(var i in 0..<a.count){t=t+a[i];}return t; }").isEmpty)
        #expect(blocking("@system class K { @frame var a = [[1]]; func update(ctx){self.a[0]=[2];} }").isEmpty)
    }

    @Test func checkedDeclarationsInStoredInitializersAndJoins() {
        let cases = [
            "func leak(a: @borrow [Int]) -> [Int] { repeat { return a; } while (false); return [0]; }",
            "func leak(a: @borrow [Int]) -> [Int] { while true { return a; } return [0]; }",
            "@frame var x=[1]; @system class K { @query(Actor) var actors; func update(ctx){actors.iterate(null);} }",
            "@scene var x=[1]; @system class K { @query(Actor) var actors; func update(ctx){var q=self.actors;q.next(1);} }",
            "@frame class Hit { var n = 1; } var factory = Hit;",
            "@scene class Hit { var n = 1; } class Maker { var factory = Hit; }",
            "func read(a: @borrow [Int]) -> Int { return a[0]; } var escape = read;",
            "func run(f: @noescape () -> Int) -> Int { return f(); } class Maker { var escape = run; }",
            """
            class Hit { var amount = 7; }
            func score(flag: Bool) -> Int {
                var value = Hit();
                if (flag) { @frame var scoped = Hit(); value = scoped; }
                return value.amount;
            }
            """
        ]
        for body in cases {
            for policy in AdaScriptContractMode.allCases {
                #expect(blocking(body, policy).contains { $0.category.hasPrefix("lifetime.") }, "\(policy) \(body)")
            }
        }
        let consistent = """
        class Hit { var amount = 7; }
        func score(flag: Bool) -> Int {
            @frame var value = Hit();
            if (flag) { @frame var scoped = Hit(); value = scoped; }
            return value.amount;
        }
        """
        #expect(blocking(consistent).isEmpty)
        #expect(blocking("func count(a: @borrow [Int]) -> Int { var i=0; while i<a.count {i=i+1;} return i; }").isEmpty)
        #expect(blocking("func sum(a: @borrow [Int]) -> Int { var n=0; for var x in a {n=n+x;} return n; }").isEmpty)
    }
}
