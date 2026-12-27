// covers: AC-AI-005
// covers: AC-AI-006
// covers: AC-AI-012
// AI routing and tool permissions (NEXT-02, FR-AI-005, FR-AI-006): a local request never becomes a remote send by
// itself, every remote send is disclosed, and a tool works only inside what it was granted.
import Foundation
import Testing
@testable import AIPolicy

@Suite struct RoutingPolicyTests {
    private let local = AIProvider(id: "local-1", name: "On-device model", kind: .local)
    private let cloud = AIProvider(id: "cloud-1", name: "Cloud AI", kind: .remote)
    private let other = AIProvider(id: "cloud-2", name: "Other AI", kind: .remote)

    private func request(_ p: AIProvider, scope: ContextScope = .document, bytes: Int = 2048, _ availability: LocalAvailability = .ready) -> AIRequest {
        AIRequest(provider: p, scope: scope, contentBytes: bytes, localAvailability: availability)
    }

    private func isRemoteRun(_ d: RoutingDecision) -> Bool { if case .runRemote = d { return true }; return false }

    // MARK: local never falls back by itself (AC-AI-005)

    @Test func aReadyLocalModelRunsLocallyWhateverTheSettings() {
        for privacy in [RemotePrivacy.never, .askEachTime, .allow(providers: ["cloud-1"], upTo: .project)] {
            #expect(RoutingPolicy.decide(request(local), privacy: privacy, fallback: .offer(cloud)) == .runLocal)
        }
    }

    @Test func everyLocalFailureEndsInStopOrAskNeverInARemoteRun() {
        let failures: [LocalAvailability] = [.unavailable(reason: "the model is not downloaded"), .unknown]
        let privacies: [RemotePrivacy] = [.never, .askEachTime, .allow(providers: ["cloud-1", "cloud-2"], upTo: .project)]
        let fallbacks: [LocalFallback] = [.stop, .offer(cloud), .offer(local)]
        for failure in failures {
            for privacy in privacies {
                for fallback in fallbacks {
                    for scope in ContextScope.allCases {
                        let d = RoutingPolicy.decide(request(local, scope: scope, failure), privacy: privacy, fallback: fallback)
                        #expect(!isRemoteRun(d), "\(failure) \(privacy) \(fallback) \(scope)")
                        #expect(d != .runLocal)
                    }
                }
            }
        }
    }

    @Test func theDefaultsStopAndExplainWithoutSendingAnything() {
        let d = RoutingPolicy.decide(request(local, .unavailable(reason: "no memory")))
        guard case .stop(let reason) = d else { Issue.record("expected stop"); return }
        #expect(reason.contains("not available: no memory"))
        #expect(reason.contains("Nothing was sent to a remote provider."))
        guard case .stop = RoutingPolicy.decide(request(local, .unknown)) else { Issue.record("expected stop"); return }
    }

    @Test func aConfiguredFallbackOnlyOffersAndTheDisclosureSaysItIsAFallback() {
        let d = RoutingPolicy.decide(request(local, scope: .selection, bytes: 300, .unknown), fallback: .offer(cloud))
        guard case .askBeforeSending(let disclosure) = d else { Issue.record("expected a question"); return }
        #expect(disclosure.provider == cloud && disclosure.scope == .selection && disclosure.isFallback)
        #expect(disclosure.message == "The local model is not available. Send the selection (300 bytes) to Cloud AI, a remote provider?")
    }

    @Test func aFallbackToAProviderThatIsNotRemoteOrWithSendingTurnedOffStops() {
        #expect(RoutingPolicy.decide(request(local, .unknown), fallback: .offer(local)) == .stop(reason: "The local model On-device model is not ready. Nothing was sent to a remote provider."))
        guard case .stop = RoutingPolicy.decide(request(local, .unknown), privacy: .never, fallback: .offer(cloud)) else { Issue.record("expected stop"); return }
    }

    // MARK: remote disclosure (AC-AI-006)

    @Test func theDefaultAsksBeforeEverySendToARemoteProvider() {
        let d = RoutingPolicy.decide(request(cloud, scope: .project, bytes: 5 * 1024 * 1024))
        guard case .askBeforeSending(let disclosure) = d else { Issue.record("expected a question"); return }
        #expect(disclosure.message == "Send the whole project (5120 KB) to Cloud AI, a remote provider?")
        #expect(!disclosure.isFallback)
    }

    @Test func neverMeansNothingIsSentAndTheUserIsTold() {
        guard case .stop(let reason) = RoutingPolicy.decide(request(cloud), privacy: .never) else { Issue.record("expected stop"); return }
        #expect(reason.contains("turned off"))
    }

    @Test func anAllowedProviderUpToAScopeRunsAndStillCarriesTheDisclosure() {
        let privacy = RemotePrivacy.allow(providers: ["cloud-1"], upTo: .document)
        guard case .runRemote(let d) = RoutingPolicy.decide(request(cloud, scope: .block), privacy: privacy) else { Issue.record("expected run"); return }
        #expect(d.provider == cloud && d.scope == .block)
        guard case .runRemote = RoutingPolicy.decide(request(cloud, scope: .document), privacy: privacy) else { Issue.record("expected run"); return }
    }

    @Test func aWiderScopeOrAnotherProviderAsksAgain() {
        let privacy = RemotePrivacy.allow(providers: ["cloud-1"], upTo: .document)
        guard case .askBeforeSending = RoutingPolicy.decide(request(cloud, scope: .project), privacy: privacy) else { Issue.record("expected a question"); return }
        guard case .askBeforeSending = RoutingPolicy.decide(request(other, scope: .selection), privacy: privacy) else { Issue.record("expected a question"); return }
    }

    @Test func theRecordHoldsNoContentOnlyWhoHowMuchAndTheAnswer() {
        let d = Disclosure(provider: cloud, scope: .document, contentBytes: 10, isFallback: true)
        let r = DisclosureRecord(d, outcome: .declined)
        #expect(r.providerID == "cloud-1" && r.contentBytes == 10 && r.isFallback && r.outcome == .declined)
    }

    // MARK: tool permissions (AC-AI-012)

    private let grants = [ToolGrant(tool: "write_file", folder: "/Users/a/Notes"), ToolGrant(tool: "read_file", folder: "/Users/a/Notes/")]

    @Test func aToolWorksOnlyInsideItsGrantedFolder() {
        #expect(ToolPolicy.check(ToolRequest(tool: "read_file", path: "/Users/a/Notes/a.md", destructive: false), grants: grants) == .allow)
        #expect(ToolPolicy.check(ToolRequest(tool: "read_file", path: "/Users/a/Notes", destructive: false), grants: grants) == .allow)
        for path in ["/Users/a/Other/a.md", "/Users/a/Notes2/a.md", "/Users/a", "/etc/passwd"] {
            guard case .deny = ToolPolicy.check(ToolRequest(tool: "read_file", path: path, destructive: false), grants: grants) else { Issue.record("expected deny for \(path)"); return }
        }
    }

    @Test func aGrantIsPerToolAndPathsWithDotPartsOrRelativePathsAreRefused() {
        guard case .deny = ToolPolicy.check(ToolRequest(tool: "delete_file", path: "/Users/a/Notes/a.md", destructive: true), grants: grants) else { Issue.record("expected deny"); return }
        for path in ["/Users/a/Notes/../Secret/a.md", "/Users/a/Notes/./a.md", "Notes/a.md", "", "/Users/a/Notes/a\0.md"] {
            guard case .deny = ToolPolicy.check(ToolRequest(tool: "read_file", path: path, destructive: false), grants: grants) else { Issue.record("expected deny for \(path.debugDescription)"); return }
        }
    }

    @Test func aDestructiveStepNeedsApprovalOfThatStepEvenInsideAGrantedFolder() {
        let r = ToolRequest(tool: "write_file", path: "/Users/a/Notes/a.md", destructive: true)
        guard case .needsApproval = ToolPolicy.check(r, grants: grants) else { Issue.record("expected approval"); return }
        #expect(ToolPolicy.check(r, grants: grants, approved: true) == .allow)
        // approval never widens the grant
        let outside = ToolRequest(tool: "write_file", path: "/Users/a/Other/a.md", destructive: true)
        guard case .deny = ToolPolicy.check(outside, grants: grants, approved: true) else { Issue.record("expected deny"); return }
    }

    @Test func differentSpellingsOfTheSameTamilFolderMatch() {
        let g = [ToolGrant(tool: "read_file", folder: "/Users/a/\u{0B95}\u{0BCA}")]
        let r = ToolRequest(tool: "read_file", path: "/Users/a/\u{0B95}\u{0BCA}/x.md", destructive: false)
        #expect(ToolPolicy.check(r, grants: g) == .allow)
        let nfd = ToolRequest(tool: "read_file", path: "/Users/a/\u{0B95}\u{0BC6}\u{0BBE}/x.md", destructive: false)
        #expect(ToolPolicy.check(nfd, grants: g) == .allow)
    }
}
