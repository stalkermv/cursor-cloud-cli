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
            let (bytes, response) = try await session.bytes(for: request)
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
