// covers: AC-DOC-007 (partial: the mapper never claims bytes it cannot prove, so unknown constructs stay opaque)
import Testing
@testable import MarkdownParser

/// DR-K8-PARSER-003 / ADR7-C5: the labelled 200-document corpus of SPK-MD-05, run as a unit test of the product
/// package. Hand-written rows check every node's span (exact, start only, or the opaque reason); generated rows
/// check that every top-level block maps exactly. macOS is the reference (ADR7-C5-ORACLE).
@Suite struct CorpusTests {
    @Test func corpusOf200DocumentsPasses() {
        let rep = runCorpus(seed: 20261206, verbose: false)
        // 200 generated documents plus every hand-written position case (buildCorpus adds them, never replaces).
        #expect(rep.passed + rep.failed.count == 200 + positionCases().count)
        #expect(rep.failed.isEmpty, "corpus failures: \(rep.failed.prefix(10))")
        #expect(rep.exactTop > 0)
        // runCorpus already fails a document whose top-level block is opaque for any other reason than
        // `allowedOpaque` (list or block_quote with endDisagrees).
    }
}
