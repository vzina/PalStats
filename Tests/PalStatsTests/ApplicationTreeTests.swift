import XCTest
@testable import PalStats

final class ApplicationTreeTests: XCTestCase {
    func testNearestApplicationOwnsDescendantsOnce() throws {
        let tree = ApplicationTree(roots: [10, 20], parents: [11:10, 12:11, 20:11, 21:20, 30:1, 31:32, 32:31])
        var visited = Set<pid_t>()
        func read(_ pid: pid_t) -> ApplicationTree.Usage? {
            XCTAssertTrue(visited.insert(pid).inserted)
            return .init(memory: UInt64(pid), cpu: pid == 12 ? nil : 62, started: UInt64(pid))
        }
        let first = try XCTUnwrap(tree.total(for: 10, read: read))
        let second = try XCTUnwrap(tree.total(for: 20, read: read))
        XCTAssertEqual(first.memory, 33)
        XCTAssertEqual(first.cpu, 124)
        XCTAssertEqual(first.children, 2)
        XCTAssertEqual(second.memory, 41)
        XCTAssertEqual(second.cpu, 124)
        XCTAssertEqual(second.children, 1)
        XCTAssertEqual(visited, [10, 11, 12, 20, 21])
    }

    func testUnreadableAndReusedParentsAreExcluded() throws {
        let tree = ApplicationTree(roots: [10], parents: [11:10, 12:11, 13:10, 14:13])
        let result = try XCTUnwrap(tree.total(for: 10) { pid in
            XCTAssertFalse([12, 14].contains(pid))
            if pid == 11 { return nil }
            return .init(memory: 50, cpu: nil, started: pid == 13 ? 1 : 2)
        })
        XCTAssertEqual(result.memory, 50)
        XCTAssertNil(result.cpu)
        XCTAssertEqual(result.children, 0)
        XCTAssertNil(tree.total(for: 10) { _ in nil })
    }

    func testLocalRollup() {
        let items = ProcessListProvider().scan()
        XCTAssertEqual(Set(items.map(\.pid)).count, items.count)
        print("Applications: \(items.count), included descendants: \(items.reduce(0) { $0 + $1.childCount })")
    }
}
