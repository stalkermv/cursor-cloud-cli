import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import CursorCloudKit

final class MockHTTPTransport: CursorCloudHTTPTransport, @unchecked Sendable {
    typealias Handler = (URLRequest) throws -> (Data, HTTPResponseMeta)
    private var handler: Handler
    private var streamHandler: ((URLRequest) throws -> ([String], HTTPResponseMeta))?

    init(handler: @escaping Handler) {
        self.handler = handler
    }

    func setHandler(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func setStreamHandler(_ streamHandler: @escaping (URLRequest) throws -> ([String], HTTPResponseMeta)) {
        self.streamHandler = streamHandler
    }

    func execute(_ request: URLRequest) async throws -> (Data, HTTPResponseMeta) {
        try handler(request)
    }

    func openLineStream(_ request: URLRequest) async throws -> (AsyncThrowingStream<String, Error>, HTTPResponseMeta) {
        if let streamHandler {
            let (lines, meta) = try streamHandler(request)
            let stream = AsyncThrowingStream<String, Error> { continuation in
                for line in lines {
                    continuation.yield(line)
                }
                continuation.finish()
            }
            return (stream, meta)
        }
        let (data, meta) = try handler(request)
        let string = String(data: data, encoding: .utf8) ?? ""
        let lines = string.components(separatedBy: .newlines)
        let stream = AsyncThrowingStream<String, Error> { continuation in
            for line in lines {
                continuation.yield(line)
            }
            continuation.finish()
        }
        return (stream, meta)
    }
}

@Suite("CursorCloudClient Tests")
struct CursorCloudClientTests {
    @Test("Verify identity endpoint")
    func testVerifyIdentity() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            #expect(req.httpMethod == "GET")
            #expect(req.url?.path == "/v1/me")
            #expect(req.value(forHTTPHeaderField: "Authorization") == "Bearer key_test")
            let json = "{\"apiKeyName\": \"ci-key\", \"userId\": 42, \"userEmail\": \"dev@test.com\"}"
            return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let identity = try await client.verifyIdentity()
        #expect(identity.apiKeyName == "ci-key")
        #expect(identity.userId == 42)
        #expect(identity.userEmail == "dev@test.com")
    }

    @Test("List agents with pagination and filtering")
    func testListAllAgents() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            let query = req.url?.query ?? ""
            if query.contains("cursor=page_2") {
                let json = """
                {
                    "agents": [
                        { "id": "agent_2", "name": "RefactorBot", "status": "ARCHIVED" }
                    ],
                    "nextCursor": null
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            } else {
                let json = """
                {
                    "agents": [
                        { "id": "agent_1", "name": "BuildFixer", "status": "ACTIVE" }
                    ],
                    "nextCursor": "page_2"
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let allAgents = try await client.listAllAgents(includeArchived: true)
        #expect(allAgents.count == 2)

        let activeOnly = try await client.listAllAgents(includeArchived: false)
        #expect(activeOnly.count == 1)
        #expect(activeOnly.first?.id == "agent_1")
    }

    @Test("Create, get, and steer run")
    func testRunLifecycle() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            if req.httpMethod == "POST" && req.url?.path == "/v1/agents/ag_1/runs" {
                let json = """
                {
                    "id": "run_10",
                    "agentId": "ag_1",
                    "status": "RUNNING"
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            } else if req.httpMethod == "GET" && req.url?.path == "/v1/agents/ag_1/runs/run_10" {
                let json = """
                {
                    "id": "run_10",
                    "agentId": "ag_1",
                    "status": "FINISHED",
                    "durationMs": 3000
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            return (Data(), HTTPResponseMeta(statusCode: 404))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let steerRun = try await client.steerAgent(agentId: "ag_1", text: "Please fix lint errors")
        #expect(steerRun.id == "run_10")
        #expect(steerRun.status == .running)

        let fetchedRun = try await client.getRun(agentId: "ag_1", runId: "run_10")
        #expect(fetchedRun.status == .finished)
        #expect(fetchedRun.durationMs == 3000)
    }

    @Test("Stream run yields events and terminates on done")
    func testStreamRun() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { _ in (Data(), HTTPResponseMeta(statusCode: 200)) }
        transport.setStreamHandler { _ in
            let lines = [
                "id: 1",
                "event: status",
                "data: {\"status\": \"RUNNING\"}",
                "",
                "id: 2",
                "event: assistant",
                "data: Processing...",
                "",
                "id: 3",
                "data: [DONE]",
                ""
            ]
            return (lines, HTTPResponseMeta(statusCode: 200))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let stream = client.streamRun(agentId: "ag_1", runId: "r_1")

        var receivedCount = 0
        for try await event in stream {
            receivedCount += 1
            if receivedCount == 1 {
                if case .status(_, let st) = event.payload {
                    #expect(st == .running)
                }
            } else if receivedCount == 3 {
                #expect(event.payload == .done)
            }
        }
        #expect(receivedCount == 3)
    }

    @Test("Discovery models and artifacts download")
    func testDiscoveryAndArtifacts() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            if req.url?.path == "/v1/models" {
                let json = "[{\"id\": \"claude-3-7-sonnet\", \"name\": \"Claude 3.7 Sonnet\", \"isDefault\": true}]"
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            if req.url?.path == "/v1/agents/ag_1/artifacts/download" {
                let json = "{\"downloadUrl\": \"https://download.cursor.com/file.patch\"}"
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            if req.url?.host == "download.cursor.com" {
                return (Data("patch content".utf8), HTTPResponseMeta(statusCode: 200))
            }
            return (Data(), HTTPResponseMeta(statusCode: 404))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let models = try await client.listModels()
        #expect(models.count == 1)
        #expect(models.first?.id == "claude-3-7-sonnet")

        let patchData = try await client.downloadArtifactData(agentId: "ag_1", path: "diff.patch")
        #expect(String(data: patchData, encoding: .utf8) == "patch content")
    }

    @Test("Aggregate usage sums tokens and duration")
    func testAggregateUsage() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { _ in
            let json = """
            {
                "runs": [
                    { "id": "r1", "status": "FINISHED", "durationMs": 2000, "usage": { "inputTokens": 100, "outputTokens": 50, "costUsd": 0.01 } },
                    { "id": "r2", "status": "FINISHED", "durationMs": 4000, "usage": { "inputTokens": 200, "outputTokens": 100, "costUsd": 0.02 } }
                ],
                "nextCursor": null
            }
            """
            return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let (runs, totalUsage, totalDurationMs) = try await client.aggregateUsage(agentId: "ag_1")
        #expect(runs.count == 2)
        #expect(totalDurationMs == 6000)
        #expect(totalUsage.inputTokens == 300)
        #expect(totalUsage.outputTokens == 150)
        #expect(totalUsage.totalTokens == 450)
        #expect(totalUsage.costUsd == 0.03)
    }

    @Test("POST is not retried on 5xx to avoid duplicate agents/runs")
    func testPostNotRetriedOnServerError() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let lock = NSLock()
        var attempts = 0
        let transport = MockHTTPTransport { _ in
            lock.withLock { attempts += 1 }
            let json = "{\"error\": {\"code\": \"INTERNAL_ERROR\", \"message\": \"boom\"}}"
            return (Data(json.utf8), HTTPResponseMeta(statusCode: 500, headers: ["Retry-After": "0"]))
        }
        let client = CursorCloudClient(
            credentials: creds,
            configuration: CursorCloudClientConfiguration(maxRetryAttempts: 3),
            transport: transport
        )

        do {
            _ = try await client.createAgent(CreateAgentRequest(prompt: PromptInput(text: "hi")))
            Issue.record("Expected serverError without retry")
        } catch let error as CursorCloudError {
            #expect(error == .serverError(statusCode: 500, code: "INTERNAL_ERROR", message: "boom"))
        }
        #expect(lock.withLock { attempts } == 1)
    }

    @Test("POST is not retried after ambiguous transport failure")
    func testPostNotRetriedOnTransportError() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let lock = NSLock()
        var attempts = 0
        let transport = MockHTTPTransport { _ in
            lock.withLock { attempts += 1 }
            throw CursorCloudError.transportError("connection reset after send")
        }
        let client = CursorCloudClient(
            credentials: creds,
            configuration: CursorCloudClientConfiguration(maxRetryAttempts: 3),
            transport: transport
        )

        do {
            _ = try await client.createRun(
                agentId: "ag_1",
                request: CreateRunRequest(prompt: PromptInput(text: "hi"))
            )
            Issue.record("Expected transportError without retry")
        } catch let error as CursorCloudError {
            #expect(error == .transportError("connection reset after send"))
        }
        #expect(lock.withLock { attempts } == 1)
    }

    @Test("POST is retried on 429 rate limit")
    func testPostRetriedOnRateLimit() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let lock = NSLock()
        var attempts = 0
        let transport = MockHTTPTransport { _ in
            let current = lock.withLock { attempts += 1; return attempts }
            if current == 1 {
                return (Data(), HTTPResponseMeta(statusCode: 429, headers: ["Retry-After": "0"]))
            }
            return (Data("{\"agent\": {\"id\": \"ag_1\"}}".utf8), HTTPResponseMeta(statusCode: 200))
        }
        let client = CursorCloudClient(
            credentials: creds,
            configuration: CursorCloudClientConfiguration(maxRetryAttempts: 3),
            transport: transport
        )

        let response = try await client.createAgent(CreateAgentRequest(prompt: PromptInput(text: "hi")))
        #expect(response.agent.id == "ag_1")
        #expect(lock.withLock { attempts } == 2)
    }

    @Test("GET is retried on 5xx")
    func testGetRetriedOnServerError() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let lock = NSLock()
        var attempts = 0
        let transport = MockHTTPTransport { _ in
            let current = lock.withLock { attempts += 1; return attempts }
            if current == 1 {
                return (Data(), HTTPResponseMeta(statusCode: 503, headers: ["Retry-After": "0"]))
            }
            let json = "{\"apiKeyName\": \"ci-key\", \"userId\": 42}"
            return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
        }
        let client = CursorCloudClient(
            credentials: creds,
            configuration: CursorCloudClientConfiguration(maxRetryAttempts: 3),
            transport: transport
        )

        let identity = try await client.verifyIdentity()
        #expect(identity.userId == 42)
        #expect(lock.withLock { attempts } == 2)
    }

    @Test("GET is retried on transport failure")
    func testGetRetriedOnTransportError() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let lock = NSLock()
        var attempts = 0
        let transport = MockHTTPTransport { _ in
            let current = lock.withLock { attempts += 1; return attempts }
            if current == 1 {
                throw CursorCloudError.transportError("temporary network drop")
            }
            let json = "{\"apiKeyName\": \"ci-key\", \"userId\": 42}"
            return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
        }
        let client = CursorCloudClient(
            credentials: creds,
            configuration: CursorCloudClientConfiguration(maxRetryAttempts: 3),
            transport: transport
        )

        let identity = try await client.verifyIdentity()
        #expect(identity.userId == 42)
        #expect(lock.withLock { attempts } == 2)
    }
}
