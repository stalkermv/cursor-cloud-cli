import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct HTTPResponseMeta: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]

    public init(statusCode: Int, headers: [String: String] = [:]) {
        self.statusCode = statusCode
        self.headers = headers
    }

    public init(_ httpResponse: HTTPURLResponse) {
        self.statusCode = httpResponse.statusCode
        var normalizedHeaders: [String: String] = [:]
        for (key, value) in httpResponse.allHeaderFields {
            if let stringKey = key as? String, let stringValue = value as? String {
                normalizedHeaders[stringKey] = stringValue
            }
        }
        self.headers = normalizedHeaders
    }

    public func headerValue(for name: String) -> String? {
        let target = name.lowercased()
        for (key, value) in headers where key.lowercased() == target {
            return value
        }
        return nil
    }
}

public protocol CursorCloudHTTPTransport: Sendable {
    func execute(_ request: URLRequest) async throws -> (Data, HTTPResponseMeta)
    func openLineStream(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponseMeta)
}

public struct URLSessionHTTPTransport: CursorCloudHTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func execute(_ request: URLRequest) async throws -> (Data, HTTPResponseMeta) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse else {
                throw CursorCloudError.transportError(
                    "Expected HTTPURLResponse but received \(type(of: response))"
                )
            }
            return (data, HTTPResponseMeta(httpResponse))
        } catch let error as CursorCloudError {
            throw error
        } catch {
            throw CursorCloudError.transportError(error.localizedDescription)
        }
    }

    public func openLineStream(
        _ request: URLRequest
    ) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponseMeta) {
        do {
            #if canImport(FoundationNetworking)
            let (bytes, response) = try await LinuxByteStream.open(request, configuration: session.configuration)
            #else
            let (bytes, response) = try await session.bytes(for: request)
            #endif
            guard let httpResponse = response as? HTTPURLResponse else {
                throw CursorCloudError.transportError(
                    "Expected HTTPURLResponse but received \(type(of: response))"
                )
            }

            let meta = HTTPResponseMeta(httpResponse)
            if httpResponse.statusCode >= 400 {
                var errorBuffer = Data()
                for try await byte in bytes {
                    errorBuffer.append(byte)
                    if errorBuffer.count > 65_536 {
                        break
                    }
                }

                let payload = try? JSONDecoder().decode(CursorAPIErrorPayload.self, from: errorBuffer)
                let retryAfter = meta.headerValue(for: "Retry-After").flatMap(Int.init)
                let rawBody = String(data: errorBuffer, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let defaultMessage = (rawBody?.isEmpty == false) ? rawBody : nil

                throw CursorCloudError(
                    statusCode: httpResponse.statusCode,
                    payload: payload,
                    retryAfterSeconds: retryAfter,
                    defaultMessage: defaultMessage
                )
            }

            let stream = AsyncThrowingStream<String, Error> { continuation in
                let task = Task {
                    do {
                        for try await line in bytes.lines {
                            continuation.yield(line)
                        }
                        continuation.finish()
                    } catch is CancellationError {
                        continuation.finish()
                    } catch {
                        continuation.finish(
                            throwing: CursorCloudError.transportError(error.localizedDescription)
                        )
                    }
                }

                continuation.onTermination = { @Sendable _ in
                    task.cancel()
                }
            }

            return (stream, meta)
        } catch let error as CursorCloudError {
            throw error
        } catch {
            throw CursorCloudError.transportError(error.localizedDescription)
        }
    }
}

#if canImport(FoundationNetworking)
/// Byte stream for swift-corelibs-foundation, which has no `URLSession.bytes(for:)`.
struct LinuxByteStream: AsyncSequence, Sendable {
    typealias Element = UInt8
    let chunks: AsyncThrowingStream<Data, Error>

    struct AsyncIterator: AsyncIteratorProtocol {
        var chunkIterator: AsyncThrowingStream<Data, Error>.AsyncIterator
        var buffer = Data()
        var index = 0
        mutating func next() async throws -> UInt8? {
            while index >= buffer.count {
                guard let chunk = try await chunkIterator.next() else { return nil }
                buffer = chunk
                index = 0
            }
            defer { index += 1 }
            return buffer[buffer.startIndex + index]
        }
    }

    func makeAsyncIterator() -> AsyncIterator {
        AsyncIterator(chunkIterator: chunks.makeAsyncIterator())
    }

    /// Lines split on LF, with a trailing CR removed, as `AsyncBytes.lines` does for SSE.
    var lines: AsyncThrowingStream<String, Error> {
        let chunks = self.chunks
        return AsyncThrowingStream { continuation in
            let task = Task {
                var pending = Data()
                do {
                    for try await chunk in chunks {
                        pending.append(chunk)
                        while let newline = pending.firstIndex(of: 0x0A) {
                            var line = pending[pending.startIndex..<newline]
                            if line.last == 0x0D { line = line.dropLast() }
                            continuation.yield(String(decoding: line, as: UTF8.self))
                            pending.removeSubrange(pending.startIndex...newline)
                        }
                    }
                    if !pending.isEmpty {
                        continuation.yield(String(decoding: pending, as: UTF8.self))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { @Sendable _ in task.cancel() }
        }
    }

    static func open(
        _ request: URLRequest,
        configuration: URLSessionConfiguration
    ) async throws -> (LinuxByteStream, URLResponse) {
        let delegate = Delegate()
        let (chunks, chunkContinuation) = AsyncThrowingStream<Data, Error>.makeStream()
        delegate.chunks = chunkContinuation
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request)
        chunkContinuation.onTermination = { @Sendable _ in
            task.cancel()
            session.finishTasksAndInvalidate()
        }
        let response: URLResponse = try await withCheckedThrowingContinuation { continuation in
            delegate.setResponseContinuation(continuation)
            task.resume()
        }
        return (LinuxByteStream(chunks: chunks), response)
    }

    final class Delegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let lock = NSLock()
        private var responseContinuation: CheckedContinuation<URLResponse, Error>?
        var chunks: AsyncThrowingStream<Data, Error>.Continuation?

        func setResponseContinuation(_ continuation: CheckedContinuation<URLResponse, Error>) {
            lock.lock(); responseContinuation = continuation; lock.unlock()
        }

        private func takeResponseContinuation() -> CheckedContinuation<URLResponse, Error>? {
            lock.lock(); defer { lock.unlock() }
            let continuation = responseContinuation
            responseContinuation = nil
            return continuation
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            takeResponseContinuation()?.resume(returning: response)
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            chunks?.yield(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if let error {
                takeResponseContinuation()?.resume(throwing: error)
                chunks?.finish(throwing: error)
            } else {
                chunks?.finish()
            }
            session.finishTasksAndInvalidate()
        }
    }
}
#endif
