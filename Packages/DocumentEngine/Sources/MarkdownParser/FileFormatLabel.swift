// FR-DOC-004 (STATUS-ENC): the words the status bar shows for the format of the open file: its encoding and its line
// ending. Display only; nothing here changes a byte. Read from the `SourceModel`, which also keeps a BOM and the line
// endings when the file is saved again.
//
//   UTF-8, LF            UTF-8 with BOM, CRLF        UTF-8, CR        UTF-8, mixed line endings
//   UTF-8                (a file with no line ending at all)
//   Read only: not UTF-8 (the bytes are shown, never converted or saved over)

import Foundation

extension SourceModel {
    public var formatLabel: String {
        if case .readOnly(.notUTF8) = editability { return "Read only: not UTF-8" }
        let encoding = hasBOM ? "UTF-8 with BOM" : "UTF-8"
        switch lineEnding {
        case .none: return encoding
        case .lf: return encoding + ", LF"
        case .crlf: return encoding + ", CRLF"
        case .cr: return encoding + ", CR"
        case .mixed: return encoding + ", mixed line endings"
        }
    }
}
