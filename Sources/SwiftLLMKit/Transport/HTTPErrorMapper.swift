import Foundation

/// Maps a failed HTTP response to a typed `LLMError`.
enum HTTPErrorMapper {
    static func error(status: Int, headers: [AnyHashable: Any], body: Data) -> LLMError {
        let message = errorMessage(from: body) ?? HTTPURLResponse.localizedString(forStatusCode: status)
        switch status {
        case 400, 413, 422: return .invalidRequest(message)
        case 401, 403: return .authentication(message)
        case 404: return .notFound(message)
        case 429: return .rateLimited(retryAfter: retryAfter(from: headers))
        case 503, 529: return .overloaded
        case 500...599: return .server(status: status, message: message)
        default: return .invalidRequest("HTTP \(status): \(message)")
        }
    }

    /// Reads `{"error": {"message": "..."}}` (OpenAI and Anthropic both use this shape).
    static func errorMessage(from body: Data) -> String? {
        struct Envelope: Decodable {
            struct Body: Decodable { let message: String? }
            let error: Body?
        }
        if let message = (try? JSONDecoder().decode(Envelope.self, from: body))?.error?.message {
            return message
        }
        let text = String(decoding: body.prefix(500), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// Parses `retry-after` given in seconds. HTTP-date values are ignored.
    static func retryAfter(from headers: [AnyHashable: Any]) -> Duration? {
        let value = headers.first { ($0.key as? String)?.lowercased() == "retry-after" }?.value as? String
        guard let value, let seconds = Double(value.trimmingCharacters(in: .whitespaces)), seconds >= 0 else {
            return nil
        }
        return .milliseconds(Int(seconds * 1000))
    }
}
