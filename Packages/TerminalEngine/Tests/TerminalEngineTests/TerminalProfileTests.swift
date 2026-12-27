// covers: AC-TERM-008
// covers: AC-TERM-011
// covers: AC-TERM-018
// NEXT-07 (FR-TERM-008, FR-TERM-009): terminal launch profiles are a model and checks only. They never start a
// terminal. One test runs the generated script in /bin/sh to prove the quoting, with harmless programs.
import Foundation
import XCTest
@testable import TerminalEngine

final class TerminalProfileTests: XCTestCase {
    private let account = UserAccount(userName: "anu", homeDirectory: "/Users/anu", shell: "/bin/zsh")

    private func context(document: String? = "/work/notes", shell: String = "/bin/zsh",
                         app: [String: String] = [:]) -> TerminalProfile.Context {
        TerminalProfile.Context(workspaceRoot: "/work", documentFolder: document, shellPath: shell, account: account,
                                appEnvironment: app)
    }

    // MARK: Checks

    func testAValidProfileHasNoIssues() {
        let profile = TerminalProfile(name: "Claude", command: "claude", arguments: ["--resume"],
                                      startFolder: .fixed("/work/notes"), environment: ["EDITOR": "vim"])
        XCTAssertEqual(profile.issues(), [])
        XCTAssertTrue(profile.isValid)
    }

    func testNameChecks() {
        XCTAssertEqual(TerminalProfile(name: "  ", command: "x").issues(), [.emptyName])
        XCTAssertEqual(TerminalProfile(name: String(repeating: "a", count: 61), command: "x").issues(), [.nameTooLong])
        XCTAssertEqual(TerminalProfile(name: "a\nb", command: "x").issues(), [.nameHasControlCharacters])
        XCTAssertEqual(TerminalProfile(name: "தமிழ் கருவி", command: "x").issues(), [])
    }

    func testCommandChecks() {
        func issues(_ command: String) -> [TerminalProfileIssue] { TerminalProfile(name: "p", command: command).issues() }
        XCTAssertEqual(issues(""), [.emptyCommand])
        XCTAssertEqual(issues("claude --resume"), [.commandHasBlanks])
        XCTAssertEqual(issues("./tool"), [.commandIsRelativePath])
        XCTAssertEqual(issues("bin/tool"), [.commandIsRelativePath])
        XCTAssertEqual(issues("~/tool"), [.commandIsRelativePath])
        XCTAssertEqual(issues("-rf"), [.commandIsRelativePath])
        XCTAssertEqual(issues("a\u{0}b"), [.commandHasControlCharacters])
        XCTAssertEqual(issues("tool\n"), [.commandHasControlCharacters])
        XCTAssertEqual(issues("/Applications/My App/bin/tool"), [])     // an absolute path may hold blanks
        XCTAssertEqual(issues("opencode"), [])
    }

    func testArgumentChecks() {
        XCTAssertEqual(TerminalProfile(name: "p", command: "x", arguments: ["a\u{0}b"]).issues(), [.argumentHasNUL(index: 0)])
        XCTAssertEqual(TerminalProfile(name: "p", command: "x", arguments: ["ok", String(repeating: "a", count: 4097)]).issues(),
                       [.argumentTooLong(index: 1)])
        XCTAssertEqual(TerminalProfile(name: "p", command: "x", arguments: Array(repeating: "a", count: 65)).issues(),
                       [.tooManyArguments])
        XCTAssertEqual(TerminalProfile(name: "p", command: "x", arguments: ["with space", "'q'", "$HOME", ""]).issues(), [])
    }

    func testFolderChecks() {
        func issues(_ folder: String) -> [TerminalProfileIssue] {
            TerminalProfile(name: "p", command: "x", startFolder: .fixed(folder)).issues()
        }
        XCTAssertEqual(issues("work"), [.folderNotAbsolute])
        XCTAssertEqual(issues("/work/../etc"), [.folderHasDotDot])
        XCTAssertEqual(issues("/work/a\nb"), [.folderHasControlCharacters])
        XCTAssertEqual(issues("/work/தமிழ்"), [])
        XCTAssertEqual(TerminalProfile(name: "p", command: "x", startFolder: .workspaceRoot).issues(), [])
    }

    func testEnvironmentChecks() {
        func issues(_ env: [String: String]) -> [TerminalProfileIssue] {
            TerminalProfile(name: "p", command: "x", environment: env).issues()
        }
        XCTAssertEqual(issues(["1BAD": "x"]), [.environmentNameInvalid("1BAD")])
        XCTAssertEqual(issues(["A-B": "x"]), [.environmentNameInvalid("A-B")])
        XCTAssertEqual(issues(["IYAL_X": "x"]), [.environmentNameReserved("IYAL_X")])
        XCTAssertEqual(issues(["DYLD_INSERT_LIBRARIES": "/x"]), [.environmentNameReserved("DYLD_INSERT_LIBRARIES")])
        XCTAssertEqual(issues(["LD_PRELOAD": "/x"]), [.environmentNameReserved("LD_PRELOAD")])
        XCTAssertEqual(issues(["PATH": "/x"]), [.environmentNameReserved("PATH")])
        for name in ["SHELLOPTS", "BASHOPTS", "PS4", "PROMPT_COMMAND", "CDPATH", "GLOBIGNORE", "NODE_OPTIONS", "PYTHONSTARTUP",
                     "GIT_SSH_COMMAND", "bash_env", "ZDOTDIR"] {
            XCTAssertEqual(issues([name: "x"]), [.environmentNameReserved(name)], name)
        }
        XCTAssertEqual(issues(["home": "/x"]), [.environmentNameReserved("home")])
        XCTAssertEqual(issues(["A": "x\u{0}"]), [.environmentValueInvalid("A")])
        // A secret-looking name is a warning, not a refusal.
        let secret = TerminalProfile(name: "p", command: "x", environment: ["API_KEY": "abc"])
        XCTAssertEqual(secret.issues(), [.environmentLooksLikeSecret("API_KEY")])
        XCTAssertTrue(secret.isValid)
        XCTAssertEqual(issues(["API_KEY": ""]), [])
    }

    // MARK: Quoting

    func testPosixQuote() {
        XCTAssertEqual(TerminalProfile.posixQuote("abc"), "'abc'")
        XCTAssertEqual(TerminalProfile.posixQuote(""), "''")
        XCTAssertEqual(TerminalProfile.posixQuote("it's"), "'it'\\''s'")
        XCTAssertEqual(TerminalProfile.posixQuote("a b"), "'a b'")
        XCTAssertEqual(TerminalProfile.posixQuote("$(rm -rf ~) `x` $HOME ; &"), "'$(rm -rf ~) `x` $HOME ; &'")
        XCTAssertEqual(TerminalProfile.posixQuote("line1\nline2"), "'line1\nline2'")
        XCTAssertEqual(TerminalProfile.posixQuote("தமிழ்"), "'தமிழ்'")
    }

    func testScriptText() {
        let profile = TerminalProfile(name: "p", command: "claude", arguments: ["--resume", "a b"])
        XCTAssertEqual(profile.script, "command -v 'claude' >/dev/null 2>&1 || exit 127; exec 'claude' '--resume' 'a b'")
    }

    /// The script, run by a real /bin/sh, hands every word to the program unchanged and runs nothing extra.
    func testTheScriptPassesEveryWordUnchanged() throws {
        let words = ["it's", "a b", "$HOME", "$(echo hacked)", "`echo hacked`", "x;echo hacked", "தமிழ்", "", "*"]
        let profile = TerminalProfile(name: "p", command: "/usr/bin/printf", arguments: ["[%s]"] + words)
        let result = try run(profile.script)
        XCTAssertEqual(result.status, 0)
        XCTAssertEqual(result.output, words.map { "[\($0)]" }.joined())
    }

    func testAMissingCommandEndsWith127AndRunsNothingElse() throws {
        let profile = TerminalProfile(name: "p", command: "iyal-no-such-tool-xyz", arguments: ["$(touch /tmp/iyal-profile-should-not-exist)"])
        let result = try run(profile.script)
        XCTAssertEqual(result.status, TerminalProfile.notFoundExitStatus)
        XCTAssertFalse(FileManager.default.fileExists(atPath: "/tmp/iyal-profile-should-not-exist"))
    }

    private func run(_ script: String) throws -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    // MARK: Launch

    func testLaunchBuildsTheStartFromTheAllowListPlusTheProfileVariables() throws {
        let profile = TerminalProfile(name: "p", command: "claude", arguments: ["--resume"], startFolder: .documentFolder,
                                      environment: ["EDITOR": "vim"])
        let launch = try profile.launch(in: context(app: ["IYAL_SECRET": "s", "OPENAI_API_KEY": "k", "LANG": "ta_IN.UTF-8"]))
        XCTAssertEqual(launch.executable, "/bin/zsh")
        XCTAssertEqual(Array(launch.arguments.prefix(3)), ["zsh", "-l", "-c"])
        XCTAssertEqual(launch.arguments.last, profile.script)
        XCTAssertEqual(launch.workingDirectory, "/work/notes")
        XCTAssertEqual(launch.environment["EDITOR"], "vim")
        XCTAssertEqual(launch.environment["LANG"], "ta_IN.UTF-8")
        XCTAssertNil(launch.environment["IYAL_SECRET"])
        XCTAssertNil(launch.environment["OPENAI_API_KEY"])
        // Only the allow-list names plus the profile's own variables.
        XCTAssertTrue(Set(launch.environment.keys).subtracting(TerminalEnvironment.allowedNames).isSubset(of: ["EDITOR"]))
    }

    func testStartFolders() throws {
        let ctx = context()
        XCTAssertEqual(try TerminalProfile(name: "p", command: "x", startFolder: .workspaceRoot).launch(in: ctx).workingDirectory, "/work")
        XCTAssertEqual(try TerminalProfile(name: "p", command: "x", startFolder: .documentFolder).launch(in: ctx).workingDirectory, "/work/notes")
        XCTAssertEqual(try TerminalProfile(name: "p", command: "x", startFolder: .fixed("/tmp")).launch(in: ctx).workingDirectory, "/tmp")
    }

    func testLaunchRefusesABadProfileAndAMissingDocumentFolder() {
        XCTAssertThrowsError(try TerminalProfile(name: "", command: "x").launch(in: context())) { error in
            XCTAssertEqual(error as? TerminalProfile.LaunchError, .invalid([.emptyName]))
        }
        XCTAssertThrowsError(try TerminalProfile(name: "p", command: "x", startFolder: .documentFolder).launch(in: context(document: nil))) { error in
            XCTAssertEqual(error as? TerminalProfile.LaunchError, .noDocumentFolder)
        }
    }

    func testANonPosixLoginShellRunsTheProfileThroughZsh() throws {
        let launch = try TerminalProfile(name: "p", command: "x").launch(in: context(shell: "/opt/homebrew/bin/fish"))
        XCTAssertEqual(launch.executable, "/bin/zsh")
        XCTAssertEqual(launch.environment["SHELL"], "/opt/homebrew/bin/fish")      // the user's own shell choice is kept
        let bash = try TerminalProfile(name: "p", command: "x").launch(in: context(shell: "/bin/bash"))
        XCTAssertEqual(bash.executable, "/bin/bash")
        XCTAssertEqual(bash.arguments.first, "bash")
    }

    // MARK: Confirmation

    func testConfirmationShowsTheExactCommandFolderAndEnvironment() throws {
        let profile = TerminalProfile(name: "Claude", command: "claude", arguments: ["--model", "a b", "it's"],
                                      startFolder: .documentFolder, environment: ["EDITOR": "vim", "API_KEY": "abc123"])
        let confirmation = try profile.confirmation(in: context())
        XCTAssertEqual(confirmation.commandLine, "claude --model 'a b' 'it'\\''s'")
        XCTAssertEqual(confirmation.folder, "/work/notes")
        XCTAssertEqual(confirmation.environmentChanges, ["API_KEY=(hidden)", "EDITOR=vim"])
        XCTAssertFalse(confirmation.environmentChanges.joined().contains("abc123"))
    }

    func testTheFingerprintChangesWhenAnythingConfirmedChanges() throws {
        let base = TerminalProfile(name: "p", command: "claude", arguments: ["a"], environment: ["X": "1"])
        let text = try base.confirmation(in: context()).fingerprint
        XCTAssertEqual(try base.confirmation(in: context()).fingerprint, text)
        var changed = base; changed.arguments = ["b"]
        XCTAssertNotEqual(try changed.confirmation(in: context()).fingerprint, text)
        changed = base; changed.command = "opencode"
        XCTAssertNotEqual(try changed.confirmation(in: context()).fingerprint, text)
        changed = base; changed.environment = ["X": "2"]
        XCTAssertNotEqual(try changed.confirmation(in: context()).fingerprint, text)
        changed = base; changed.startFolder = .fixed("/tmp")
        XCTAssertNotEqual(try changed.confirmation(in: context()).fingerprint, text)
        // The same folder reached another way (document folder that equals the root) still differs by its kind.
        changed = base; changed.startFolder = .documentFolder
        XCTAssertNotEqual(try changed.confirmation(in: context()).fingerprint, text)
        // A changed secret asks again, though it is hidden on screen.
        let secretA = TerminalProfile(name: "p", command: "x", environment: ["TOKEN": "a"])
        let secretB = TerminalProfile(name: "p", command: "x", environment: ["TOKEN": "b"])
        XCTAssertNotEqual(try secretA.confirmation(in: context()).fingerprint, try secretB.confirmation(in: context()).fingerprint)
    }

    func testProfilesSurviveJSON() throws {
        let profile = TerminalProfile(name: "தமிழ்", command: "claude", arguments: ["a", "b c"], startFolder: .fixed("/tmp"),
                                      environment: ["EDITOR": "vim"])
        let data = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(TerminalProfile.self, from: data), profile)
    }

    // MARK: Yazhini review of fdb6524

    func testSHA256KnownAnswers() {
        XCTAssertEqual(SHA256.hex([]), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(SHA256.hex(Array("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(SHA256.hex(Array("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq".utf8)),
                       "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1")
        XCTAssertEqual(SHA256.hex(Array(repeating: UInt8(ascii: "a"), count: 1_000_000)),
                       "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0")
    }

    func testTheFingerprintIsAHashAndHoldsNoSecretText() throws {
        let secret = TerminalProfile(name: "p", command: "x", environment: ["TOKEN": "hunter2-very-secret"])
        let fingerprint = try secret.confirmation(in: context()).fingerprint
        XCTAssertEqual(fingerprint.count, 64)
        XCTAssertNil(fingerprint.range(of: "[^0-9a-f]", options: .regularExpression))
        XCTAssertFalse(fingerprint.contains("hunter2"))
    }

    func testDifferentProfilesNeverShareAFingerprint() throws {
        func fingerprint(_ profile: TerminalProfile) throws -> String { try profile.confirmation(in: context()).fingerprint }
        // The old separator (U+001F) inside arguments and values cannot make two profiles look the same.
        let a = TerminalProfile(name: "p", command: "x", arguments: ["a\u{1F}b"])
        let b = TerminalProfile(name: "p", command: "x", arguments: ["a", "b"])
        XCTAssertNotEqual(try fingerprint(a), try fingerprint(b))
        let c = TerminalProfile(name: "p", command: "x", environment: ["A": "1\u{1F}B=2"])
        let d = TerminalProfile(name: "p", command: "x", environment: ["A": "1", "B": "2"])
        XCTAssertNotEqual(try fingerprint(c), try fingerprint(d))
        // A shifted boundary between fields, and the argument count.
        XCTAssertNotEqual(try fingerprint(TerminalProfile(name: "p", command: "x", arguments: ["ab", "c"])),
                          try fingerprint(TerminalProfile(name: "p", command: "x", arguments: ["a", "bc"])))
        XCTAssertNotEqual(try fingerprint(TerminalProfile(name: "p", command: "x", arguments: [""])),
                          try fingerprint(TerminalProfile(name: "p", command: "x", arguments: [])))
        XCTAssertNotEqual(try fingerprint(TerminalProfile(name: "p", command: "x", environment: ["A": ""])),
                          try fingerprint(TerminalProfile(name: "p", command: "x")))
        // Name, command and arguments cannot trade places.
        XCTAssertNotEqual(try fingerprint(TerminalProfile(name: "p", command: "x", arguments: ["y"])),
                          try fingerprint(TerminalProfile(name: "p", command: "y", arguments: ["x"])))
        // Tamil text is counted in bytes, so different text never matches.
        XCTAssertNotEqual(try fingerprint(TerminalProfile(name: "தமிழ்", command: "x")), try fingerprint(TerminalProfile(name: "தமிழ", command: "x")))
    }

    func testConfirmationFailsForAnInvalidProfile() {
        XCTAssertThrowsError(try TerminalProfile(name: "", command: "x").confirmation(in: context())) { error in
            XCTAssertEqual(error as? TerminalProfile.LaunchError, .invalid([.emptyName]))
        }
        XCTAssertThrowsError(try TerminalProfile(name: "p", command: "x", environment: ["PATH": "/x"]).confirmation(in: context()))
    }

    func testTheConfirmationShowsControlAndDirectionCharactersAsText() throws {
        let profile = TerminalProfile(name: "p", command: "x", arguments: ["a\nb", "evil\u{202E}gnp.exe", "t\u{2066}x"],
                                      startFolder: .fixed("/work/a\u{200F}b"), environment: ["E": "v\u{7}w"])
        let confirmation = try profile.confirmation(in: context())
        XCTAssertEqual(confirmation.commandLine, "x 'a\\u{A}b' 'evil\\u{202E}gnp.exe' 't\\u{2066}x'")
        XCTAssertEqual(confirmation.folder, "/work/a\\u{200F}b")
        XCTAssertEqual(confirmation.environmentChanges, ["E=v\\u{7}w"])
        for text in [confirmation.commandLine, confirmation.folder] + confirmation.environmentChanges {
            XCTAssertFalse(text.unicodeScalars.contains { $0.value < 0x20 || (0x202A...0x202E).contains($0.value) || $0.value == 0x200F })
        }
    }

    func testBackslashesAndInvisibleCharactersAreWrittenOut() throws {
        let profile = TerminalProfile(name: "p", command: "x", arguments: ["a\\u{A}b", "z\u{200B}w", "\u{FEFF}x", "l\u{2028}m", "p\u{2029}q", "s\u{AD}t"])
        let line = try profile.confirmation(in: context()).commandLine
        // A typed backslash is doubled, so it cannot pass for an escape the app wrote.
        XCTAssertEqual(line, "x 'a\\\\u{A}b' 'z\\u{200B}w' '\\u{FEFF}x' 'l\\u{2028}m' 'p\\u{2029}q' 's\\u{AD}t'")
        let invisible: Set<UInt32> = [0x200B, 0xFEFF, 0x2028, 0x2029, 0xAD]
        XCTAssertFalse(line.unicodeScalars.contains { invisible.contains($0.value) })
        XCTAssertEqual(TerminalProfile.visible("C:\\dir"), "C:\\\\dir")
    }
}
