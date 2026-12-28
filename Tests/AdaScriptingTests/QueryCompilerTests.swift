@testable import AdaScripting
@_spi(Internal) import Gravity
import Testing

@Suite("Gravity loop lowering", .serialized)
struct QueryCompilerTests {
    private func run(_ loop: String, host: GravityQueryResult?, setup: String = "") throws -> (Int64, [String]) {
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        let source = """
        class Point { var x = 2; var y = 5; }
        class Rows {
            var value = Point();
            func iterate(previous) {
                if (previous == null) { return 1; }
                return false;
            }
            func next(state) { return self; }
        }
        @system(id: "test.vm")
        class Example {
            @query(Point) var rows;
            func update(context) {
                \(setup)
                for (var item in rows) { \(loop) }
            }
        }
        func main() {
            var system = Example();
            system.rows = Rows();
            system.update(null);
            return system.rows.value.x;
        }
        """
        let delegate = RecordingQueryDelegate(action: host ?? .declined)
        let machine = GravityVirtualMachine(settings: .init(), delegate: delegate)
        if host != nil {
            machine.enableQueryPrograms()
        }
        let result = try #require(machine.execute(machine.loadGravityFile(from: source)))
        #expect(delegate.errors.isEmpty)
        #expect(result.isInteger)
        return (result.toInteger, delegate.programs)
    }

    @Test("Replacing a row class global invalidates the member lookup guard")
    func replacedClass() throws {
        AdaScriptRuntimeCoordinator.lock.lock()
        defer { AdaScriptRuntimeCoordinator.lock.unlock() }
        let delegate = RecordingQueryDelegate(action: .declined)
        let machine = GravityVirtualMachine(settings: .init(), delegate: delegate)
        try machine.bindClass(with: AnnotatedGravityQueryRow.self)
        let name = AnnotatedGravityQueryRow.runtimeName
        #expect(!machine.hasBridgeMember(in: ["visibleSlot"], on: name))
        machine.setValue(GSValue(nullIn: machine), forKey: name)
        #expect(machine.hasBridgeMember(in: ["visibleSlot"], on: name))
        #expect(delegate.errors.isEmpty)
    }

    @Test("An accepting host consumes the loop, a declining or absent host runs the original body once")
    func optInAndDecline() throws {
        let body = "item.value.x += item.value.y;"
        let descriptor = "1;value.x value.x + value.y"
        let ordinary = try run(body, host: nil)
        #expect(ordinary.0 == 7)
        #expect(ordinary.1.isEmpty)
        let accepted = try run(body, host: .finished)
        #expect(accepted.0 == 2)
        #expect(accepted.1 == [descriptor])
        let declined = try run("var p = item.value; p.x += p.y;", host: .declined)
        #expect(declined.0 == 7)
        #expect(declined.1 == [descriptor])
    }

    @Test("Mutating a matching string literal cannot change compiled operations")
    func isolatedMetadata() throws {
        let result = try run(
            "item.value.x += item.value.y;",
            host: .declined,
            setup: #"var text = "1;value.x value.x + value.y"; text[18] = "-";"#
        )
        #expect(result.0 == 7)
        #expect(result.1 == ["1;value.x value.x + value.y"])
    }

    @Test("Non-scalar bodies never offer even the eligible prefix")
    func unsupportedSyntax() throws {
        for suffix in ["break;", "if (item.value.x > 0) { item.value.y += 1; }", "var ref = item.value;"] {
            let result = try run("item.value.x += item.value.y; " + suffix, host: .finished)
            #expect(result.0 == 7)
            #expect(result.1.isEmpty)
        }
    }

    @Test("One numeric predicate can guard a group of ordered stores")
    func conditionalStores() throws {
        let body = "var p = item.value; if (p.y > 0.0) { p.x += p.y; p.y = p.x; }"
        let conditional = try run(body, host: .declined)
        #expect(conditional.0 == 7)
        #expect(conditional.1 == ["1;? value.y > #0000000000000000;value.x value.x + value.y;value.y value.x"])
        let branch = try run("if (item.value.x > item.value.y) { item.value.x += item.value.y; } else { item.value.x += 1; }", host: .finished)
        #expect(branch.0 == 3)
        #expect(branch.1.isEmpty)
    }

    @Test("Long loop bodies use the iterator, never a truncated program")
    func boundedPlan() throws {
        let result = try run(String(repeating: "item.value.x += item.value.y;", count: 33), host: .finished)
        #expect(result.0 == 167)
        #expect(result.1.isEmpty)
    }
}

private final class RecordingQueryDelegate: GravityQueryProgramDelegate {
    let action: GravityQueryResult
    var programs: [String] = []
    var errors: [String] = []

    init(action: GravityQueryResult) {
        self.action = action
    }

    func executeQuery(_ descriptor: String, on receiver: GSValue) -> GravityQueryResult {
        programs.append(descriptor)
        return action
    }

    func virtualMachineLoadFile(_: GravityVirtualMachine, file: String, fileId: inout UInt32, isStatic: inout Bool) -> String? { nil }
    func virtualMachine(_: GravityVirtualMachine, didErrorWith message: String, errorType: error_type_t, errorDescription: error_desc_t) {
        errors.append(message)
    }
    func virtualMachineDidReciveLog(_: GravityVirtualMachine, message: String) {}
    func virtualMachineDidClearLog(_: GravityVirtualMachine) {}
    func virtualMachineBridgeEquals(_: GravityVirtualMachine, lhsValue: GSValue, rhsValue: GSValue) -> Bool { false }
    func virtualMachine(_: GravityVirtualMachine, didExecuteIn ctx: GSValue, arguments: [GSValue], argumentsCount: Int16, vIndex: UInt32) -> Bool { false }
    func virtualMachine(_: GravityVirtualMachine, didSetValue value: GSValue, in target: GSValue, forKey key: String) -> Bool { false }
    func virtualMachine(_: GravityVirtualMachine, didGetValueFrom target: GSValue, forKey key: String) throws -> GSValue? { nil }
    func virtualMachine(_: GravityVirtualMachine, didSetUndefValue value: GSValue, in target: GSValue, forKey key: String) -> Bool { false }
    func virtualMachine(_: GravityVirtualMachine, didGetUndefValueFrom target: GSValue, forKey key: String) throws -> GSValue? { nil }
    func virtualMachine(_: GravityVirtualMachine, didRequestStringWith length: UInt32) -> String { "" }
}
