// covers: AC-AI-004
// covers: AC-SEC-004
// How the app talks to a local program on a loopback address (AI-1b, pure part): the address, the request body and the
// reading of the streamed answer in any chunk sizes. No network is used.
import Foundation
import Testing
@testable import AIPolicy

@Suite struct LoopbackChatTests {
    func line(_ text: String) -> String { "data: {\"choices\":[{\"delta\":{\"content\":\(String(decoding: try! JSONSerialization.data(withJSONObject: [text], options: []), as: UTF8.self).dropFirst().dropLast())}}]}\n\n" }

    @Test func anAddressIsMadeOnlyForALiteralLoopbackAddress() {
        #expect(LoopbackChatRequest.url(for: .network(host: "127.0.0.1", port: 8080))?.absoluteString == "http://127.0.0.1:8080/v1/chat/completions")
        #expect(LoopbackChatRequest.url(for: .network(host: "::1", port: 11434))?.absoluteString == "http://[::1]:11434/v1/chat/completions")
        #expect(LoopbackChatRequest.url(for: .network(host: "localhost", port: 8080)) == nil)
        #expect(LoopbackChatRequest.url(for: .network(host: "api.example.com", port: 443)) == nil)
        #expect(LoopbackChatRequest.url(for: .network(host: "127.0.0.1", port: 0)) == nil)
        #expect(LoopbackChatRequest.url(for: .network(host: "127.0.0.1", port: 70000)) == nil)
        #expect(LoopbackChatRequest.url(for: .onDevice) == nil)
        #expect(LoopbackChatRequest.url(for: .unixSocket(path: "/tmp/x.sock")) == nil)
    }

    @Test func theBodyHoldsTheTwoTextsAndAsksForAStream() throws {
        let data = try #require(LoopbackChatRequest.body(model: "m", prompt: AIPrompt(system: "S \"q\"", user: "U\nline")))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["stream"] as? Bool == true)
        #expect(json["model"] as? String == "m")
        let messages = try #require(json["messages"] as? [[String: String]])
        #expect(messages == [["role": "system", "content": "S \"q\""], ["role": "user", "content": "U\nline"]])
        #expect(Set(json.keys) == ["model", "stream", "messages"])
    }

    @Test func theAnswerIsReadPieceByPieceAndEndsWithDone() throws {
        var reader = LoopbackChatReader()
        let stream = line("Hel") + line("lo") + "data: [DONE]\n\n"
        let events = try reader.feed(Data(stream.utf8))
        #expect(events == [.text("Hel"), .text("lo"), .done])
        #expect(try reader.feed(Data(line("late").utf8)).isEmpty, "nothing is read after the end")
    }

    @Test func anyChunkSizeGivesTheSameAnswerEvenInsideACharacter() throws {
        let stream = Data((line("இயல்") + line("é\u{1F600}") + "data: [DONE]\n\n").utf8)
        for size in [1, 2, 3, 7, 64] {
            var reader = LoopbackChatReader()
            var events: [LoopbackChatReader.Event] = []
            var i = 0
            while i < stream.count {
                events += try reader.feed(stream.subdata(in: i..<min(i + size, stream.count)))
                i += size
            }
            #expect(events == [.text("இயல்"), .text("é\u{1F600}"), .done], "chunk size \(size)")
        }
    }

    @Test func commentsEmptyPiecesAndOtherFieldsAreIgnored() throws {
        var reader = LoopbackChatReader()
        let stream = ": keep-alive\n\nevent: ping\n\ndata: {\"choices\":[{\"delta\":{\"role\":\"assistant\"}}]}\n\ndata: {\"choices\":[{\"delta\":{\"content\":\"\"}}]}\n\ndata: {\"choices\":[]}\n\n" + line("x") + "\r\n"
        #expect(try reader.feed(Data(stream.utf8)) == [.text("x")])
    }

    @Test func aLastLineWithoutANewlineIsReadWhenTheConnectionEnds() throws {
        var reader = LoopbackChatReader()
        #expect(try reader.feed(Data("data: {\"choices\":[{\"delta\":{\"content\":\"end\"}}]}".utf8)).isEmpty)
        #expect(try reader.finish() == [.text("end")])
    }

    @Test func badJsonBadUtf8AndALongLineEndTheReadWithOneErrorAndNoText() throws {
        for bad in [Data("data: {not json\n".utf8), Data([0x64, 0x61, 0x74, 0x61, 0x3A, 0x20, 0xFF, 0xFE, 0x0A]), Data("data: [1,2]\n".utf8)] {
            var reader = LoopbackChatReader()
            #expect(throws: LoopbackChatReader.ReadError.badStream) { _ = try reader.feed(bad) }
        }
        var reader = LoopbackChatReader()
        let long = Data(repeating: 0x61, count: LoopbackChatReader.maxLineBytes + 1)
        #expect(throws: LoopbackChatReader.ReadError.badStream) { _ = try reader.feed(long) }
    }
}
