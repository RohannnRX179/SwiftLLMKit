import Foundation
@testable import SwiftLLMKit

enum Fixture {
    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "txt", subdirectory: "Fixtures") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try Data(contentsOf: url)
    }
}

/// Runs bytes through the SSE parser and the OpenAI decoder, the same way the provider does.
func decodeOpenAIStream(_ data: Data) throws -> [StreamEvent] {
    var parser = SSEParser()
    var decoder = OpenAIStreamDecoder()
    var events: [StreamEvent] = []
    for byte in data {
        if let event = parser.push(byte) {
            events += try decoder.handle(event)
            if decoder.isDone { break }
        }
    }
    if !decoder.isDone, let event = parser.finish() { events += try decoder.handle(event) }
    return events + (try decoder.finish())
}

func sse(_ chunks: String...) -> Data {
    Data(chunks.map { "data: \($0)\n\n" }.joined().utf8)
}

extension Array where Element == StreamEvent {
    var text: String {
        reduce(into: "") { if case .text(let t) = $1 { $0 += t } }
    }
}

/// A `URLProtocol` that answers requests with scripted responses instead of using the network.
///
/// Each test uses its own host name, so tests can run in parallel.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    struct Response: Sendable {
        var status: Int = 200
        var headers: [String: String] = ["Content-Type": "text/event-stream"]
        var body: Data
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var scripts: [String: [Response]] = [:]
    nonisolated(unsafe) private static var captured: [String: [URLRequest]] = [:]

    /// Registers responses for a fresh host and returns a session and base URL that use them.
    static func make(_ responses: [Response]) -> (session: URLSession, baseURL: URL, requests: () -> [URLRequest]) {
        let host = "mock-\(UUID().uuidString.lowercased()).test"
        lock.withLock { scripts[host] = responses }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return (session, URL(string: "https://\(host)/v1")!, { lock.withLock { captured[host] ?? [] } })
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let host = request.url?.host ?? ""
        var recorded = request
        recorded.httpBody = Self.readBody(request)
        let response: Response? = Self.lock.withLock {
            Self.captured[host, default: []].append(recorded)
            guard var queue = Self.scripts[host], !queue.isEmpty else { return nil }
            let next = queue.removeFirst()
            Self.scripts[host] = queue
            return next
        }
        guard let response, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let http = HTTPURLResponse(url: url, statusCode: response.status, httpVersion: "HTTP/1.1",
                                   headerFields: response.headers)!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    /// URLSession moves `httpBody` into `httpBodyStream` before it reaches a URLProtocol.
    private static func readBody(_ request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
