// FR-AI-001, AC-AI-004, AC-SEC-004 (AI-1b, pure part): how the app talks to a local program that answers on a loopback address
// (the chat style that llama.cpp servers and Ollama both speak: one JSON request, a stream of `data:` lines back). This file has
// no network code. It builds the request and reads the answer bytes, so it can be tested everywhere. The adapter that sends
// the bytes (Mac only) is made against `AIModelProvider` and uses these two types.
//
// Rules this file keeps (and `LoopbackChatTests` checks):
//   - An address is made only for a local endpoint (a literal loopback address). A remote or named host gives no address.
//   - The answer is untrusted: a line, a piece and the whole answer have a size cap, and bad data ends the read with one error.
//   - Nothing the program says is put into an error text.

import Foundation

public enum LoopbackChatRequest {
    /// The path both kinds of server answer.
    public static let path = "/v1/chat/completions"

    /// `http://127.0.0.1:port/v1/chat/completions`, only for a literal loopback address and a real port. Everything else is nil, so
    /// a request can never be built for a remote host by mistake.
    public static func url(for endpoint: ProviderEndpoint) -> URL? {
        guard case .network(let host, let port) = endpoint, (1...65535).contains(port), ProviderEndpoint.isLoopback(host) else { return nil }
        var h = host
        if h.contains(":"), !h.hasPrefix("[") { h = "[" + h + "]" }
        return URL(string: "http://\(h):\(port)\(path)")
    }

    /// The JSON body: the system text and the user text as two messages, streaming on, no tools, no extra options.
    public static func body(model: String, prompt: AIPrompt) -> Data? {
        let object: [String: Any] = [
            "model": model,
            "stream": true,
            "messages": [
                ["role": "system", "content": prompt.system],
                ["role": "user", "content": prompt.user],
            ],
        ]
        return try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }
}

/// Reads the answer of a loopback chat server as it arrives, in any chunk sizes (a chunk can end inside a line or inside a
/// character).
public struct LoopbackChatReader: Sendable {
    public enum Event: Sendable, Equatable {
        /// A piece of the answer text.
        case text(String)
        /// The server said the answer is complete.
        case done
    }

    public enum ReadError: Error, Sendable, Equatable {
        /// A line was longer than the limit, or was not valid text or JSON.
        case badStream
    }

    /// One line, and the pieces of the answer as a whole, stay under this size.
    public static let maxLineBytes = 1024 * 1024

    private var pending: [UInt8] = []
    private var finished = false

    public init() {}

    /// Feeds bytes and returns the events they complete. After `.done` more bytes are ignored.
    public mutating func feed(_ data: Data) throws -> [Event] {
        guard !finished else { return [] }
        var events: [Event] = []
        for byte in data {
            if byte == 0x0A {
                if let event = try readLine(pending) { events.append(event); if event == .done { finished = true; pending = []; break } }
                pending.removeAll(keepingCapacity: true)
            } else {
                pending.append(byte)
                if pending.count > LoopbackChatReader.maxLineBytes { throw ReadError.badStream }
            }
        }
        return events
    }

    /// Call when the connection ends. A last line without a newline is read too.
    public mutating func finish() throws -> [Event] {
        guard !finished, !pending.isEmpty else { return [] }
        defer { pending = [] }
        if let event = try readLine(pending) { return [event] }
        return []
    }

    private func readLine(_ raw: [UInt8]) throws -> Event? {
        var line = raw
        if line.last == 0x0D { line.removeLast() }
        guard !line.isEmpty else { return nil }
        guard let text = String(validating: line, as: UTF8.self) else { throw ReadError.badStream }
        // Comments (": keep-alive") and other field names are not part of the answer.
        guard text.hasPrefix("data:") else { return nil }
        let payload = text.dropFirst(5).drop(while: { $0 == " " })
        if payload == "[DONE]" { return .done }
        guard let json = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { throw ReadError.badStream }
        guard let choices = json["choices"] as? [[String: Any]], let first = choices.first else { return nil }
        if let delta = first["delta"] as? [String: Any], let content = delta["content"] as? String, !content.isEmpty { return .text(content) }
        return nil
    }
}
