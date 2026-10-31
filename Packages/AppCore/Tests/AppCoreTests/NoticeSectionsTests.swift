import XCTest
@testable import AppCore

final class NoticeSectionsTests: XCTestCase {
    func testJoinReproducesInputExactly() {
        let inputs = [
            "", "plain", "plain\n", "a\n--- B ---\nb\n--- C ---\nc\n", "a\n--- B ---\nb\n\n\n",
            "--- A ---\nx", "\n\n--- A ---\n\n",
        ]
        for input in inputs {
            XCTAssertEqual(splitNoticeSections(input).joined(), input, "input: \(input.debugDescription)")
        }
    }

    func testSplitsBeforeEachHeader() {
        let parts = splitNoticeSections("intro\n--- A ---\na\n--- B ---\nb\n")
        XCTAssertEqual(parts, ["intro\n", "--- A ---\na\n", "--- B ---\nb\n"])
    }
}
