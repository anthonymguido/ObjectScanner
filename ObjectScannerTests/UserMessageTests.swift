import XCTest
@testable import ObjectScanner

final class UserMessageTests: XCTestCase {

    private struct Failure: LocalizedError {
        let errorDescription: String?
    }

    func testActionOnly() {
        XCTAssertEqual(UserMessage.failed("share the model"), "Couldn't share the model.")
    }

    func testWithReasonAndHint() {
        let text = UserMessage.failed("share the model", Failure(errorDescription: "The disk is full"),
                                      hint: "Free some space.")
        XCTAssertEqual(text, "Couldn't share the model: The disk is full. Free some space.")
    }

    func testReasonKeepsItsOwnFullStop() {
        XCTAssertEqual(UserMessage.failed("trim the scan", Failure(errorDescription: "  Out of memory.\n")),
                       "Couldn't trim the scan: Out of memory.")
        XCTAssertEqual(UserMessage.failed("trim the scan", Failure(errorDescription: "Really?")),
                       "Couldn't trim the scan: Really?")
    }

    func testEmptyReasonIsLeftOut() {
        XCTAssertEqual(UserMessage.failed("export", Failure(errorDescription: "   ")), "Couldn't export.")
    }

    func testFreeSpaceHintSaysWhereToLook() {
        XCTAssertTrue(UserMessage.freeSpaceHint.contains("iPhone Storage"))
        XCTAssertTrue(UserMessage.failed("x", hint: UserMessage.freeSpaceHint).hasSuffix("try again."))
    }
}
