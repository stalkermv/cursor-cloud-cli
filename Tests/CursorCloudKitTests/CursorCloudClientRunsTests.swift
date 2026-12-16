import Foundation
import Testing
@testable import CursorCloudKit

@Suite("CursorCloudClient Runs & Wait Tests")
struct CursorCloudClientRunsTests {
    @Test("steerAgent sends delivery steer and decodes wrapped run")
    func testSteerDeliveryAndWrappedResponse() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            #expect(req.httpMethod == "POST")
            #expect(req.url?.path == "/v1/agents/ag_1/runs")
            if let body = req.httpBody,
               let dict = try? JSONDecoder().decode([String: JSONValue].self, from: body) {
                #expect(dict["delivery"] == "steer")
            } else {
                Issue.record("Missing JSON body with delivery: steer")
            }

            let json = """
            {
                "delivery": "steered",
                "run": { "id": "run_steer_1", "status": "RUNNING" }
            }
            """
            return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let run = try await client.steerAgent(agentId: "ag_1", text: "Check tests")
        #expect(run.id == "run_steer_1")
        #expect(run.delivery == "steered")
        #expect(run.status == .running)
    }

    @Test("getLatestRun fetches full run details")
    func testGetLatestRun() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            if req.url?.path == "/v1/agents/ag_1/runs" {
                let json = """
                { "runs": [{ "id": "run_latest", "status": "FINISHED" }] }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            if req.url?.path == "/v1/agents/ag_1/runs/run_latest" {
                let json = """
                {
                    "id": "run_latest",
                    "status": "FINISHED",
                    "durationMs": 4200,
                    "result": { "summary": "Implemented feature" },
                    "git": { "branches": [{ "branch": "cursor/feat", "prUrl": "https://github.com/o/r/pull/5" }] }
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            return (Data(), HTTPResponseMeta(statusCode: 404))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let latest = try await client.getLatestRun(agentId: "ag_1")
        #expect(latest?.id == "run_latest")
        #expect(latest?.summary == "Implemented feature")
        #expect(latest?.branch == "cursor/feat")
        #expect(latest?.pullRequestUrl == "https://github.com/o/r/pull/5")
    }

    @Test("waitForRun polls RUNNING to FINISHED without sleeping")
    func testWaitForRunPollsToTerminal() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        var pollCount = 0
        let lock = NSLock()
        let transport = MockHTTPTransport { req in
            if req.url?.path == "/v1/agents/ag_1/runs/run_1" {
                let current = lock.withLock {
                    pollCount += 1
                    return pollCount
                }
                let status = current < 3 ? "RUNNING" : "FINISHED"
                let json = """
                { "id": "run_1", "status": "\(status)", "summary": "Done on poll \(current)" }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            return (Data(), HTTPResponseMeta(statusCode: 404))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        let finalRun = try await client.waitForRun(
            agentId: "ag_1",
            runId: "run_1",
            pollIntervalSeconds: 0,
            timeoutSeconds: 5
        )
        #expect(finalRun.status == .finished)
        #expect(finalRun.summary == "Done on poll 3")
    }

    @Test("waitForRun resolves via latestRunId fallback and handles no_runs and timeout")
    func testWaitForRunEdgeCases() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        let transport = MockHTTPTransport { req in
            if req.url?.path == "/v1/agents/ag_empty/runs" {
                return (Data("{\"runs\": []}".utf8), HTTPResponseMeta(statusCode: 200))
            }
            if req.url?.path == "/v1/agents/ag_empty" {
                return (Data("{\"id\": \"ag_empty\"}".utf8), HTTPResponseMeta(statusCode: 200))
            }
            if req.url?.path == "/v1/agents/ag_timeout/runs/run_slow" {
                return (Data("{\"id\": \"run_slow\", \"status\": \"RUNNING\"}".utf8), HTTPResponseMeta(statusCode: 200))
            }
            return (Data(), HTTPResponseMeta(statusCode: 404))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        do {
            _ = try await client.waitForRun(agentId: "ag_empty", pollIntervalSeconds: 0)
            Issue.record("Expected no_runs error")
        } catch let err as CursorCloudError {
            #expect(err == .notFound(code: "no_runs", message: "No runs found for agent ag_empty"))
        }

        do {
            _ = try await client.waitForRun(
                agentId: "ag_timeout",
                runId: "run_slow",
                pollIntervalSeconds: 0,
                timeoutSeconds: 0
            )
            Issue.record("Expected timeout error")
        } catch let err as CursorCloudError {
            if case .transportError(let msg) = err {
                #expect(msg.contains("Timed out waiting for run run_slow"))
            } else {
                Issue.record("Expected transportError timeout, got \(err)")
            }
        }
    }

    @Test("waitUntilAgentIdle waits for active runs and enrichRunsWithDetails fills summaries")
    func testWaitUntilIdleAndEnrich() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        var checkCount = 0
        let lock = NSLock()
        let transport = MockHTTPTransport { req in
            if req.url?.path == "/v1/agents/ag_1/runs" {
                let json = """
                { "runs": [{ "id": "run_active", "status": "RUNNING" }] }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            if req.url?.path == "/v1/agents/ag_1/runs/run_active" {
                let n = lock.withLock { checkCount += 1; return checkCount }
                let status = n == 1 ? "RUNNING" : "FINISHED"
                let json = """
                { "id": "run_active", "status": "\(status)", "result": { "summary": "Completed!" } }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200))
            }
            return (Data(), HTTPResponseMeta(statusCode: 404))
        }

        let client = CursorCloudClient(credentials: creds, transport: transport)
        try await client.waitUntilAgentIdle(agentId: "ag_1", pollIntervalSeconds: 0, timeoutSeconds: 5)
        let enriched = await client.enrichRunsWithDetails(
            agentId: "ag_1",
            runs: [AgentRun(id: "run_active", status: .finished)],
            maxCount: 5
        )
        #expect(enriched.first?.summary == "Completed!")
    }

    @Test("streamRun does not retry 401 unauthorized errors")
    func testStreamRunDoesNotRetryUnauthorized() async throws {
        let creds = try CursorCloudCredentials(apiKey: "key_test")
        var attempts = 0
        let lock = NSLock()
        let transport = MockHTTPTransport { _ in
            (Data(), HTTPResponseMeta(statusCode: 200))
        }
        transport.setStreamHandler { _ in
            lock.withLock { attempts += 1 }
            throw CursorCloudError.unauthorized(code: "bad_key", message: "Invalid key")
        }

        let client = CursorCloudClient(
            credentials: creds,
            configuration: CursorCloudClientConfiguration(maxStreamReconnects: 3),
            transport: transport
        )
        do {
            for try await _ in client.streamRun(agentId: "ag_1", runId: "r_1") {}
            Issue.record("Expected unauthorized error")
        } catch let err as CursorCloudError {
            #expect(err == .unauthorized(code: "bad_key", message: "Invalid key"))
        }
        let totalAttempts = lock.withLock { attempts }
        #expect(totalAttempts == 1)
    }
}
