import Foundation
import Testing
@testable import SwiftLLMKit

@Suite("Core types")
struct CoreTypesTests {
    @Test func jsonValueRoundTrips() throws {
        let value: JSONValue = ["name": "Pune", "temp": 31, "rain": false, "tags": ["a", nil]]
        let data = try JSONEncoder().encode(value)
        #expect(try JSONValue(parsing: data) == value)
    }

    @Test func toolCallArgumentsDecodeIntoTypes() throws {
        struct Input: Decodable { let city: String; let days: Int }
        let call = ToolCall(id: "1", name: "forecast", arguments: ["city": "Pune", "days": 3])
        let input = try call.decodeArguments(as: Input.self)
        #expect(input.city == "Pune")
        #expect(input.days == 3)
    }

    @Test func mismatchedArgumentsThrowDecodingError() {
        struct Input: Decodable { let city: String }
        let call = ToolCall(id: "1", name: "t", arguments: ["town": "Pune"])
        #expect(throws: LLMError.self) { try call.decodeArguments(as: Input.self) }
    }

    @Test func messageShortcuts() {
        #expect(Message.user("hi") == Message(role: .user, content: [.text("hi")]))
        #expect(Message.assistant("yo").text == "yo")
    }

    @Test func usageAdds() {
        #expect(Usage(inputTokens: 1, outputTokens: 2) + Usage(inputTokens: 3, outputTokens: 4)
            == Usage(inputTokens: 4, outputTokens: 6))
    }

    @Test(arguments: [
        (LLMError.rateLimited(retryAfter: .seconds(2)), true),
        (.overloaded, true),
        (.server(status: 500, message: ""), true),
        (.network("x"), true),
        (.invalidRequest("x"), false),
        (.authentication("x"), false),
        (.refusal, false),
    ])
    func retryableErrors(error: LLMError, retryable: Bool) {
        #expect(error.isRetryable == retryable)
    }
}

@Test func jsonValuePrintsAsCompactJSON() {
    let value: JSONValue = ["city": "Pune", "days": 3]
    #expect(value.description == #"{"city":"Pune","days":3}"#)
}
