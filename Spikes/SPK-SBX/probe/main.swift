// SPK-SBX quarantine probe (M0-11i; TD-015, SPK-SBX-01, D-06, D-17). Spike code: never shipped in the app.
// Built by .github/workflows/spk-sbx.yml together with the real Apps/macOS/IYAL/WorkspaceFiles.swift, so
// "save" below is IYAL's own SafeSave. The workflow signs one copy per variant (sandbox on/off, Info.plist key,
// entitlement) and runs it on files that the runner shell made before (no quarantine mark).
//
// Usage: probe <workspace-dir>
// Prints one line per step: "<step> <file> result=<ok|errno> q=<quarantine value or none>".
import Foundation

let qName = "com.apple.quarantine"

func quarantine(_ path: String) -> String {
    let n = getxattr(path, qName, nil, 0, 0, XATTR_NOFOLLOW)
    guard n > 0 else { return "none" }
    var value = [UInt8](repeating: 0, count: n)
    let r = value.withUnsafeMutableBytes { getxattr(path, qName, $0.baseAddress, n, 0, XATTR_NOFOLLOW) }
    return r > 0 ? String(decoding: value.prefix(r), as: UTF8.self) : "none"
}

func report(_ step: String, _ path: String, _ result: String) {
    print("\(step) \((path as NSString).lastPathComponent) result=\(result) q=\(quarantine(path))")
}

let args = CommandLine.arguments
guard args.count == 2 else { print("usage: probe <workspace-dir>"); exit(2) }
let root = URL(fileURLWithPath: args[1], isDirectory: true)
let env = ProcessInfo.processInfo.environment
print("sandboxed=\(env["APP_SANDBOX_CONTAINER_ID"] != nil) container=\(env["APP_SANDBOX_CONTAINER_ID"] ?? "-")")
// Canary: a sandboxed process must not list the home folder.
let home = "/Users/\(NSUserName())"
print("canary-home-list=\((try? FileManager.default.contentsOfDirectory(atPath: home)) != nil ? "allowed" : "denied")")

func save(_ name: String, _ text: String) {
    let url = root.appendingPathComponent(name)
    do {
        try SafeSave().write(Data(text.utf8), to: url, inside: root)
        report("safesave", url.path, "ok")
    } catch {
        report("safesave", url.path, "error:\(error)")
    }
}

// 1. IYAL safe save on files made outside the sandbox (C2: xattrAdded case).
save("plain.md", "plain, saved by probe\n")
save("script.sh", "#!/bin/sh\necho spk-sbx-script-ran\n")
// 2. A file that already had a quarantine mark (as from a browser download).
save("downloaded.md", "downloaded, saved by probe\n")
// 3. A new file (IYAL path: staged copy moved into place).
save("new.md", "new file from probe\n")

// 4. In-place write: same inode, no new file (not a safe save; only to learn where the mark comes from).
let inplace = root.appendingPathComponent("inplace.md").path
if let h = FileHandle(forWritingAtPath: inplace) {
    h.truncateFile(atOffset: 0)
    h.write(Data("in place\n".utf8))
    h.closeFile()
    report("inplace", inplace, "ok")
} else {
    report("inplace", inplace, "open-failed errno=\(errno)")
}

// 5. Safe save, then try to remove the mark the save added.
save("strip.md", "strip, saved by probe\n")
let strip = root.appendingPathComponent("strip.md").path
let rr = removexattr(strip, qName, XATTR_NOFOLLOW)
report("removexattr", strip, rr == 0 ? "ok" : "errno=\(errno)")

// 6. Safe save, then set a "no quarantine" value: keep the xattr but clear the flags (0000).
save("clear.md", "clear, saved by probe\n")
let clear = root.appendingPathComponent("clear.md").path
let old = quarantine(clear)
if old != "none" {
    var parts = old.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
    parts[0] = "0000"
    let v = parts.joined(separator: ";")
    let sr = v.withCString { setxattr(clear, qName, $0, strlen($0), 0, XATTR_NOFOLLOW) }
    report("setxattr-0000", clear, sr == 0 ? "ok" : "errno=\(errno)")
} else {
    report("setxattr-0000", clear, "skipped-no-mark")
}
