// CORE-T2: what the terminal starts and with which environment (FR-TERM-001..003; AC-TERM-001, 011).
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
import Foundation

/// One program start in a PTY: the shell (or, in tests, any program).
public struct ShellLaunch: Sendable, Equatable {
    /// Absolute path of the executable (never looked up in PATH).
    public var executable: String
    /// argv, starting with argv[0] (for a login shell "-zsh").
    public var arguments: [String]
    /// The complete child environment. It is built from an allow-list, never copied from the app (SPK-TERM-F2).
    public var environment: [String: String]
    /// Working folder of the new process (the workspace root, UXC-TERM-01 A01/A02).
    public var workingDirectory: String

    public init(executable: String, arguments: [String], environment: [String: String], workingDirectory: String) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
    }

    /// The fallback shell offered by UXC-TERM-01 S06 ("Use /bin/zsh").
    public static let fallbackShell = "/bin/zsh"

    /// The user's login shell as a login shell (argv[0] starts with "-", like Terminal.app), in `folder`.
    /// `shellPath` overrides the account's shell (S06 "Use /bin/zsh").
    public static func loginShell(in folder: String, shellPath: String? = nil,
                                  account: UserAccount = .current,
                                  appEnvironment: [String: String] = ProcessInfo.processInfo.environment) -> ShellLaunch {
        let shell = shellPath ?? account.shell ?? fallbackShell
        let name = (shell as NSString).lastPathComponent
        return ShellLaunch(executable: shell, arguments: ["-" + name],
                           environment: TerminalEnvironment.build(account: account, shell: shell,
                                                                  appEnvironment: appEnvironment),
                           workingDirectory: folder)
    }

    /// Display name of the shell ("zsh"), used for the tab and the identity strip (UXC-TERM-01 L04, L05).
    public var shellName: String { (executable as NSString).lastPathComponent }

    /// NUL-terminated C strings for argv/envp, made before fork (the child must not allocate).
    func cStrings() -> (argv: [UnsafeMutablePointer<CChar>?], envp: [UnsafeMutablePointer<CChar>?]) {
        let argv = arguments.map { strdup($0) } + [nil]
        let envp = environment.keys.sorted().map { strdup("\($0)=\(environment[$0]!)") } + [nil]
        return (argv, envp)
    }
}

/// The user account facts the terminal needs. Read from the account database (getpwuid), not from HOME, because
/// inside the App Sandbox HOME is the app container.
public struct UserAccount: Sendable, Equatable {
    public var userName: String?
    public var homeDirectory: String?
    public var shell: String?

    public init(userName: String?, homeDirectory: String?, shell: String?) {
        self.userName = userName
        self.homeDirectory = homeDirectory
        self.shell = shell
    }

    public static var current: UserAccount {
        guard let pw = getpwuid(getuid()) else { return UserAccount(userName: nil, homeDirectory: nil, shell: nil) }
        func s(_ p: UnsafeMutablePointer<CChar>?) -> String? {
            guard let p else { return nil }
            let v = String(cString: p)
            return v.isEmpty ? nil : v
        }
        return UserAccount(userName: s(pw.pointee.pw_name), homeDirectory: s(pw.pointee.pw_dir), shell: s(pw.pointee.pw_shell))
    }
}

/// The child environment, from an explicit allow-list (SPK-TERM-01, SPK-TERM-F2, TSEC rules):
/// no IYAL_* variable, no provider key, no token and no other app variable ever reaches the shell.
public enum TerminalEnvironment {
    /// Names copied from the app environment when present. Everything else is dropped.
    /// SSH_AUTH_SOCK is a socket path (not a secret) and lets `git` over ssh use the user's agent, as in Terminal.app.
    public static let passThrough: [String] = ["LANG", "LC_ALL", "LC_CTYPE", "TMPDIR", "SSH_AUTH_SOCK"]
    /// The fixed PATH before the login shell's own profile (path_helper on macOS) extends it.
    public static let defaultPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    public static func build(account: UserAccount, shell: String, appEnvironment: [String: String]) -> [String: String] {
        var env: [String: String] = [:]
        for name in passThrough {
            if let value = appEnvironment[name], !value.isEmpty { env[name] = value }
        }
        if let home = account.homeDirectory { env["HOME"] = home }
        if let user = account.userName {
            env["USER"] = user
            env["LOGNAME"] = user
        }
        env["SHELL"] = shell
        env["PATH"] = defaultPath
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["TERM_PROGRAM"] = "IYAL"
        return env
    }

    /// The names that may ever appear in a child environment (tests check every start against this list).
    public static let allowedNames: Set<String> = Set(passThrough + ["HOME", "USER", "LOGNAME", "SHELL", "PATH", "TERM",
                                                                     "COLORTERM", "TERM_PROGRAM"])
}
