// covers: AC-WORK-009
// GITMARK follow-up (Vignesh, PR 204): only one `git status` runs at a time; a request meanwhile runs once after it.
import XCTest
@testable import IYAL

final class GitRunGateTests: XCTestCase {
    func testTheFirstRequestStartsAndNothingAsksAgainWhenItEnds() {
        var gate = GitRunGate()
        XCTAssertTrue(gate.request())
        XCTAssertFalse(gate.finished())
        XCTAssertFalse(gate.running)
    }

    func testRequestsDuringARunAreOneRerun() {
        var gate = GitRunGate()
        XCTAssertTrue(gate.request())
        XCTAssertFalse(gate.request())
        XCTAssertFalse(gate.request())
        XCTAssertFalse(gate.request())
        XCTAssertTrue(gate.finished())   // one more run, not three
        XCTAssertTrue(gate.running)
        XCTAssertFalse(gate.finished())
        XCTAssertFalse(gate.running)
    }

    func testAfterItIsIdleANewRequestStartsAgain() {
        var gate = GitRunGate()
        _ = gate.request()
        _ = gate.finished()
        XCTAssertTrue(gate.request())
    }
}
