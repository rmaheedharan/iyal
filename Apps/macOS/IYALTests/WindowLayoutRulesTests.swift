// covers: AC-UX-006
import XCTest
@testable import IYAL

final class WindowLayoutRulesTests: XCTestCase {
    private let everything = WindowLayoutRules.Wants(sidebar: true, preview: true, inspector: true)

    private func layout(_ width: Double, _ wants: WindowLayoutRules.Wants? = nil) -> WindowLayout {
        WindowLayoutRules.layout(windowWidth: width, wants: wants ?? everything)
    }

    func testAtEightHundredTheInspectorHidesFirstThenThePreview() {
        let result = layout(800)
        XCTAssertNil(result.inspector)
        XCTAssertNil(result.preview)
        XCTAssertEqual(result.sidebar, 240)
        XCTAssertEqual(result.editor, 560)
        XCTAssertEqual(result.hiddenForRoom, [.inspector, .preview])
        let wider = layout(1100)
        XCTAssertNil(wider.inspector, "the inspector goes before the preview")
        XCTAssertNotNil(wider.preview)
    }

    func testTheEditorIsNeverUnderItsMinimumWhileTheWindowIsWideEnough() {
        for width in stride(from: 520.0, through: 3000.0, by: 10.0) {
            for sidebar in [true, false] {
                for preview in [true, false] {
                    for inspector in [true, false] {
                        let result = layout(width, .init(sidebar: sidebar, preview: preview, inspector: inspector))
                        XCTAssertGreaterThanOrEqual(result.editor, WindowLayoutRules.editorMinimum, "width \(width) \(result)")
                        let total = (result.sidebar ?? 0) + (result.preview ?? 0) + (result.inspector ?? 0) + result.editor
                        XCTAssertEqual(total, width, accuracy: 0.001)
                    }
                }
            }
        }
    }

    func testPanelsShrinkBeforeTheyHide() {
        // 1260 is the least that holds all three at their minimum plus the editor.
        let result = layout(1260)
        XCTAssertEqual(result.sidebar, 200)
        XCTAssertEqual(result.preview, 280)
        XCTAssertEqual(result.inspector, 260)
        XCTAssertEqual(result.editor, 520)
        XCTAssertTrue(result.hiddenForRoom.isEmpty)
        let ample = layout(1500)
        XCTAssertEqual(ample.sidebar, 240)
        XCTAssertEqual(ample.preview, 420)
        XCTAssertEqual(ample.inspector, 320)
        XCTAssertEqual(ample.editor, 520)
    }

    func testTheSizesOfTheContractAreSane() {
        let compact = layout(760)
        XCTAssertEqual(compact.sidebar, 240, "the sidebar fits in a compact window")
        XCTAssertNil(compact.preview)
        let typical = layout(1180)
        XCTAssertEqual(typical.sidebar, 240)
        XCTAssertEqual(typical.preview, 420)
        XCTAssertNil(typical.inspector)
        let large = layout(1800)
        XCTAssertEqual(large.editor, 1800 - 240 - 420 - 320)
        let full = layout(2560)
        XCTAssertEqual(full.editor, 2560 - 980)
    }

    func testAPanelThatIsNotWantedTakesNoRoom() {
        let result = layout(1000, .init(sidebar: false, preview: false, inspector: false))
        XCTAssertNil(result.sidebar)
        XCTAssertEqual(result.editor, 1000)
        XCTAssertTrue(result.hiddenForRoom.isEmpty, "not wanted is not hidden for room")
    }

    func testAWindowNarrowerThanTheEditorMinimumGivesAllToTheEditor() {
        let result = layout(400)
        XCTAssertNil(result.sidebar)
        XCTAssertEqual(result.editor, 400)
        XCTAssertEqual(layout(.nan).editor, 0)
        XCTAssertEqual(layout(-5).editor, 0)
        XCTAssertEqual(layout(.infinity).editor, 0)
    }
}
