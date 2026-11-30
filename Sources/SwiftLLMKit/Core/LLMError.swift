/// Every error SwiftLLMKit throws.
public enum LLMError: Error, Sendable, Equatable {
    /// HTTP 429. Wait `retryAfter` (if the server said) before trying again.
    case rateLimited(retryAfter: Duration?)
    /// The provider is overloaded (for example HTTP 529). Retryable.
    case overloaded
    /// Any other 5xx. Retryable.
    case server(status: Int, message: String)
    /// HTTP 400: the request itself is wrong. Not retryable.
    case invalidRequest(String)
    /// HTTP 401/403: the API key is missing, wrong or revoked.
    case authentication(String)
    /// HTTP 404: unknown model or endpoint.
    case notFound(String)
    /// The model declined to answer.
    case refusal
    /// The connection failed or dropped.
    case network(String)
    /// The response couldn't be parsed.
    case decoding(String)
    /// No API key was found where `APIKey` said to look.
    case missingAPIKey(String)
    /// The Keychain returned an error (an `OSStatus`).
    case keychain(status: Int32)
    /// The model kept calling tools for more rounds than `LLMClient.maxToolRounds` allows.
    case toolLoopLimitExceeded(Int)

    /// Whether retrying the same request might succeed.
    public var isRetryable: Bool {
        switch self {
        case .rateLimited, .overloaded, .server, .network: true
        default: false
        }
    }
}
