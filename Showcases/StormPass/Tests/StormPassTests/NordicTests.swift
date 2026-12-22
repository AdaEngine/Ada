import Foundation
import Testing

@testable import StormPassScene

@Suite struct NordicTests {
    @Test func incompleteCoast() throws {
        #expect(throws: StormError.self) { try Nordic(data: Data("SPN1".utf8)) }
        #expect(throws: StormError.self) { try Nordic(data: Data("SPN1short".utf8)) }
        let fallback = try MossBank.build(nordic: nil)
        #expect(fallback.vertices.allSatisfy { $0.position.w < 15 })
    }
}
