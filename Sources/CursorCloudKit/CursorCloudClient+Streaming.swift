import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension CursorCloudClient {
    public func streamRun(
        agentId: String,
        runId: String,
        lastEventID: String? = nil
    ) -> AsyncThrowingStream<RunStreamEvent, Error> {
        AsyncThrowingStream<RunStreamEvent, Error> { continuation in
            let streamingTask = Task {
                var currentLastEventID = lastEventID
                var reconnectAttempts = 0
                let path = "/v1/agents/\(agentId)/runs/\(runId)/stream"

                while !Task.isCancelled {
                    do {
                        var request = try makeRequest(
                            method: "GET",
                            path: path,
                            accept: "text/event-stream"
                        )
                        if let currentLastEventID, !currentLastEventID.isEmpty {
                            request.setValue(currentLastEventID, forHTTPHeaderField: "Last-Event-ID")
                        }

                        let (lineStream, meta) = try await transport.openLineStream(request)
                        if meta.statusCode >= 400 {
                            let error = CursorCloudError(
                                statusCode: meta.statusCode,
                                payload: nil,
                                defaultMessage: "Failed to open event stream"
                            )
                            if !isRetryableStreamError(error) || reconnectAttempts >= configuration.maxStreamReconnects {
                                continuation.finish(throwing: error)
                                return
                            }
                            reconnectAttempts += 1
                            let delay = pow(2.0, Double(reconnectAttempts - 1)) * 0.5
                            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                            continue
                        }

                        var accumulator = SSEFrameAccumulator()
                        var reachedTerminal = false

                        for try await line in lineStream {
                            if Task.isCancelled { break }
                            if let rawFrame = accumulator.feed(line: line) {
                                reconnectAttempts = 0
                                if let frameId = rawFrame.id {
                                    currentLastEventID = frameId
                                }
                                let event = RunStreamEvent(rawFrame: rawFrame)
                                continuation.yield(event)
                                if isTerminalStreamEvent(event.payload) {
                                    reachedTerminal = true
                                    continuation.finish()
                                    return
                                }
                            }
                        }

                        if let trailingFrame = accumulator.finish() {
                            if let frameId = trailingFrame.id {
                                currentLastEventID = frameId
                            }
                            let event = RunStreamEvent(rawFrame: trailingFrame)
                            continuation.yield(event)
                            if isTerminalStreamEvent(event.payload) {
                                reachedTerminal = true
                            }
                        }

                        if reachedTerminal || Task.isCancelled {
                            continuation.finish()
                            return
                        }

                        if reconnectAttempts < configuration.maxStreamReconnects {
                            reconnectAttempts += 1
                            let delay = pow(2.0, Double(reconnectAttempts - 1)) * 0.5
                            try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                            continue
                        } else {
                            let interruptionError = CursorCloudError.streamInterrupted(
                                lastEventID: currentLastEventID,
                                reason: "Stream closed unexpectedly after \(reconnectAttempts) reconnect attempts"
                            )
                            continuation.finish(throwing: interruptionError)
                            return
                        }
                    } catch is CancellationError {
                        continuation.finish()
                        return
                    } catch let error as CursorCloudError {
                        if isRetryableStreamError(error) && reconnectAttempts < configuration.maxStreamReconnects && !Task.isCancelled {
                            reconnectAttempts += 1
                            let delay = pow(2.0, Double(reconnectAttempts - 1)) * 0.5
                            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                            if Task.isCancelled {
                                continuation.finish()
                                return
                            }
                            continue
                        }
                        continuation.finish(throwing: error)
                        return
                    } catch {
                        if reconnectAttempts < configuration.maxStreamReconnects && !Task.isCancelled {
                            reconnectAttempts += 1
                            let delay = pow(2.0, Double(reconnectAttempts - 1)) * 0.5
                            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                            if Task.isCancelled {
                                continuation.finish()
                                return
                            }
                            continue
                        } else {
                            continuation.finish(throwing: error)
                            return
                        }
                    }
                }
                continuation.finish()
            }

            continuation.onTermination = { @Sendable _ in
                streamingTask.cancel()
            }
        }
    }

    private func isTerminalStreamEvent(_ payload: RunStreamEventPayload) -> Bool {
        switch payload {
        case .done, .result, .error:
            return true
        case .status(_, let status):
            return status.isTerminal
        default:
            return false
        }
    }

    private func isRetryableStreamError(_ error: CursorCloudError) -> Bool {
        switch error {
        case .rateLimited, .serverError, .streamInterrupted, .transportError:
            return true
        default:
            return false
        }
    }
}
