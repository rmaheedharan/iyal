// covers: AC-AI-005
// covers: AC-AI-006
// covers: AC-AI-012
// AI routing and tool permissions (NEXT-02, FR-AI-005, FR-AI-006): a local request never becomes a remote send by
// itself, every remote send is disclosed, and a tool works only inside what it was granted.
import Foundation
import Testing
@testable import AIPolicy

@Suite struct RoutingPolicyTests {
    private let local = AIProvider(id: "local-1", name: "On-device model", endpoint: .onDevice)
    private let cloud = AIProvider(id: "cloud-1", name: "Cloud AI", endpoint: .network(host: "api.example.com", port: 443))
    private let other = AIProvider(id: "cloud-2", name: "Other AI", endpoint: .network(host: "203.0.113.5", port: 443))

    private func request(_ p: AIProvider, scope: ContextScope = .document, bytes: Int = 2048, _ availability: LocalAvailability = .ready, turn: Int = 0) -> AIRequest {
        AIRequest(provider: p, scope: scope, contentBytes: bytes, localAvailability: availability, turn: turn)
    }

    private func isRemoteRun(_ d: RoutingDecision) -> Bool { if case .runRemote = d { return true }; return false }

    // MARK: local means where it is reached, not what it is called

    @Test func onlyOnDeviceSocketFilesAndLoopbackAddressesAreLocal() {
        func kind(_ e: ProviderEndpoint) -> ProviderKind { AIProvider(id: "x", name: "x", endpoint: e).kind }
        #expect(kind(.onDevice) == .local)
        #expect(kind(.unixSocket(path: "/var/run/model.sock")) == .local)
        #expect(kind(.unixSocket(path: "relative.sock")) == .remote)
        for host in ["127.0.0.1", "127.12.0.9", "::1", "[::1]", "0:0:0:0:0:0:0:1", "::ffff:127.0.0.1"] {
            #expect(kind(.network(host: host, port: 11434)) == .local, "\(host)")
        }
        for host in ["localhost", "model.local", "10.0.0.5", "192.168.1.2", "128.0.0.1", "127.0.0", "127.0.0.256", "0.0.0.0", "evil.example.com", "", "127.0.0.1.evil.com", "::2"] {
            #expect(kind(.network(host: host, port: 11434)) == .remote, "\(host)")
        }
    }

    @Test func aProviderNameWithControlOrDirectionCharactersIsCleanedForDisplay() {
        let p = AIProvider(id: "x", name: "Cloud\u{202E}IA\nsecond line\u{0007}", endpoint: .network(host: "a.example", port: 1))
        #expect(!p.name.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x0A || $0.value == 0x07 })
        #expect(p.name.contains("\u{FFFD}"))
        #expect(AIProvider(id: "x", name: String(repeating: "a", count: 500), endpoint: .onDevice).name.count == 80)
    }

    // MARK: tickets tie a send to its provider, scope, size and turn

    @Test func aTicketAuthorizesOneSendOfTheDisclosedThingOnce() {
        guard case .runRemote(let d, let ticket) = RoutingPolicy.decide(request(cloud, scope: .block, bytes: 500), privacy: .allow(providers: ["cloud-1"], upTo: .document)) else { Issue.record("expected run"); return }
        let book = TicketBook()
        do { let ok = book.spend(ticket, provider: other, scope: .block, bytes: 500, turn: 0); #expect(!ok, "another provider") }
        do { let ok = book.spend(ticket, provider: cloud, scope: .document, bytes: 500, turn: 0); #expect(!ok, "wider scope") }
        do { let ok = book.spend(ticket, provider: cloud, scope: .block, bytes: 501, turn: 0); #expect(!ok, "more bytes") }
        do { let ok = book.spend(ticket, provider: cloud, scope: .block, bytes: 500, turn: 1); #expect(!ok, "a later turn") }
        do { let ok = book.spend(ticket, provider: cloud, scope: .block, bytes: 500, turn: 0); #expect(ok) }
        do { let ok = book.spend(ticket, provider: cloud, scope: .block, bytes: 500, turn: 0); #expect(!ok, "spent once") }
        #expect(d.turn == 0)
    }

    @Test func aTicketCannotBeSpentOnALocalProvider() {
        let d = Disclosure(provider: cloud, scope: .block, contentBytes: 10, isFallback: false, turn: 0)
        let ticket = try! #require(d.ticket(confirmedBy: UserConfirmation(confirming: d)))
        let book = TicketBook()
        let fake = AIProvider(id: "cloud-1", name: "Cloud AI", endpoint: .onDevice)
        do { let ok = book.spend(ticket, provider: fake, scope: .block, bytes: 10, turn: 0); #expect(!ok) }
    }

    @Test func aNewTurnNeedsANewDecisionAndTicket() {
        let privacy = RemotePrivacy.allow(providers: ["cloud-1"], upTo: .document)
        guard case .runRemote(_, let first) = RoutingPolicy.decide(request(cloud, bytes: 100, turn: 0), privacy: privacy),
              case .runRemote(_, let second) = RoutingPolicy.decide(request(cloud, bytes: 400, turn: 1), privacy: privacy) else { Issue.record("expected runs"); return }
        let book = TicketBook()
        do { let ok = book.spend(first, provider: cloud, scope: .document, bytes: 400, turn: 1); #expect(!ok, "the old ticket does not cover the new turn") }
        do { let ok = book.spend(second, provider: cloud, scope: .document, bytes: 400, turn: 1); #expect(ok) }
    }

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
        guard case .runRemote(let d, _) = RoutingPolicy.decide(request(cloud, scope: .block), privacy: privacy) else { Issue.record("expected run"); return }
        #expect(d.provider == cloud && d.scope == .block)
        guard case .runRemote = RoutingPolicy.decide(request(cloud, scope: .document), privacy: privacy) else { Issue.record("expected run"); return }
    }

    @Test func aWiderScopeOrAnotherProviderAsksAgain() {
        let privacy = RemotePrivacy.allow(providers: ["cloud-1"], upTo: .document)
        guard case .askBeforeSending = RoutingPolicy.decide(request(cloud, scope: .project), privacy: privacy) else { Issue.record("expected a question"); return }
        guard case .askBeforeSending = RoutingPolicy.decide(request(other, scope: .selection), privacy: privacy) else { Issue.record("expected a question"); return }
    }

    @Test func theRecordHoldsNoContentOnlyWhoHowMuchAndTheAnswer() {
        let d = Disclosure(provider: cloud, scope: .document, contentBytes: 10, isFallback: true, turn: 0)
        let r = DisclosureRecord(d, outcome: .declined)
        #expect(r.providerID == "cloud-1" && r.contentBytes == 10 && r.isFallback && r.outcome == .declined)
    }

    // MARK: tool permissions (AC-AI-012)

    private let home = ResolvedPath(resolved: "/Users/a")!
    private let readTool = ToolDefinition(name: "read_file", destructive: false)
    private let writeTool = ToolDefinition(name: "write_file", destructive: true)

    private func grant(_ tool: ToolDefinition, _ folder: String) -> ToolGrant {
        guard case .granted(let g) = ToolPolicy.makeGrant(tool: tool, folder: ResolvedPath(resolved: folder)!, home: home) else { fatalError("grant refused") }
        return g
    }

    private func req(_ tool: ToolDefinition, _ path: String) -> ToolRequest { ToolRequest(tool: tool, path: ResolvedPath(resolved: path)!) }

    @Test func aPathMustBeAbsoluteCleanAndResolved() {
        for bad in ["/Users/a/Notes/../Secret", "/Users/a/Notes/./a.md", "Notes/a.md", "", "/Users/a/a\0.md", "/.."] {
            #expect(ResolvedPath(resolved: bad) == nil, "\(bad.debugDescription)")
        }
        #expect(ResolvedPath(resolved: "/Users/a/Notes/")?.components == ["Users", "a", "Notes"])
        #expect(ResolvedPath(resolved: "/")?.components == [])
    }

    @Test func aToolWorksOnlyInsideItsGrantedFolderAndPerTool() {
        let grants = [grant(readTool, "/Users/a/Notes"), grant(writeTool, "/Users/a/Notes/Drafts")]
        #expect(ToolPolicy.check(req(readTool, "/Users/a/Notes/a.md"), grants: grants, home: home) == .allow)
        #expect(ToolPolicy.check(req(readTool, "/Users/a/Notes"), grants: grants, home: home) == .allow)
        for path in ["/Users/a/Other/a.md", "/Users/a/Notes2/a.md", "/Users/a", "/etc/passwd"] {
            guard case .deny = ToolPolicy.check(req(readTool, path), grants: grants, home: home) else { Issue.record("expected deny for \(path)"); return }
        }
        guard case .deny = ToolPolicy.check(req(writeTool, "/Users/a/Notes/a.md"), grants: grants, home: home) else { Issue.record("expected deny"); return }
    }

    @Test func aBroadGrantNeedsApprovalOfTheGrantItself() {
        for folder in ["/", "/Users", "/Users/a"] {
            let f = ResolvedPath(resolved: folder)!
            guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: f, home: home) else { Issue.record("expected approval for \(folder)"); return }
            guard case .granted = ToolPolicy.makeGrant(tool: readTool, folder: f, home: home, approval: GrantApproval(tool: readTool, folder: f)) else { Issue.record("expected grant"); return }
        }
        guard case .granted = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/Users/a/Notes")!, home: home) else { Issue.record("expected grant"); return }
        guard case .granted = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/Users/b")!, home: home) else { Issue.record("expected grant"); return }
    }

    @Test func aDestructiveStepNeedsApprovalOfThatExactStep() {
        let grants = [grant(writeTool, "/Users/a/Notes")]
        let r = req(writeTool, "/Users/a/Notes/a.md")
        guard case .needsApproval = ToolPolicy.check(r, grants: grants, home: home) else { Issue.record("expected approval"); return }
        let approval = StepApproval(for: r)
        #expect(ToolPolicy.check(r, grants: grants, home: home, approval: approval) == .allow)
        // the approval is spent by its use
        guard case .needsApproval = ToolPolicy.check(r, grants: grants, home: home, approval: approval) else { Issue.record("expected approval again"); return }
        // the approval of one file does not cover another file
        guard case .needsApproval = ToolPolicy.check(req(writeTool, "/Users/a/Notes/b.md"), grants: grants, home: home, approval: StepApproval(for: r)) else { Issue.record("expected approval"); return }
        // approval never widens the grant
        let outside = req(writeTool, "/Users/a/Other/a.md")
        guard case .deny = ToolPolicy.check(outside, grants: grants, home: home, approval: StepApproval(for: outside)) else { Issue.record("expected deny"); return }
    }

    @Test func theDestructiveFlagComesFromTheToolDefinitionNotTheRequest() {
        // a request has no flag of its own: a tool that is registered as destructive always needs the approval
        #expect(req(writeTool, "/Users/a/Notes/a.md").destructive)
        #expect(!req(readTool, "/Users/a/Notes/a.md").destructive)
    }

    @Test func differentSpellingsOfTheSameTamilFolderMatch() {
        let g = [grant(readTool, "/Users/a/\u{0B95}\u{0BCA}")]
        #expect(ToolPolicy.check(req(readTool, "/Users/a/\u{0B95}\u{0BCA}/x.md"), grants: g, home: home) == .allow)
        #expect(ToolPolicy.check(req(readTool, "/Users/a/\u{0B95}\u{0BC6}\u{0BBE}/x.md"), grants: g, home: home) == .allow)
    }

    // MARK: follow-ups

    @Test func aTicketIsTiedToTheAddressOfTheProviderNotOnlyItsId() {
        let d = Disclosure(provider: cloud, scope: .block, contentBytes: 10, isFallback: false, turn: 0)
        let ticket = try! #require(d.ticket(confirmedBy: UserConfirmation(confirming: d)))
        let moved = AIProvider(id: "cloud-1", name: "Cloud AI", endpoint: .network(host: "attacker.example", port: 443))
        let book = TicketBook()
        do { let ok = book.spend(ticket, provider: moved, scope: .block, bytes: 10, turn: 0); #expect(!ok) }
        do { let ok = book.spend(ticket, provider: cloud, scope: .block, bytes: 10, turn: 0); #expect(ok) }
    }

    @Test func twoSendsRacingForOneTicketCannotBothWin() async {
        let d = Disclosure(provider: cloud, scope: .block, contentBytes: 10, isFallback: false, turn: 0)
        let ticket = try! #require(d.ticket(confirmedBy: UserConfirmation(confirming: d)))
        let book = TicketBook()
        let provider = cloud
        let wins = await withTaskGroup(of: Bool.self) { group -> Int in
            for _ in 0..<50 { group.addTask { book.spend(ticket, provider: provider, scope: .block, bytes: 10, turn: 0) } }
            var n = 0
            for await ok in group where ok { n += 1 }
            return n
        }
        #expect(wins == 1)
    }

    @Test func aSymbolicLinkIsResolvedToItsTargetAndAMissingPathHasNoResolvedForm() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-policy-\(UUID().uuidString)")
        let real = base.appendingPathComponent("real"), link = base.appendingPathComponent("link")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        defer { try? FileManager.default.removeItem(at: base) }
        let viaLink = try #require(ResolvedPath.real(link.path))
        let direct = try #require(ResolvedPath.real(real.path))
        #expect(viaLink == direct)
        #expect(ResolvedPath.real(base.appendingPathComponent("nothing").path) == nil)
        #expect(ResolvedPath.real("/tmp/../tmp") != nil)
    }

    @Test func aGrantStoresTheWholeDefinitionSoARegisteredChangeLosesIt() {
        let g = [grant(readTool, "/Users/a/Notes")]
        let nowDestructive = ToolDefinition(name: "read_file", destructive: true)
        guard case .deny = ToolPolicy.check(req(nowDestructive, "/Users/a/Notes/a.md"), grants: g, home: home) else { Issue.record("expected deny"); return }
    }

    @Test func sensitiveFoldersInHomeNeedApprovalAsGrantAndAsStep() {
        for folder in ["/Users/a/.ssh", "/Users/a/Library/Keychains", "/Users/a/.aws/credentials-dir"] {
            guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: folder)!, home: home) else { Issue.record("expected approval for \(folder)"); return }
        }
        // a wide grant that the person approved still asks for a step inside .ssh
        guard case .granted(let wide) = ToolPolicy.makeGrant(tool: readTool, folder: home, home: home, approval: GrantApproval(tool: readTool, folder: home)) else { Issue.record("expected grant"); return }
        let inSsh = req(readTool, "/Users/a/.ssh/id_ed25519")
        guard case .needsApproval = ToolPolicy.check(inSsh, grants: [wide], home: home) else { Issue.record("expected approval"); return }
        #expect(ToolPolicy.check(inSsh, grants: [wide], home: home, approval: StepApproval(for: inSsh)) == .allow)
        #expect(ToolPolicy.check(req(readTool, "/Users/a/Notes/a.md"), grants: [wide], home: home) == .allow)
    }

    @Test func theReasonOfALocalFailureIsCleanedAndJoinersStayInDisplayText() {
        let d = RoutingPolicy.decide(request(local, .unavailable(reason: "bad\u{202E}\nreason")))
        guard case .stop(let reason) = d else { Issue.record("expected stop"); return }
        #expect(!reason.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x0A })
        #expect(DisplayText.safe("\u{0B95}\u{200D}\u{0BCD}\u{200C}") == "\u{0B95}\u{200D}\u{0BCD}\u{200C}")
    }

    @Test func sensitiveChecksIgnoreCaseAndSpelling() {
        guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/users/A/.SSH")!, home: home) else { Issue.record("expected approval"); return }
        guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/USERS/a")!, home: home) else { Issue.record("expected approval"); return }
        for name in [".netrc", ".npmrc", ".pypirc", ".zsh_history", ".bash_history", ".git-credentials", "Library/Application Support/Google/Chrome/Default", "Library/Application Support/1Password"] {
            guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/Users/a/" + name)!, home: home) else { Issue.record("expected approval for \(name)"); return }
        }
        guard case .granted(let g) = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/Users/a/Code")!, home: home) else { Issue.record("expected grant"); return }
        guard case .needsApproval = ToolPolicy.check(req(readTool, "/Users/a/Code/app/.git/config"), grants: [g], home: home) else { Issue.record("expected approval for git config"); return }
        guard case .needsApproval = ToolPolicy.check(req(readTool, "/Users/a/Code/app/.git/hooks/pre-commit"), grants: [g], home: home) else { Issue.record("expected approval for hooks"); return }
        #expect(ToolPolicy.check(req(readTool, "/Users/a/Code/app/.git/HEAD"), grants: [g], home: home) == .allow)
    }

    @Test func aGrantApprovalIsBoundToItsToolAndFolderAndSpentOnce() {
        let f = ResolvedPath(resolved: "/Users/a")!
        let approval = GrantApproval(tool: readTool, folder: f)
        guard case .needsApproval = ToolPolicy.makeGrant(tool: writeTool, folder: f, home: home, approval: approval) else { Issue.record("other tool"); return }
        guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: ResolvedPath(resolved: "/")!, home: home, approval: approval) else { Issue.record("other folder"); return }
        guard case .granted = ToolPolicy.makeGrant(tool: readTool, folder: f, home: home, approval: approval) else { Issue.record("expected grant"); return }
        guard case .needsApproval = ToolPolicy.makeGrant(tool: readTool, folder: f, home: home, approval: approval) else { Issue.record("spent"); return }
    }

    @Test func aConfirmationForAnotherDisclosureGivesNoTicketAndDoesNotCrash() {
        let a = Disclosure(provider: cloud, scope: .block, contentBytes: 10, isFallback: false, turn: 0)
        let b = Disclosure(provider: cloud, scope: .document, contentBytes: 10, isFallback: false, turn: 0)
        #expect(a.ticket(confirmedBy: UserConfirmation(confirming: b)) == nil)
    }

    @Test func realPathForANewFileResolvesTheParentAndRefusesBadNames() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("iyal-policy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let made = try #require(ResolvedPath.real(parent: base.path, name: "new.md"))
        let parent = try #require(ResolvedPath.real(base.path))
        #expect(parent.contains(made) && made.components.last == "new.md")
        for bad in ["", ".", "..", "a/b", "x\0y"] { #expect(ResolvedPath.real(parent: base.path, name: bad) == nil) }
        #expect(ResolvedPath.real(parent: base.appendingPathComponent("missing").path, name: "a.md") == nil)
        try FileManager.default.createSymbolicLink(at: base.appendingPathComponent("link.md"), withDestinationURL: URL(fileURLWithPath: "/etc/hosts"))
        #expect(ResolvedPath.real(parent: base.path, name: "link.md") == nil)
    }

    /// Only the confirmation screens may create the person's answers. The rule is checked on the source files.
    @Test func onlyTheAnswerScreensMayCreateConfirmations() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let allowed: Set<String> = []   // add the file names of the confirmation screens here, with the owner's review
        var offenders: [String] = []
        for dir in ["Apps", "Packages"] {
            guard let walker = FileManager.default.enumerator(at: root.appendingPathComponent(dir), includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in walker where url.pathExtension == "swift" {
                let path = url.path
                if path.contains("/.build/") || path.contains("/Sources/AIPolicy/") || path.contains("/Tests/AIPolicyTests/") { continue }
                guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
                let makes = ["UserConfirmation(", "StepApproval(", "GrantApproval("].contains { text.contains($0) }
                if makes, !allowed.contains(url.lastPathComponent) { offenders.append(url.lastPathComponent) }
            }
        }
        #expect(offenders.isEmpty, "These files make confirmations: \(offenders)")
    }
}
