// covers: AC-AI-004
// covers: AC-AI-005
// covers: AC-AI-011
// covers: AC-SEC-004
// The local model request path (AI-1): local only, never a fallback to a remote provider, bounded output, stop leaves
// nothing behind. The fake provider stands in for a model.
import Foundation
import Testing
@testable import AIPolicy

@Suite struct LocalModelPathTests {
    let prompt = AIPrompt(system: "Reply with JSON.", user: "Make the title shorter.")
    let device = AIProvider(id: "apple", name: "On-device model", endpoint: .onDevice)
    let loopback = AIProvider(id: "ollama", name: "Local program", endpoint: .network(host: "127.0.0.1", port: 11434))
    let remote = AIProvider(id: "cloud", name: "Cloud", endpoint: .network(host: "api.example.com", port: 443))

    @Test func aLocalAnswerComesBackWhole() async throws {
        let fake = FakeAIProvider(provider: device, script: .pieces(["{\"sum", "mary\":\"x\"}"]))
        let bytes = try await LocalModelRunner(model: fake).run(prompt, scope: .document)
        #expect(String(decoding: bytes, as: UTF8.self) == "{\"summary\":\"x\"}")
        #expect(fake.callCount == 1 && fake.prompts == [prompt])
    }

    @Test func aLoopbackAddressCountsAsLocalAndAnyOtherNameDoesNot() async throws {
        for (host, local) in [("127.0.0.1", true), ("127.5.6.7", true), ("::1", true), ("localhost", false),
                              ("0.0.0.0", false), ("192.168.1.5", false), ("127.0.0.1.evil.example", false), ("127.1", false)] {
            let p = AIProvider(id: "p", name: "P", endpoint: .network(host: host, port: 1))
            let fake = FakeAIProvider(provider: p, script: .pieces(["ok"]))
            do {
                _ = try await LocalModelRunner(model: fake).run(prompt, scope: .document)
                #expect(local, "\(host) must not run")
            } catch let e as AIRunError {
                #expect(!local && e == .notLocal(providerName: "P"), "\(host)")
                #expect(fake.callCount == 0, "a remote provider is never called")
            }
        }
        let okay = FakeAIProvider(provider: loopback, script: .pieces(["ok"]))
        #expect(try await LocalModelRunner(model: okay).run(prompt, scope: .document).count == 2)
    }

    @Test func aRemoteProviderIsRefusedBeforeItIsCalledWhateverTheSettings() async {
        let fake = FakeAIProvider(provider: remote, script: .pieces(["secret"]))
        await #expect(throws: AIRunError.notLocal(providerName: "Cloud")) {
            try await LocalModelRunner(model: fake).run(prompt, scope: .document)
        }
        #expect(fake.callCount == 0)
    }

    @Test func aLocalModelThatIsNotReadyStopsAndNothingGoesToARemoteProvider() async {
        let local = FakeAIProvider(provider: device, script: .pieces(["x"]))
        let remoteSpy = FakeAIProvider(provider: remote, script: .pieces(["x"]))
        await #expect(throws: AIRunError.self) {
            try await LocalModelRunner(model: local).run(prompt, scope: .document, availability: .unavailable(reason: "not installed"))
        }
        #expect(local.callCount == 0 && remoteSpy.callCount == 0)
        do { _ = try await LocalModelRunner(model: local).run(prompt, scope: .document, availability: .unavailable(reason: "not installed")) }
        catch let AIRunError.refused(reason) { #expect(reason.contains("Nothing was sent to a remote provider")) } catch { Issue.record("\(error)") }
    }

    @Test func aFailingLocalModelEndsWithAnErrorAndNoPartOfTheAnswer() async {
        let local = FakeAIProvider(provider: device, script: .failAfter(["{\"partial"], message: "model crashed\u{202E} secret path /Users/x"))
        let remoteSpy = FakeAIProvider(provider: remote, script: .pieces(["x"]))
        do { _ = try await LocalModelRunner(model: local).run(prompt, scope: .document); Issue.record("no error") }
        catch let e as AIRunError {
            #expect(e == .providerFailed)
            #expect(!e.message.contains("secret") && !e.message.contains("\u{202E}"), "what the model said is never shown (AI-1-F4)")
            #expect(e.message == "The local model could not answer. Nothing was sent to a remote provider.")
        } catch { Issue.record("\(error)") }
        #expect(remoteSpy.callCount == 0)
    }

    @Test func anAnswerPastTheLimitIsRefusedWhole() async {
        let big = FakeAIProvider(provider: device, script: .pieces(Array(repeating: String(repeating: "a", count: 400), count: 10)))
        await #expect(throws: AIRunError.outputTooLarge(limit: 1000)) {
            try await LocalModelRunner(model: big, maxOutputBytes: 1000).run(prompt, scope: .document)
        }
        #expect(LocalModelRunner.maxOutputBytes == 1024 * 1024, "the same limit as EditProposal.maxOutputBytes")
    }

    @Test func aStoppedRequestReturnsNothing() async {
        let hang = FakeAIProvider(provider: device, script: .hangAfter(["{\"half\":"]))
        let task = Task { try await LocalModelRunner(model: hang).run(prompt, scope: .document) }
        try? await Task.sleep(for: .milliseconds(50))
        task.cancel()
        do { _ = try await task.value; Issue.record("a stopped request must not return an answer") }
        catch let e as AIRunError { #expect(e == .cancelled) } catch { Issue.record("\(error)") }
    }

    @Test func aPromptThatIsTooBigIsRefusedBeforeTheModelIsCalled() async {
        let fake = FakeAIProvider(provider: device, script: .pieces(["x"]))
        let huge = AIPrompt(system: "", user: String(repeating: "a", count: LocalModelRunner.maxPromptBytes + 1))
        await #expect(throws: AIRunError.promptTooLarge(limit: LocalModelRunner.maxPromptBytes)) {
            try await LocalModelRunner(model: fake).run(huge, scope: .project)
        }
        #expect(fake.callCount == 0)
    }

    @Test func theOutputLimitCanOnlyGetSmaller() async {
        #expect(LocalModelRunner(model: FakeAIProvider(provider: device, script: .pieces([])), maxOutputBytes: 50_000_000).maxOutputBytes == 1024 * 1024)
        #expect(LocalModelRunner(model: FakeAIProvider(provider: device, script: .pieces([])), maxOutputBytes: 0).maxOutputBytes == 1)
    }

    @Test func aHugePieceIsRefusedBeforeItIsCopied() async {
        let fake = FakeAIProvider(provider: device, script: .pieces(["ok", String(repeating: "a", count: 5000)]))
        await #expect(throws: AIRunError.outputTooLarge(limit: 1000)) {
            try await LocalModelRunner(model: fake, maxOutputBytes: 1000).run(prompt, scope: .document)
        }
    }

    @Test func aModelThatGoesQuietIsStoppedByTheIdleLimit() async {
        let hang = FakeAIProvider(provider: device, script: .hangAfter(["{\"half\":"]))
        // The total limit is an hour: only the idle limit can end this request. No wall-time check (loaded machines).
        await #expect(throws: AIRunError.timedOut) {
            try await LocalModelRunner(model: hang, totalSeconds: 3600, idleSeconds: 0.15).run(prompt, scope: .document)
        }
    }

    @Test func aSlowFirstPieceGetsTheLongerFirstPieceLimit() async throws {
        // The model needs 0.3 s to load, longer than the idle limit (0.1 s) but inside the first-piece limit (120 s, so a loaded machine cannot make this test fail): the answer arrives.
        let loading = FakeAIProvider(provider: device, script: .waitThenPieces(.milliseconds(300), ["ok"]))
        let answer = try await LocalModelRunner(model: loading, totalSeconds: 3600, idleSeconds: 0.1, firstPieceSeconds: 120).run(prompt, scope: .document)
        #expect(answer == Array("ok".utf8))
    }

    @Test func aFirstPieceThatNeverComesIsStoppedByTheFirstPieceLimit() async {
        let silent = FakeAIProvider(provider: device, script: .hangAfter([]))
        await #expect(throws: AIRunError.timedOut) {
            try await LocalModelRunner(model: silent, totalSeconds: 3600, idleSeconds: 5, firstPieceSeconds: 0.15).run(prompt, scope: .document)
        }
    }

    @Test func afterTheFirstPieceTheIdleLimitCountsAgain() async {
        let hang = FakeAIProvider(provider: device, script: .hangAfter(["a"]))
        await #expect(throws: AIRunError.timedOut) {
            try await LocalModelRunner(model: hang, totalSeconds: 3600, idleSeconds: 0.15, firstPieceSeconds: 3600).run(prompt, scope: .document)
        }
    }

    @Test func theDefaultsGiveTheFirstPieceMoreTimeThanTheOthers() {
        #expect(LocalModelRunner.defaultFirstPieceSeconds > LocalModelRunner.defaultIdleSeconds)
        #expect(LocalModelRunner.defaultFirstPieceSeconds < LocalModelRunner.defaultTotalSeconds)
    }

    @Test func aModelThatNeverEndsIsStoppedByTheTotalLimitEvenWhileItTalks() async {
        let slow = FakeAIProvider(provider: device, script: .dripForever(every: .milliseconds(20), piece: "x"))
        await #expect(throws: AIRunError.timedOut) {
            try await LocalModelRunner(model: slow, totalSeconds: 0.3, idleSeconds: 5).run(prompt, scope: .document)
        }
    }

    @Test func everyErrorHasFixedWordsForThePerson() {
        let all: [AIRunError] = [.notLocal(providerName: "P\u{202E}"), .refused(reason: "r"), .providerFailed, .timedOut, .outputTooLarge(limit: 1),
                                 .promptTooLarge(limit: 1), .cancelled]
        for e in all { #expect(!e.message.isEmpty && !e.message.contains("\u{202E}")) }
    }
}
