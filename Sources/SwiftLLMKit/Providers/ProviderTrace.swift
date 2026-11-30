import Foundation

/// One step of a provider's conversation with the server, for debugging and learning.
///
/// Pass a tracer to a provider to see exactly what goes over the wire:
/// ```swift
/// let provider = OpenAICompatibleProvider(endpoint: .groq, key: .keychain("groq")) { event in
///     print(event)
/// }
/// ```
///
/// Secret headers (`Authorization`, `x-api-key`, …) are always replaced with `[REDACTED]`.
/// The request body is **not** redacted: it contains the user's prompt. Don't enable tracing
/// in production builds.
public enum ProviderTraceEvent: Sendable {
    /// The HTTP request, just before it's sent.
    case request(method: String, url: URL, headers: [String: String], body: Data)
    /// The HTTP status and headers, as soon as they arrive.
    case response(status: Int, headers: [String: String])
    /// One raw server-sent event from the stream, before decoding.
    case serverSentEvent(ServerSentEvent)
    /// What the provider decoded from the stream.
    case decoded(StreamEvent)
    /// The body of a failed (non-2xx) response.
    case errorBody(Data)
}

/// Receives trace events. Called on the provider's background task, in order.
public typealias ProviderTracer = @Sendable (ProviderTraceEvent) -> Void

enum TraceRedaction {
    private static let secretHeaders: Set<String> = [
        "authorization", "proxy-authorization", "x-api-key", "api-key", "cookie",
    ]

    static func redact(_ headers: [String: String]) -> [String: String] {
        headers.reduce(into: [:]) { result, header in
            let name = header.key.lowercased()
            // "x-auth-token" is a secret; "x-ratelimit-remaining-tokens" is just a count.
            let isSecret = secretHeaders.contains(name) || name.hasSuffix("token") || name.contains("secret")
            result[header.key] = isSecret ? "[REDACTED]" : header.value
        }
    }

    static func stringHeaders(_ headers: [AnyHashable: Any]) -> [String: String] {
        headers.reduce(into: [:]) { result, header in
            if let name = header.key as? String { result[name] = "\(header.value)" }
        }
    }
}
