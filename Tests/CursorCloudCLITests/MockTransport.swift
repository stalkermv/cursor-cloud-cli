import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import CursorCloudKit

final class MockTransport: CursorCloudHTTPTransport, @unchecked Sendable {
    var handler: (@Sendable (URLRequest) throws -> (Data, HTTPResponseMeta))?
    var streamHandler: (@Sendable (URLRequest) throws -> (AsyncThrowingStream<String, Error>, HTTPResponseMeta))?

    init(
        handler: (@Sendable (URLRequest) throws -> (Data, HTTPResponseMeta))? = nil,
        streamHandler: (@Sendable (URLRequest) throws -> (AsyncThrowingStream<String, Error>, HTTPResponseMeta))? = nil
    ) {
        self.handler = handler
        self.streamHandler = streamHandler
    }

    func execute(_ request: URLRequest) async throws -> (Data, HTTPResponseMeta) {
        guard let handler else {
            return (Data(), HTTPResponseMeta(statusCode: 200, headers: [:]))
        }
        return try handler(request)
    }

    func openLineStream(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponseMeta) {
        guard let streamHandler else {
            let emptyStream = AsyncThrowingStream<String, Error> { $0.finish() }
            return (emptyStream, HTTPResponseMeta(statusCode: 200, headers: [:]))
        }
        return try streamHandler(request)
    }
}
