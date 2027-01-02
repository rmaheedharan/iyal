// covers: AC-WORK-010
// covers: AC-UX-007
import XCTest
@testable import IYAL

final class EditorPreferencesTests: XCTestCase {
    private func fresh() -> UserDefaults {
        let name = "iyal.test.prefs.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }

    func testDefaultsWhenNothingIsSaved() {
        let d = fresh()
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 14)
        XCTAssertEqual(EditorPreferences.previewFontSize(in: d), 15)
        XCTAssertTrue(EditorPreferences.wrapLines(in: d))
    }

    func testValuesRoundTrip() {
        let d = fresh()
        EditorPreferences.setFontSize(18, in: d)
        EditorPreferences.setPreviewFontSize(12, in: d)
        EditorPreferences.setWrapLines(false, in: d)
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 18)
        XCTAssertEqual(EditorPreferences.previewFontSize(in: d), 12)
        XCTAssertFalse(EditorPreferences.wrapLines(in: d))
    }

    func testOutOfRangeValuesAreHeldInsideTheLimits() {
        let d = fresh()
        EditorPreferences.setFontSize(500, in: d)
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 36)
        d.set(1.0, forKey: EditorPreferences.fontSizeKey)
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 9)
        d.set(-40.0, forKey: EditorPreferences.previewFontSizeKey)
        XCTAssertEqual(EditorPreferences.previewFontSize(in: d), 9)
    }

    func testBadValuesGiveTheDefault() {
        let d = fresh()
        d.set("big", forKey: EditorPreferences.fontSizeKey)
        d.set(Double.nan, forKey: EditorPreferences.previewFontSizeKey)
        d.set("yes", forKey: EditorPreferences.wrapKey)
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 14)
        XCTAssertEqual(EditorPreferences.previewFontSize(in: d), 15)
        XCTAssertTrue(EditorPreferences.wrapLines(in: d))
        EditorPreferences.setFontSize(.infinity, in: d)
        EditorPreferences.setFontSize(.nan, in: d)
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 14, "a non-finite value is not saved")
    }

    func testResetRemovesOnlyItsOwnKeys() {
        let d = fresh()
        d.set("keep", forKey: "other.key")
        EditorPreferences.setFontSize(20, in: d)
        EditorPreferences.setWrapLines(false, in: d)
        EditorPreferences.setPreviewFontSize(20, in: d)
        EditorPreferences.reset(in: d)
        XCTAssertEqual(EditorPreferences.fontSize(in: d), 14)
        XCTAssertTrue(EditorPreferences.wrapLines(in: d))
        XCTAssertEqual(EditorPreferences.previewFontSize(in: d), 15)
        XCTAssertEqual(d.string(forKey: "other.key"), "keep")
    }
}
