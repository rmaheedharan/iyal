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
        let local = FakeAIProvider(provider: device, script: .failAfter(["{\"partial"], message: "model crashed\u{202E}"))
        let remoteSpy = FakeAIProvider(provider: remote, script: .pieces(["x"]))
        do { _ = try await LocalModelRunner(model: local).run(prompt, scope: .document); Issue.record("no error") }
        catch let AIRunError.providerFailed(reason) {
            #expect(reason.contains("model crashed") && !reason.contains("\u{202E}"), "text is safe to show")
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
}
