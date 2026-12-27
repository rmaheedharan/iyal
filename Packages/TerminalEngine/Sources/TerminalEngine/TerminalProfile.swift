// NEXT-07 (FR-TERM-008, FR-TERM-009; AC-TERM-008, AC-TERM-018, AC-TERM-011): terminal launch profiles. A profile is a
// name, a command, its arguments, where the terminal starts and a few extra environment variables. This file is
// the model and the checks only. It never starts a program, never reads the disk and never looks in PATH: the app does
// that, after the user confirmed the profile (AC-TERM-018).
//
// The command is never put into a shell string by hand: every word is quoted for POSIX `sh` (`posixQuote`), and the
// program that runs is the user's login shell with `-l -c 'exec ...'`, so the user's PATH (path_helper, ~/.zprofile)
// finds tools such as `claude` or `opencode` (the app cannot know that PATH). A missing tool ends with status 127
// (`notFoundExitStatus`); the app reports it. Nothing is installed or substituted (AC-TERM-008).
import Foundation

/// Where a terminal starts (FR-TERM-009).
public enum TerminalStartFolder: Sendable, Equatable, Codable {
    case workspaceRoot
    case documentFolder
    /// An absolute folder chosen by the user.
    case fixed(String)
}

/// Why a profile was refused, or what to look at (`isBlocking` false).
public enum TerminalProfileIssue: Sendable, Equatable {
    case emptyName
    case nameTooLong
    case nameHasControlCharacters
    case emptyCommand
    case commandHasControlCharacters
    /// A bare command with a blank in it (`claude --resume`): the arguments belong in the argument list.
    case commandHasBlanks
    /// A path that is not absolute and not a bare name (`./tool`, `bin/tool`, `~/tool`).
    case commandIsRelativePath
    case tooManyArguments
    case argumentTooLong(index: Int)
    case argumentHasNUL(index: Int)
    case folderNotAbsolute
    case folderHasControlCharacters
    case folderHasDotDot
    case environmentNameInvalid(String)
    /// A name the app sets itself, or that changes how programs load code (`IYAL_*`, `DYLD_*`, `LD_*`, HOME, ...).
    case environmentNameReserved(String)
    case environmentValueInvalid(String)
    case tooManyEnvironmentVariables
    /// A variable that looks like a secret (`*_KEY`, `*TOKEN*`, ...) with a value in the profile. A warning only: secrets
    /// belong in the OS credential store, not in a profile (FR-TERM P2, "safe secret handling").
    case environmentLooksLikeSecret(String)

    public var isBlocking: Bool {
        if case .environmentLooksLikeSecret = self { return false }
        return true
    }
}

public struct TerminalProfile: Sendable, Equatable, Codable {
    public var name: String
    /// A bare program name (`claude`) or an absolute path (`/opt/tools/bin/tool`).
    public var command: String
    public var arguments: [String]
    public var startFolder: TerminalStartFolder
    /// Extra variables for this profile only, on top of the terminal's own allow-list (`TerminalEnvironment`).
    public var environment: [String: String]

    public init(name: String, command: String, arguments: [String] = [], startFolder: TerminalStartFolder = .workspaceRoot,
                environment: [String: String] = [:]) {
        self.name = name
        self.command = command
        self.arguments = arguments
        self.startFolder = startFolder
        self.environment = environment
    }

    public static let maxNameLength = 60
    public static let maxArguments = 64
    public static let maxArgumentLength = 4096
    public static let maxEnvironmentVariables = 32
    public static let maxEnvironmentValueLength = 8192
    /// The exit status of a login shell that cannot find the command.
    public static let notFoundExitStatus: Int32 = 127

    /// Names a profile may not set: the terminal builds these itself (`TerminalEnvironment`), or they change how
    /// programs load code.
    static let reservedNames: Set<String> = ["HOME", "USER", "LOGNAME", "SHELL", "PATH", "TERM", "COLORTERM",
                                             "TERM_PROGRAM", "PWD", "OLDPWD", "IFS", "ENV", "BASH_ENV", "ZDOTDIR",
                                             // Variables that make a shell or a tool run code or change its behaviour.
                                             "SHELLOPTS", "BASHOPTS", "PS4", "PROMPT_COMMAND", "CDPATH", "GLOBIGNORE",
                                             "NODE_OPTIONS", "PYTHONSTARTUP", "GIT_SSH_COMMAND"]

    // MARK: Checks

    /// All the problems of the profile, in a fixed order. Empty means it may be shown to the user for confirmation.
    public func issues() -> [TerminalProfileIssue] {
        var found: [TerminalProfileIssue] = []
        let trimmedName = name.trimmingCharacters(in: .whitespaces)
        if trimmedName.isEmpty { found.append(.emptyName) }
        if name.count > Self.maxNameLength { found.append(.nameTooLong) }
        if Self.hasControl(name) { found.append(.nameHasControlCharacters) }

        if command.isEmpty { found.append(.emptyCommand) }
        else if Self.hasControl(command) { found.append(.commandHasControlCharacters) }
        else if command.hasPrefix("/") { /* an absolute path may hold blanks */ }
        else if command.contains("/") || command.hasPrefix("~") || command.hasPrefix("-") { found.append(.commandIsRelativePath) }
        else if command.contains(" ") || command.contains("\t") { found.append(.commandHasBlanks) }

        if arguments.count > Self.maxArguments { found.append(.tooManyArguments) }
        for (index, argument) in arguments.enumerated() {
            if argument.utf8.count > Self.maxArgumentLength { found.append(.argumentTooLong(index: index)) }
            if argument.unicodeScalars.contains("\0") { found.append(.argumentHasNUL(index: index)) }
        }

        if case .fixed(let folder) = startFolder {
            if !folder.hasPrefix("/") { found.append(.folderNotAbsolute) }
            if Self.hasControl(folder) { found.append(.folderHasControlCharacters) }
            if folder.split(separator: "/").contains("..") { found.append(.folderHasDotDot) }
        }

        if environment.count > Self.maxEnvironmentVariables { found.append(.tooManyEnvironmentVariables) }
        for key in environment.keys.sorted() {
            let value = environment[key] ?? ""
            if !Self.isValidVariableName(key) { found.append(.environmentNameInvalid(key)); continue }
            if Self.isReserved(key) { found.append(.environmentNameReserved(key)) }
            if value.unicodeScalars.contains("\0") || value.utf8.count > Self.maxEnvironmentValueLength {
                found.append(.environmentValueInvalid(key))
            }
            if !value.isEmpty, Self.looksLikeSecret(key) { found.append(.environmentLooksLikeSecret(key)) }
        }
        return found
    }

    /// True when there is no blocking issue.
    public var isValid: Bool { !issues().contains { $0.isBlocking } }

    // MARK: Quoting

    /// One word for `sh`: always in single quotes, a quote inside becomes `'\''`. Nothing is expanded in single quotes.
    public static func posixQuote(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// `command -v 'claude' >/dev/null 2>&1 || exit 127; exec 'claude' '--resume'`: the script the login shell runs. The
    /// command is looked up first, so a missing tool ends with `notFoundExitStatus` and nothing else runs.
    var script: String {
        let words = ([command] + arguments).map(Self.posixQuote).joined(separator: " ")
        return "command -v \(Self.posixQuote(command)) >/dev/null 2>&1 || exit \(Self.notFoundExitStatus); exec \(words)"
    }

    /// Shells whose `-l -c 'script'` takes POSIX quoting. For any other login shell (fish, nushell, ...) the profile runs
    /// through /bin/zsh instead, only to find the program: the terminal's own shell choice is not changed.
    static let posixShells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh"]

    static func launcher(for shellPath: String) -> String {
        posixShells.contains((shellPath as NSString).lastPathComponent) ? shellPath : ShellLaunch.fallbackShell
    }

    // MARK: Launch

    /// What the app needs to start the profile.
    public struct Context: Sendable {
        public var workspaceRoot: String
        public var documentFolder: String?
        public var shellPath: String
        public var account: UserAccount
        public var appEnvironment: [String: String]

        public init(workspaceRoot: String, documentFolder: String?, shellPath: String? = nil,
                    account: UserAccount = .current,
                    appEnvironment: [String: String] = ProcessInfo.processInfo.environment) {
            self.workspaceRoot = workspaceRoot
            self.documentFolder = documentFolder
            self.account = account
            self.shellPath = shellPath ?? account.shell ?? ShellLaunch.fallbackShell
            self.appEnvironment = appEnvironment
        }
    }

    public enum LaunchError: Error, Sendable, Equatable {
        case invalid([TerminalProfileIssue])
        /// The profile asks for the document folder, but no document is open.
        case noDocumentFolder
    }

    /// The folder the terminal starts in.
    public func folder(in context: Context) throws -> String {
        switch startFolder {
        case .workspaceRoot: return context.workspaceRoot
        case .documentFolder:
            guard let folder = context.documentFolder else { throw LaunchError.noDocumentFolder }
            return folder
        case .fixed(let folder): return folder
        }
    }

    /// The start for the PTY service. Throws instead of starting something half right. It does not check that the
    /// command exists: the login shell does that and ends with `notFoundExitStatus`.
    public func launch(in context: Context) throws -> ShellLaunch {
        let blocking = issues().filter(\.isBlocking)
        guard blocking.isEmpty else { throw LaunchError.invalid(blocking) }
        let folder = try folder(in: context)
        var environment = TerminalEnvironment.build(account: context.account, shell: context.shellPath,
                                                    appEnvironment: context.appEnvironment)
        for (key, value) in self.environment { environment[key] = value }
        let launcher = Self.launcher(for: context.shellPath)
        let shellName = (launcher as NSString).lastPathComponent
        return ShellLaunch(executable: launcher, arguments: [shellName, "-l", "-c", script],
                           environment: environment, workingDirectory: folder)
    }

    // MARK: Confirmation (AC-TERM-018)

    /// What the user sees before the first run: the exact command, the folder and the environment changes. Values of
    /// variables that look like secrets are hidden. Control and direction-changing characters are shown as `\u{...}`,
    /// so the text on screen is the text that runs.
    public struct Confirmation: Sendable, Equatable {
        public var name: String
        public var commandLine: String
        public var folder: String
        public var environmentChanges: [String]
        /// SHA-256 (hex) of everything the user confirmed, with a length in front of every field, so two different
        /// profiles never give the same text. The app stores this with the confirmation and asks again when it
        /// differs. It holds no secret text.
        public var fingerprint: String
    }

    /// Fails for a profile with a blocking issue: nothing is confirmed that could not be started.
    public func confirmation(in context: Context) throws -> Confirmation {
        let blocking = issues().filter(\.isBlocking)
        guard blocking.isEmpty else { throw LaunchError.invalid(blocking) }
        let folder = try folder(in: context)
        let line = ([command] + arguments).map { Self.displayWord($0) }.joined(separator: " ")
        let changes = environment.keys.sorted().map { key -> String in
            let value = environment[key] ?? ""
            return "\(Self.visible(key))=\(Self.looksLikeSecret(key) ? "(hidden)" : Self.visible(value))"
        }
        // Every field is written as `<byte length>:<bytes>`, so no value can run into the next field. The counts are
        // part of it too (an extra argument or variable always changes the text).
        var fields: [String] = [name, command, String(arguments.count)]
        fields += arguments
        fields += [Self.folderKey(startFolder), folder, String(environment.count)]
        for key in environment.keys.sorted() { fields += [key, environment[key] ?? ""] }
        let canonical = fields.map { "\($0.utf8.count):\($0)" }.joined(separator: "|")
        return Confirmation(name: Self.visible(name), commandLine: line, folder: Self.visible(folder), environmentChanges: changes,
                            fingerprint: SHA256.hex(Array(canonical.utf8)))
    }

    // MARK: Helpers

    private static func hasControl(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    static func isValidVariableName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first == "_" || (first.isASCII && first.properties.isAlphabetic) else {
            return false
        }
        return name.unicodeScalars.allSatisfy { $0 == "_" || ($0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0))) }
    }

    static func isReserved(_ name: String) -> Bool {
        let upper = name.uppercased()
        return reservedNames.contains(upper) || upper.hasPrefix("IYAL_") || upper.hasPrefix("DYLD_") || upper.hasPrefix("LD_")
            || upper.hasPrefix("BASH_FUNC_")
    }

    static func looksLikeSecret(_ name: String) -> Bool {
        let upper = name.uppercased()
        return ["KEY", "TOKEN", "SECRET", "PASSWORD", "PASSWD", "CREDENTIAL"].contains { upper.contains($0) }
    }

    /// A word for the confirmation text: plain when it is safe, else quoted, so the user sees what `sh` receives.
    /// Control and direction-changing characters are shown as `\u{...}`.
    private static func displayWord(_ word: String) -> String {
        let plain = !word.isEmpty && word.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic
            || ("0"..."9").contains($0) || "-_./=:,+@%".unicodeScalars.contains($0)) }
        return plain ? word : posixQuote(visible(word))
    }

    /// The text with control characters and the bidirectional controls (U+061C, U+200E/F, U+202A-202E, U+2066-2069) written
    /// out, so they cannot hide or reorder what the user reads.
    static func visible(_ text: String) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if scalar == "\\" { out += "\\\\"; continue }
            let hidden = v < 0x20 || v == 0x7F || (0x80...0x9F).contains(v) || v == 0x00AD || v == 0x061C || v == 0x180E
                || (0x200B...0x200F).contains(v) || (0x2028...0x202E).contains(v) || v == 0x2060
                || (0x2066...0x2069).contains(v) || v == 0xFEFF
            if hidden { out += "\\u{" + String(v, radix: 16, uppercase: true) + "}" } else { out.unicodeScalars.append(scalar) }
        }
        return out
    }

    private static func folderKey(_ folder: TerminalStartFolder) -> String {
        switch folder {
        case .workspaceRoot: return "workspaceRoot"
        case .documentFolder: return "documentFolder"
        case .fixed(let path): return "fixed:" + path
        }
    }
}

/// SHA-256 (FIPS 180-4), small and portable: CryptoKit is not on every platform this model is tested on.
enum SHA256 {
    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hex(_ message: [UInt8]) -> String {
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var data = message
        data.append(0x80)
        while data.count % 64 != 56 { data.append(0) }
        let bitLength = UInt64(message.count) &* 8
        for shift in stride(from: 56, through: 0, by: -8) { data.append(UInt8((bitLength >> UInt64(shift)) & 0xFF)) }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        for chunk in stride(from: 0, to: data.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = UInt32(data[j]) << 24 | UInt32(data[j + 1]) << 16 | UInt32(data[j + 2]) << 8 | UInt32(data[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], hh = h[7]
            for i in 0..<64 {
                let s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)
                let ch = (e & f) ^ (~e & g)
                let t1 = hh &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)
                let maj = (a & b) ^ (a & c) ^ (b & c)
                let t2 = s0 &+ maj
                hh = g; g = f; f = e; e = d &+ t1; d = c; c = b; b = a; a = t1 &+ t2
            }
            h[0] = h[0] &+ a; h[1] = h[1] &+ b; h[2] = h[2] &+ c; h[3] = h[3] &+ d
            h[4] = h[4] &+ e; h[5] = h[5] &+ f; h[6] = h[6] &+ g; h[7] = h[7] &+ hh
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }
}
