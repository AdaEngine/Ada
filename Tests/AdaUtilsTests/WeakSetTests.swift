@testable import AdaUtils
import Testing

@Suite
struct WeakSetTests {
    private final class Member {}

    @Test
    func iteratorSkipsExpiredMembersEvenAfterIterationStarts() {
        for survivorIndex in 0..<12 {
            var members = (0..<12).map { _ in Member() }
            let survivor = members[survivorIndex]
            var set: WeakSet<Member> = []
            for member in members { set.insert(member) }
            let iterator = set.makeIterator()
            members.removeAll()
            #expect(set.count == 1)
            #expect(iterator.next() === survivor)
        }
    }

    @Test
    func iteratorKeepsMembershipSnapshotWithoutRetainingTheObjects() {
        let first = Member()
        let second = Member()
        var set: WeakSet<Member> = [first]
        let iterator = set.makeIterator()
        set.remove(first)
        set.insert(second)
        set.insert(second)
        #expect(iterator.next() === first)
        #expect(iterator.next() == nil)
        #expect(set.count == 1)
        #expect(set.makeIterator().next() === second)
    }
}
