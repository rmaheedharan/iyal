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
                                             "TERM_PROGRAM", "PWD", "OLDPWD", "IFS", "ENV", "BASH_ENV", "ZDOTDIR"]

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
    /// variables that look like secrets are hidden.
    public struct Confirmation: Sendable, Equatable {
        public var name: String
        public var commandLine: String
        public var folder: String
        public var environmentChanges: [String]
        /// A text that changes whenever anything the user confirmed changes. The app stores it with the confirmation
        /// and asks again when it differs.
        public var fingerprintText: String
    }

    public func confirmation(in context: Context) throws -> Confirmation {
        let folder = try folder(in: context)
        let line = ([command] + arguments).map { Self.displayWord($0) }.joined(separator: " ")
        let changes = environment.keys.sorted().map { key -> String in
            let value = environment[key] ?? ""
            return "\(key)=\(Self.looksLikeSecret(key) ? "(hidden)" : value)"
        }
        // The fingerprint holds the real values (a changed secret must ask again), so it is never shown.
        let fingerprint = ([name, command, String(arguments.count)] + arguments + [Self.folderKey(startFolder), folder]
            + environment.keys.sorted().map { "\($0)=\(environment[$0] ?? "")" }).joined(separator: "\u{1F}")
        return Confirmation(name: name, commandLine: line, folder: folder, environmentChanges: changes,
                            fingerprintText: fingerprint)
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
    private static func displayWord(_ word: String) -> String {
        let plain = !word.isEmpty && word.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic
            || ("0"..."9").contains($0) || "-_./=:,+@%".unicodeScalars.contains($0)) }
        return plain ? word : posixQuote(word)
    }

    private static func folderKey(_ folder: TerminalStartFolder) -> String {
        switch folder {
        case .workspaceRoot: return "workspaceRoot"
        case .documentFolder: return "documentFolder"
        case .fixed(let path): return "fixed:" + path
        }
    }
}
