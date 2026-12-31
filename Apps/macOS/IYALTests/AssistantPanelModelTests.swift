// covers: AC-AI-003
// covers: AC-AI-004
// covers: AC-AI-007
// covers: AC-AI-008
// covers: AC-AI-011
import XCTest
@testable import IYAL

@MainActor
final class AssistantPanelModelTests: XCTestCase {
    private func ready(_ provider: FakeAssistantProvider = FakeAssistantProvider()) async -> AssistantPanelModel {
        let model = AssistantPanelModel(provider: provider)
        await model.checkAvailability()
        return model
    }

    func testTheIdentityLineAlwaysSaysOnThisMacAndLocal() async {
        let model = AssistantPanelModel(provider: FakeAssistantProvider(state: .ready(modelName: "Tamil 3B")))
        XCTAssertEqual(model.identityLine, "Checking local model\u{2026}")
        await model.checkAvailability()
        XCTAssertEqual(model.identityLine, "On this Mac \u{00B7} local model \u{00B7} Tamil 3B")
        let plain = await ready()
        XCTAssertEqual(plain.identityLine, "On this Mac \u{00B7} local model")
        let none = await ready(FakeAssistantProvider(state: .unavailable(reason: "no model is downloaded")))
        XCTAssertEqual(none.identityLine, "No local model")
        XCTAssertEqual(none.card, .unavailable(reason: "no model is downloaded"))
        XCTAssertEqual(none.card.message, "The local model is not available: no model is downloaded. Nothing was sent.")
        XCTAssertFalse(none.canSend(contextBytes: 10), "no model, no send")
    }

    func testTheSizeIsInBytesOrKBRoundedUp() {
        XCTAssertEqual(AssistantText.size(bytes: 1), "1 byte")
        XCTAssertEqual(AssistantText.size(bytes: 900), "900 bytes")
        XCTAssertEqual(AssistantText.size(bytes: 1024), "1.0 KB")
        XCTAssertEqual(AssistantText.size(bytes: 1025), "1.1 KB", "rounded up, never less than is sent")
        XCTAssertEqual(AssistantText.size(bytes: 5 * 1024 * 1024), "5.0 MB")
        XCTAssertEqual(AssistantText.contextLine(scope: .selection, bytes: 1229),
                       "Sends: the selection \u{00B7} 1.3 KB \u{00B7} to the model on this Mac")
        XCTAssertEqual("தமிழ்".utf8.count, 15, "a Tamil word is counted in bytes, not characters")
        XCTAssertTrue(AssistantText.contextLine(scope: .document, bytes: nil).hasPrefix("Sends: nothing"))
    }

    func testSendNeedsAPromptAKnownSizeInsideTheLimitAndNoRunningRequest() async {
        let model = await ready()
        XCTAssertFalse(model.canSend(contextBytes: 100), "an empty prompt")
        model.prompt = "  \n "
        XCTAssertFalse(model.canSend(contextBytes: 100), "a blank prompt")
        model.prompt = "Fix typos"
        XCTAssertTrue(model.canSend(contextBytes: 100))
        XCTAssertFalse(model.canSend(contextBytes: nil))
        XCTAssertFalse(model.canSend(contextBytes: 0))
        XCTAssertFalse(model.canSend(contextBytes: AssistantText.maxContextBytes + 1))
        XCTAssertEqual(model.sendHint(contextBytes: nil), "Open a file to ask for changes.")
        model.scope = .selection
        XCTAssertEqual(model.sendHint(contextBytes: nil), "Nothing is selected.", "the picker stays on Selection when the selection is cleared")
        model.scope = .document
        XCTAssertTrue(model.sendHint(contextBytes: 6 * 1024 * 1024)?.hasPrefix("This is too large to send (6.0 MB, limit 5.0 MB).") == true)
        XCTAssertNil(model.sendHint(contextBytes: 100))
        model.scope = .project
        XCTAssertFalse(model.canSend(contextBytes: 100), "Project is not available yet")
        model.scope = .block
        XCTAssertFalse(model.canSend(contextBytes: 100), "Block comes with its own size later")
        model.scope = .selection
        XCTAssertTrue(model.canSend(contextBytes: 100))
        XCTAssertEqual(model.toggleTitle, "Show Assistant")
        model.isShown = true
        XCTAssertEqual(model.toggleTitle, "Hide Assistant")
    }

    func testAnAnswerBecomesAProposalCardAndNothingIsChanged() async {
        let model = await ready()
        model.prompt = "Fix typos"
        model.send(contextBytes: 100)
        XCTAssertTrue(model.isBusy)
        XCTAssertEqual(model.prompt, "", "the prompt moves into the conversation")
        XCTAssertFalse(model.canSend(contextBytes: 100), "one request at a time")
        XCTAssertEqual(model.messages.map(\.role), [.you])
        await model.waitUntilIdle()
        XCTAssertFalse(model.isBusy)
        XCTAssertEqual(model.card, .proposal(summary: "Fixes two typing mistakes.", count: 2))
        XCTAssertTrue(model.card.message.hasSuffix("2 changes in this document. Nothing has changed yet."))
        XCTAssertEqual(model.messages.map(\.role), [.you, .assistant])
        XCTAssertTrue(model.hasWaitingProposal)
        XCTAssertEqual(model.announcement, "2 changes proposed. Review Changes is available")
    }

    func testRejectLeavesNothingWaiting() async {
        let model = await ready()
        model.prompt = "x"; model.send(contextBytes: 5); await model.waitUntilIdle()
        model.reject()
        XCTAssertEqual(model.card, .rejected)
        XCTAssertEqual(model.card.message, "Rejected. Nothing was changed.")
        XCTAssertFalse(model.hasWaitingProposal)
    }

    func testStopThrowsTheAnswerAway() async {
        let model = await ready(FakeAssistantProvider(delay: .milliseconds(300)))
        model.prompt = "x"; model.send(contextBytes: 5)
        model.stop()
        XCTAssertFalse(model.isBusy)
        XCTAssertEqual(model.card, .stopped)
        XCTAssertEqual(model.card.message, "Stopped. Nothing was changed.")
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(model.card, .stopped, "a late answer never turns up")
        XCTAssertEqual(model.messages.map(\.role), [.you], "the prompt stays so it can be sent again")
    }

    func testEveryFailureSaysNothingWasChangedAndNeverOffersAnotherProvider() async {
        let kinds: [AssistantFailureKind] = [.localModelStopped, .unusableAnswer, .didNotFit, .unsafeCharacters]
        for kind in kinds {
            let model = await ready(FakeAssistantProvider(result: .failure(AssistantFailure(kind: kind)), delay: .milliseconds(1)))
            model.prompt = "x"; model.send(contextBytes: 5); await model.waitUntilIdle()
            XCTAssertEqual(model.card, .failed(kind))
            XCTAssertTrue(model.card.isFailure)
            let words = model.card.message.lowercased()
            XCTAssertTrue(words.contains("not changed") || words.contains("nothing was changed"), words)
            XCTAssertFalse(words.contains("cloud") || words.contains("remote") || words.contains("try again with"), words)
            XCTAssertFalse(model.hasWaitingProposal)
        }
    }

    func testAnAnswerWithNoChangesIsUnusable() async {
        let model = await ready(FakeAssistantProvider(result: .success(.changes(summary: "x", count: 0)), delay: .milliseconds(1)))
        model.prompt = "x"; model.send(contextBytes: 5); await model.waitUntilIdle()
        XCTAssertEqual(model.card, .failed(.unusableAnswer))
    }

    func testNewConversationClearsEverythingAndStopsARequest() async {
        let model = await ready(FakeAssistantProvider(delay: .milliseconds(300)))
        model.prompt = "x"; model.send(contextBytes: 5)
        model.newConversation()
        XCTAssertFalse(model.isBusy)
        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertEqual(model.card, .none)
        try? await Task.sleep(for: .milliseconds(500))
        XCTAssertTrue(model.messages.isEmpty, "the stopped answer does not come back")
        XCTAssertEqual(model.card, .none)
    }

    func testCheckAgainClearsTheUnavailableCard() async {
        let model = await ready(FakeAssistantProvider(state: .unavailable(reason: "x")))
        XCTAssertTrue(model.card.isFailure)
        let again = AssistantPanelModel(provider: FakeAssistantProvider())
        await again.checkAvailability()
        XCTAssertEqual(again.card, .none)
    }

    func testTryAgainSendsTheLastPromptAfterAFailureOrAStop() async {
        let failing = await ready(FakeAssistantProvider(result: .failure(AssistantFailure(kind: .localModelStopped)), delay: .milliseconds(1)))
        XCTAssertFalse(failing.canRetry, "nothing to send again yet")
        failing.prompt = "Fix typos"; failing.send(contextBytes: 5); await failing.waitUntilIdle()
        XCTAssertTrue(failing.canRetry)
        failing.retry(contextBytes: 5)
        XCTAssertTrue(failing.isBusy)
        XCTAssertEqual(failing.messages.map(\.text), ["Fix typos", "Fix typos"])
        await failing.waitUntilIdle()

        let slow = await ready(FakeAssistantProvider(delay: .milliseconds(300)))
        slow.prompt = "Shorten"; slow.send(contextBytes: 5); slow.stop()
        XCTAssertTrue(slow.canRetry, "Send Again after a stop")
        slow.retry(contextBytes: 5)
        XCTAssertTrue(slow.isBusy)
        await slow.waitUntilIdle()
        XCTAssertEqual(slow.card, .proposal(summary: "Fixes two typing mistakes.", count: 2))
        XCTAssertFalse(slow.canRetry, "a waiting proposal is not retried")
    }

    func testNoRetryForNoModelOrWithoutASize() async {
        let none = await ready(FakeAssistantProvider(state: .unavailable(reason: "x")))
        XCTAssertFalse(none.canRetry)
        let model = await ready(FakeAssistantProvider(result: .failure(AssistantFailure(kind: .didNotFit)), delay: .milliseconds(1)))
        model.prompt = "x"; model.send(contextBytes: 5); await model.waitUntilIdle()
        model.retry(contextBytes: nil)
        XCTAssertFalse(model.isBusy)
        model.retry(contextBytes: AssistantText.maxContextBytes + 1)
        XCTAssertFalse(model.isBusy)
    }

    func testAPromptOverTheEngineLimitDisablesSendAndSaysSo() async {
        let model = await ready(FakeAssistantProvider(result: .failure(AssistantFailure(kind: .didNotFit)), delay: .milliseconds(1)))
        model.prompt = String(repeating: "a", count: AssistantText.maxPromptBytes)
        XCTAssertTrue(model.canSend(contextBytes: 5))
        XCTAssertNil(model.sendHint(contextBytes: 5))
        model.prompt += "a"
        XCTAssertFalse(model.canSend(contextBytes: 5))
        XCTAssertEqual(model.sendHint(contextBytes: 5), "The prompt is too long (19.6 KB, limit 19.6 KB).")
        model.send(contextBytes: 5)
        XCTAssertFalse(model.isBusy)
        // Tamil letters are 3 bytes each: the limit is in bytes, not characters.
        model.prompt = String(repeating: "\u{0BA4}", count: AssistantText.maxPromptBytes / 3 + 1)
        XCTAssertTrue(model.isPromptTooLong)
    }

    func testAReadOnlyFileDisablesSendAndSaysSo() async {
        let model = await ready(FakeAssistantProvider(result: .failure(AssistantFailure(kind: .didNotFit)), delay: .milliseconds(1)))
        model.prompt = "Fix typos"
        XCTAssertTrue(model.canSend(contextBytes: 5))
        model.documentIsReadOnly = true
        XCTAssertFalse(model.canSend(contextBytes: 5))
        XCTAssertEqual(model.sendHint(contextBytes: 5), "This file is read only.")
        model.send(contextBytes: 5)
        XCTAssertFalse(model.isBusy)
        model.documentIsReadOnly = false
        XCTAssertTrue(model.canSend(contextBytes: 5))
    }

    func testElapsedTimeShowsAfterTenSecondsInStepsOfFive() {
        let start = Date(timeIntervalSince1970: 1000)
        func text(_ seconds: Double) -> String? { AssistantText.elapsed(since: start, now: start.addingTimeInterval(seconds)) }
        XCTAssertNil(text(0))
        XCTAssertNil(text(9.9))
        XCTAssertEqual(text(10), "10 s")
        XCTAssertEqual(text(14.9), "10 s")
        XCTAssertEqual(text(15), "15 s")
        XCTAssertEqual(text(62), "60 s")
    }

    func testNewConversationFromTheMenuAsksOnlyWhenChangesWait() async {
        let model = await ready(FakeAssistantProvider(delay: .milliseconds(1)))
        model.prompt = "x"; model.send(contextBytes: 5); await model.waitUntilIdle()
        XCTAssertTrue(model.hasWaitingProposal)
        model.requestNewConversation()
        XCTAssertTrue(model.askToDiscard, "asks first")
        XCTAssertFalse(model.messages.isEmpty, "nothing is thrown away before the answer")
        model.askToDiscard = false
        model.reject()
        model.requestNewConversation()
        XCTAssertFalse(model.askToDiscard)
        XCTAssertTrue(model.messages.isEmpty)
        XCTAssertFalse(model.canRetry, "the old prompt is gone")
    }

    func testBusySinceIsSetWhileRunningAndClearedAfter() async {
        let model = await ready(FakeAssistantProvider(delay: .milliseconds(20)))
        XCTAssertNil(model.busySince)
        model.prompt = "x"; model.send(contextBytes: 5)
        XCTAssertNotNil(model.busySince)
        await model.waitUntilIdle()
        XCTAssertNil(model.busySince)
    }

    func testThePanelWidthStaysBetweenTheMinimumAndHalfTheWindow() {
        XCTAssertEqual(AssistantLayout.clamp(320, window: 1200), 320)
        XCTAssertEqual(AssistantLayout.clamp(100, window: 1200), 260)
        XCTAssertEqual(AssistantLayout.clamp(900, window: 1200), 600)
        XCTAssertEqual(AssistantLayout.clamp(320, window: 400), 260, "a small window keeps the minimum")
        XCTAssertEqual(AssistantLayout.clamp(.nan, window: 1200), 320)
        XCTAssertEqual(AssistantLayout.clamp(.infinity, window: 1200), 320)
    }

    func testAHiddenPanelWithAWaitingAnswerShowsADotAndSaysSo() async {
        let model = await ready(FakeAssistantProvider(delay: .milliseconds(1)))
        XCTAssertFalse(model.showsToolbarDot)
        model.prompt = "x"; model.send(contextBytes: 5); await model.waitUntilIdle()
        XCTAssertFalse(model.isShown)
        XCTAssertTrue(model.showsToolbarDot)
        XCTAssertEqual(model.toolbarValue, "1 proposal waiting")
        model.isShown = true
        XCTAssertFalse(model.showsToolbarDot, "an open panel shows the card, not the dot")
        XCTAssertEqual(model.toolbarValue, "")
    }
}
