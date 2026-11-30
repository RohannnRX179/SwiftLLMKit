/// One server-sent event: the `data:` lines between two blank lines.
public struct ServerSentEvent: Sendable, Equatable {
    /// The `event:` field, if the server sent one (Anthropic does; OpenAI doesn't).
    public var event: String?
    /// All `data:` lines of the event, joined with `\n`.
    public var data: String
    public var id: String?

    public init(event: String? = nil, data: String, id: String? = nil) {
        self.event = event
        self.data = data
        self.id = id
    }
}

/// Turns a byte stream into server-sent events, following the WHATWG event-stream format.
///
/// Feed it bytes one at a time; it returns an event whenever a blank line ends one.
/// ```
/// event: message_start      ← optional event type
/// data: {"type": "..."}     ← payload (several data lines are joined with \n)
///                           ← blank line = dispatch
/// : keep-alive              ← comment, ignored
/// ```
///
/// It works on raw bytes rather than `URLSession.AsyncBytes.lines`, because `.lines` drops
/// empty lines, and empty lines are exactly what mark the end of an event.
struct SSEParser {
    private var lineBuffer: [UInt8] = []
    private var dataLines: [String] = []
    private var eventType: String?
    private var lastEventID: String?
    private var isFirstLine = true

    /// Feeds one byte. Returns an event when this byte completes one.
    mutating func push(_ byte: UInt8) -> ServerSentEvent? {
        guard byte == UInt8(ascii: "\n") else {
            lineBuffer.append(byte)
            return nil
        }
        if lineBuffer.last == UInt8(ascii: "\r") { lineBuffer.removeLast() }
        var line = String(decoding: lineBuffer, as: UTF8.self)
        lineBuffer.removeAll(keepingCapacity: true)
        if isFirstLine {
            isFirstLine = false
            if line.hasPrefix("\u{FEFF}") { line.removeFirst() }
        }
        return consume(line: line)
    }

    /// Call when the byte stream ends. Returns a last event if the server didn't end it with a blank line.
    mutating func finish() -> ServerSentEvent? {
        if !lineBuffer.isEmpty {
            if let event = push(UInt8(ascii: "\n")) { return event }
        }
        return dispatch()
    }

    /// Feeds one complete line (without its line ending).
    mutating func consume(line: String) -> ServerSentEvent? {
        if line.isEmpty { return dispatch() }
        if line.hasPrefix(":") { return nil }  // Comment / keep-alive.

        let field: Substring
        var value: Substring
        if let colon = line.firstIndex(of: ":") {
            field = line[..<colon]
            value = line[line.index(after: colon)...]
            if value.hasPrefix(" ") { value = value.dropFirst() }
        } else {
            field = Substring(line)
            value = ""
        }

        switch field {
        case "data": dataLines.append(String(value))
        case "event": eventType = String(value)
        case "id": lastEventID = String(value)
        default: break  // `retry` and unknown fields are ignored.
        }
        return nil
    }

    private mutating func dispatch() -> ServerSentEvent? {
        defer {
            dataLines.removeAll()
            eventType = nil
        }
        guard !dataLines.isEmpty else { return nil }
        return ServerSentEvent(event: eventType, data: dataLines.joined(separator: "\n"), id: lastEventID)
    }
}
