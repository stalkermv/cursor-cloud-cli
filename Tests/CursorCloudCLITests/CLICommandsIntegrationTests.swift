import Foundation
import Testing
@testable import CursorCloudCLI
@testable import CursorCloudKit

@Suite("CLICommandsIntegration Tests")
struct CLICommandsIntegrationTests {
    @Test("agents list returns formatted table or JSON")
    func testAgentsList() async throws {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { request in
            #expect(request.url?.path == "/v1/agents")
            let agent = CloudAgent(
                id: "bc-agent-123",
                name: "Refactor Task",
                status: "ACTIVE",
                repos: [RepositorySpec(url: "https://github.com/org/repo", startingRef: "main")]
            )
            let page = AgentListPage(agents: [agent], nextCursor: nil)
            let data = try! JSONEncoder().encode(page)
            return (data, HTTPResponseMeta(statusCode: 200, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "agents", "list"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let output = stdout.value.joined(separator: "\n")
        #expect(output.contains("bc-agent-123"))
        #expect(output.contains("Refactor Task"))
        #expect(stderr.value.isEmpty)
    }

    @Test("new command accepts prompt from stdin when '-' passed")
    func testNewWithStdin() async throws {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { request in
            #expect(request.url?.path == "/v1/agents")
            #expect(request.httpMethod == "POST")
            let body = try! JSONDecoder().decode(CreateAgentRequest.self, from: request.httpBody!)
            #expect(body.prompt.text == "Write unit tests for the CLI")
            let agent = CloudAgent(id: "agent-created-456", name: "Unit Tester", status: "ACTIVE")
            let res = CreateAgentResponse(agent: agent)
            let data = try! JSONEncoder().encode(res)
            return (data, HTTPResponseMeta(statusCode: 200, headers: [:]))
        }

        let linesToFeed = LockIsolated<[String]>(["Write unit tests for the CLI"])
        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "new", "-", "--repo", "org/repo"],
            environment: [:],
            stdinReader: { linesToFeed.withValue { arr in arr.isEmpty ? nil : arr.removeFirst() } },
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let output = stdout.value.joined(separator: "\n")
        #expect(output.contains("agent-created-456"))
    }

    @Test("404 Not Found maps to exit code 4")
    func testNotFoundExitCode() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { _ in
            let errorPayload = CursorAPIErrorPayload(code: "NOT_FOUND", message: "Agent agent-missing does not exist")
            let data = try! JSONEncoder().encode(errorPayload)
            return (data, HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "agents", "show", "agent-missing"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.notFound.rawValue)
        #expect(stdout.value.isEmpty)
        #expect(stderr.value.joined().contains("NOT_FOUND"))
    }

    @Test("409 Conflict maps to exit code 5")
    func testConflictExitCode() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { _ in
            let errorPayload = CursorAPIErrorPayload(code: "AGENT_BUSY", message: "Agent is currently busy running a prompt")
            let data = try! JSONEncoder().encode(errorPayload)
            return (data, HTTPResponseMeta(statusCode: 409, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "send", "agent-123", "do work"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.conflict.rawValue)
    }

    @Test("429 Rate Limited maps to exit code 6")
    func testRateLimitedExitCode() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { _ in
            let errorPayload = CursorAPIErrorPayload(code: "RATE_LIMITED", message: "Too many requests")
            let data = try! JSONEncoder().encode(errorPayload)
            return (data, HTTPResponseMeta(statusCode: 429, headers: ["Retry-After": "60"]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "models"],
            environment: ["CURSOR_MAX_RETRIES": "0"],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.rateLimited.rawValue)
    }

    @Test("500 Server Error maps to exit code 7")
    func testServerErrorExitCode() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { _ in
            let errorPayload = CursorAPIErrorPayload(code: "INTERNAL_ERROR", message: "Internal server error")
            let data = try! JSONEncoder().encode(errorPayload)
            return (data, HTTPResponseMeta(statusCode: 500, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "repos"],
            environment: ["CURSOR_MAX_RETRIES": "0"],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.networkOrServerError.rawValue)
    }

    @Test("agents show falls back to getLatestRun for branch, PR, and default model")
    func testAgentsShowFallbacks() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let transport = MockTransport { request in
            if request.url?.path == "/v1/agents/bc-show-1" {
                let json = #"{"id":"bc-show-1","name":"Inspect Me","status":"ACTIVE"}"#
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.url?.path == "/v1/agents/bc-show-1/runs" {
                let json = #"{"runs":[{"id":"run-last-1","status":"FINISHED"}]}"#
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.url?.path == "/v1/agents/bc-show-1/runs/run-last-1" {
                let json = #"{"id":"run-last-1","status":"FINISHED","git":{"branches":[{"branch":"cursor/from-run","prUrl":"https://github.com/org/repo/pull/99"}]},"result":{"summary":"Line 1\nLine 2"}}"#
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "agents", "show", "bc-show-1"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let out = stdout.value.joined(separator: "\n")
        #expect(out.contains("cursor/from-run"))
        #expect(out.contains("(default / auto)"))
        #expect(out.contains("https://github.com/org/repo/pull/99"))
        #expect(out.contains("run-last-1"))
        #expect(stderr.value.isEmpty)
    }

    @Test("send --steer-if-busy retries with delivery steer on 409")
    func testSendSteerIfBusy() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])
        let postAttempts = LockIsolated<Int>(0)

        let transport = MockTransport { request in
            if request.httpMethod == "POST", request.url?.path == "/v1/agents/bc-s/runs" {
                let attempt = postAttempts.withValue { v -> Int in v += 1; return v }
                if attempt == 1 {
                    let err = #"{"error":{"code":"agent_busy","message":"Busy"}}"#
                    return (Data(err.utf8), HTTPResponseMeta(statusCode: 409, headers: [:]))
                }
                let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
                #expect(body.contains("\"delivery\":\"steer\""))
                let ok = #"{"delivery":"steered","run":{"id":"run-steered-1","status":"RUNNING"}}"#
                return (Data(ok.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "--json", "send", "bc-s", "redirect", "--steer-if-busy"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        #expect(stdout.value.joined(separator: "\n").contains("run-steered-1"))
        #expect(stderr.value.isEmpty)
    }
}
