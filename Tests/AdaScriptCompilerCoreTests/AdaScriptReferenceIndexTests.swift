import AdaScriptCompilerCore
import Testing

@Suite("AdaScript reference identity")
struct AdaScriptReferenceIndexTests {
    @Test func resolvesImportedFunctionAndScopedVariables() {
        let sources = [
            AdaScriptCompilerSource(path: "Rules.ada", source: "func award() { return 1; }"),
            AdaScriptCompilerSource(path: "Wallet.ada", source: """
                import { award as coinValue } from "./Rules.ada";
                var total = 0;
                func collect() {
                    total += coinValue();
                    if (true) {
                        var total = coinValue();
                        System.print(total);
                    }
                    System.print(total);
                }
                """),
        ]
        let index = AdaScriptReferenceIndex(sources: sources)
        let functions = index.declarations(in: "Rules.ada") ?? []
        let variables = (index.declarations(in: "Wallet.ada") ?? []).filter { $0.name == "total" }

        #expect(functions.first?.references.map(\.range.start.line) == [3, 5])
        #expect(variables.map { $0.references.map(\.range.start.line) } == [[3, 8], [6]])
        #expect(variables.first?.location.range.start.utf16Column == 4)
    }

    @Test func resolvesNestedFunctionAndAvoidsReassignedReceiver() {
        let source = AdaScriptCompilerSource(path: "Wallet.ada", source: """
            class Minor { func count() {} }
            class Major { func count() {} }
            func award() { return 1; }
            func collect() {
                func award() { return 2; }
                award();
                const proven = Minor();
                proven.count();
                var changed: Minor = Minor();
                changed = Major();
                changed.count();
            }
            """)
        let index = AdaScriptReferenceIndex(sources: [source])
        let declarations = index.declarations(in: "Wallet.ada") ?? []
        let awards = declarations.filter { $0.name == "award" }
        let counts = declarations.filter { $0.name == "count" }
        #expect(awards.map { $0.references.map(\.range.start.line) } == [[], [5]])
        #expect(counts.map { $0.references.map(\.range.start.line) } == [[7], []])
    }

    @Test func resolvesStaticAndInheritedMethodsWithoutCreditingAConstructorChain() {
        let source = AdaScriptCompilerSource(path: "Classes.ada", source: """
            class Base { func inherited() {} }
            class Minor : Base {
                func count() {}
                static func count() {}
            }
            func calls() {
                Minor.count();
                Minor().count();
                Minor().inherited();
                var ambiguous = Minor().child;
                ambiguous.count();
            }
            """)
        let declarations = AdaScriptReferenceIndex(sources: [source]).declarations(in: "Classes.ada") ?? []
        #expect(declarations.filter { $0.name == "count" }.map { $0.references.map(\.range.start.line) } == [[7], [6]])
        #expect(declarations.first(where: { $0.name == "inherited" })?.references.map(\.range.start.line) == [8])
    }


    @Test func resolvesStaticFieldInitializersAndClassAliases() {
        let source = AdaScriptCompilerSource(path: "Classes.ada", source: """
            class A {
                static var total = 2;
                var total = 1;
                static var copy = total;
                static func read() { return self.total; }
            }
            func calls() {
                var letClass = A;
                return letClass.total + A().total;
            }
            """)
        let declarations = AdaScriptReferenceIndex(sources: [source]).declarations(in: "Classes.ada") ?? []
        let totals = declarations.filter { $0.name == "total" }
        #expect(totals.map { $0.references.map(\.range.start.line) } == [[3, 4, 8], [8]])
    }
}
