// SPK-TERM-02 Swift import check (spike only; built by run-probe.sh with swiftc, no package manifest). Writes VT bytes with Tamil text and reads the screen back as plain
// text, the path a VoiceOver text element would use. Prints "SWIFT-IMPORT PASS" or "SWIFT-IMPORT FAIL".
import Foundation
import GhosttyVt

var terminal: GhosttyTerminal?
guard ghostty_terminal_new(nil, &terminal, 40, 4) == GHOSTTY_SUCCESS, let terminal else {
    print("SWIFT-IMPORT FAIL terminal_new"); exit(1)
}
let bytes = Array("\u{1b}[1mIYAL\u{1b}[0m இயல் 中\r\n".utf8)
bytes.withUnsafeBufferPointer { ghostty_terminal_vt_write(terminal, $0.baseAddress, $0.count) }

var formatter: GhosttyFormatter?
guard ghostty_formatter_terminal_new(nil, &formatter, terminal) == GHOSTTY_SUCCESS, let formatter else {
    print("SWIFT-IMPORT FAIL formatter_new"); exit(1)
}
var buf: UnsafeMutablePointer<UInt8>?
var len = 0
guard ghostty_formatter_format_alloc(formatter, nil, &buf, &len) == GHOSTTY_SUCCESS, let buf else {
    print("SWIFT-IMPORT FAIL format"); exit(1)
}
let text = String(decoding: UnsafeBufferPointer(start: buf, count: len), as: UTF8.self)
ghostty_free(nil, buf, len)
ghostty_formatter_free(formatter)
ghostty_terminal_free(terminal)
let version = String(cString: ghostty_version())
print(text.contains("IYAL இயல் 中") ? "SWIFT-IMPORT PASS version=\(version) text=\(text.trimmingCharacters(in: .whitespacesAndNewlines))" : "SWIFT-IMPORT FAIL text=\(text)")
