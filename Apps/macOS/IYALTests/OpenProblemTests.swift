// covers: AC-WORK-002
import XCTest
@testable import IYAL

final class OpenProblemTests: XCTestCase {
    func testEachErrorGetsItsReasonClass() {
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.notUTF8), .notUTF8)
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.notAFile), .notAFile)
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.linkOutsideWorkspace), .linkOutside)
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.danglingLink), .linkBroken)
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.readFailed(reason: "The file or its folder no longer exists.")), .missing)
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.readFailed(reason: "IYAL does not have permission to change this file or its folder.")), .noPermission)
        XCTAssertEqual(OpenProblem.kind(for: WorkspaceFileError.readFailed(reason: "The file could not be read without changing it.")), .unreadable)
        XCTAssertEqual(OpenProblem.kind(for: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))), .missing)
        XCTAssertEqual(OpenProblem.kind(for: NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))), .noPermission)
        XCTAssertEqual(OpenProblem.kind(for: NSError(domain: "Other", code: 1)), .unreadable)
    }

    func testTheWordsNameTheReasonAndSayTheFileWasNotChangedWhereItMatters() {
        func message(_ kind: OpenProblem.Kind) -> String { OpenProblem(path: "a.md", kind: kind).message }
        XCTAssertEqual(message(.missing), "The file no longer exists.")
        XCTAssertEqual(message(.noPermission), "You don\u{2019}t have permission to read this file.")
        XCTAssertEqual(message(.unreadable), "The file could not be read.")
        XCTAssertTrue(message(.notUTF8).contains("valid UTF-8 text"))
        XCTAssertTrue(message(.notUTF8).hasSuffix("The file was not changed."))
        for kind in [OpenProblem.Kind.notUTF8, .missing, .noPermission, .unreadable, .linkOutside, .linkBroken, .notAFile] {
            XCTAssertFalse(message(kind).isEmpty)
        }
    }

    func testTheButtonsFitTheReason() {
        func problem(_ kind: OpenProblem.Kind) -> OpenProblem { OpenProblem(path: "a.md", kind: kind) }
        XCTAssertTrue(problem(.missing).canTryAgain)
        XCTAssertFalse(problem(.missing).canReveal, "a file that is gone cannot be shown")
        XCTAssertTrue(problem(.noPermission).canTryAgain)
        XCTAssertTrue(problem(.noPermission).canReveal)
        XCTAssertFalse(problem(.notUTF8).canTryAgain)
        XCTAssertTrue(problem(.notUTF8).canOpenWithDefaultApplication)
        XCTAssertFalse(problem(.unreadable).canOpenWithDefaultApplication)
        XCTAssertFalse(problem(.linkOutside).canTryAgain)
    }

    func testTheTitleIsTheFileName() {
        XCTAssertEqual(OpenProblem(path: "docs/தமிழ் notes.md", kind: .missing).title, "தமிழ் notes.md")
        XCTAssertEqual(OpenProblem(path: "a.md", kind: .missing).title, "a.md")
    }
}
