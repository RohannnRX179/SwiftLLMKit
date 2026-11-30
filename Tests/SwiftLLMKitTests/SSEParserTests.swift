import Foundation
import Testing
@testable import SwiftLLMKit

private func parse(_ text: String) -> [ServerSentEvent] {
    var parser = SSEParser()
    var events: [ServerSentEvent] = []
    for byte in Data(text.utf8) {
        if let event = parser.push(byte) { events.append(event) }
    }
    if let event = parser.finish() { events.append(event) }
    return events
}

@Suite("SSEParser")
struct SSEParserTests {
    @Test func parsesDataEvents() {
        #expect(parse("data: one\n\ndata: two\n\n") == [ServerSentEvent(data: "one"), ServerSentEvent(data: "two")])
    }

    @Test func readsEventTypeAndID() {
        #expect(parse("event: message_start\nid: 7\ndata: {}\n\n")
            == [ServerSentEvent(event: "message_start", data: "{}", id: "7")])
    }

    @Test func joinsMultipleDataLines() {
        #expect(parse("data: a\ndata: b\n\n") == [ServerSentEvent(data: "a\nb")])
    }

    @Test func ignoresCommentsAndKeepAlives() {
        #expect(parse(": ping\n\n: another\ndata: x\n\n") == [ServerSentEvent(data: "x")])
    }

    @Test func handlesCRLF() {
        #expect(parse("data: a\r\n\r\ndata: b\r\n\r\n") == [ServerSentEvent(data: "a"), ServerSentEvent(data: "b")])
    }

    @Test func removesOnlyOneLeadingSpace() {
        #expect(parse("data:no-space\n\ndata:  two\n\n") == [ServerSentEvent(data: "no-space"), ServerSentEvent(data: " two")])
    }

    @Test func blankLinesWithoutDataDispatchNothing() {
        #expect(parse("\n\n\nevent: x\n\n").isEmpty)
    }

    @Test func eventTypeDoesNotLeakIntoNextEvent() {
        #expect(parse("event: a\ndata: 1\n\ndata: 2\n\n") == [ServerSentEvent(event: "a", data: "1"), ServerSentEvent(data: "2")])
    }

    @Test func flushesLastEventWithoutTrailingBlankLine() {
        #expect(parse("data: tail") == [ServerSentEvent(data: "tail")])
    }

    @Test func keepsMultiByteUTF8Intact() {
        #expect(parse("data: 31°C नमस्ते 👋\n\n") == [ServerSentEvent(data: "31°C नमस्ते 👋")])
    }

    @Test func parsesRecordedGroqStream() throws {
        var parser = SSEParser()
        var events: [ServerSentEvent] = []
        for byte in try Fixture.data("openai_tool_call") {
            if let event = parser.push(byte) { events.append(event) }
        }
        #expect(events.count == 13)
        #expect(events.last?.data == "[DONE]")
    }
}
