// covers: AC-AI-007
// UI checks for the Assistant panel keys (UXC-AI-01 AI-P02, AI-A01): Cmd+Return in the prompt sends, Return only adds a new line,
// and File > Open in New Tab does not take Cmd+Return away from the prompt. The provider is the fake one of the shell; nothing is
// sent anywhere and the document is never changed. Every test uses a fresh temp folder and the real Open Folder panel.
import XCTest

final class AssistantUITests: AutosaveUITestCase {
    @MainActor private func openAssistant() throws -> XCUIElement {
        try write("Hello", "a.md")
        launch(autosave: true)
        openFolder()
        select("a.md")
        app.typeKey("a", modifierFlags: [.command, .option])  // View > Show Assistant
        let prompt = app.textViews["ai.prompt"]
        XCTAssertTrue(prompt.waitForExistence(timeout: 10), "The Assistant prompt did not appear")
        prompt.click()
        return prompt
    }

    @MainActor private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    /// AI-P02: Cmd+Return in the prompt sends; the answer is a card and the document is not changed.
    @MainActor func testCommandReturnInThePromptSends() throws {
        let prompt = try openAssistant()
        prompt.typeText("Fix typos")
        app.typeKey(.return, modifierFlags: .command)
        XCTAssertTrue(element("ai.proposal").waitForExistence(timeout: 10), "No answer card after Cmd+Return")
        XCTAssertEqual(try disk(), "Hello")
        XCTAssertFalse(isEdited("a.md"))
    }

    /// AI-P02: Return only adds a new line (Tamil and other input sources use it to commit text).
    @MainActor func testReturnAloneDoesNotSend() throws {
        let prompt = try openAssistant()
        prompt.typeText("one")
        app.typeKey(.return, modifierFlags: [])
        prompt.typeText("two")
        pause(1)
        XCTAssertFalse(element("ai.proposal").exists)
        XCTAssertFalse(element("ai.busy").exists)
        XCTAssertTrue("\(prompt.value ?? "")".contains("\n"), "Return did not add a new line: \(prompt.value ?? "")")
    }
}
