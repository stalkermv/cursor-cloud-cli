import Foundation
import Testing
@testable import CursorCloudCLI
@testable import CursorCloudKit

@Suite("CLI Enhancements & Regression Tests")
struct CLIEnhancementsTests {
    @Test("JSON output does not escape forward slashes")
    func testJSONWithoutEscapingSlashes() throws {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])
        let console = ConsoleIO(
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            isJSONMode: true
        )

        struct Sample: Encodable {
            let branch: String
            let url: String
        }
        let sample = Sample(branch: "cursor/fix-cli", url: "https://github.com/org/repo/pull/42")
        console.printJSON(sample)
        console.printJSONLine(sample)
        console.emitError(CLIError.general("Failed at /tmp/file"))

        let outText = stdout.value.joined(separator: "\n")
        #expect(outText.contains("cursor/fix-cli"))
        #expect(outText.contains("https://github.com/org/repo/pull/42"))
        #expect(!outText.contains("\\/"))

        let errText = stderr.value.joined(separator: "\n")
        #expect(errText.contains("/tmp/file"))
        #expect(!errText.contains("\\/"))
    }

    @Test("send decodes wrapped run envelope and supports --steer and --wait")
    func testSendWrappedEnvelopeAndWait() async throws {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])
        let requestCount = LockIsolated<Int>(0)

        let transport = MockTransport { request in
            let count = requestCount.withValue { c -> Int in c += 1; return c }
            if request.httpMethod == "POST", request.url?.path == "/v1/agents/bc-123/runs" {
                let body = String(data: request.httpBody ?? Data(), encoding: .utf8) ?? ""
                #expect(body.contains("\"delivery\":\"steer\""))
                let json = """
                {
                  "delivery": "steered",
                  "run": {
                    "id": "run-11111111-2222-3333-4444-555555555555",
                    "agentId": "bc-123",
                    "status": "CREATING"
                  }
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.httpMethod == "GET", request.url?.path == "/v1/agents/bc-123/runs/run-11111111-2222-3333-4444-555555555555" {
                let status = count == 2 ? "RUNNING" : "FINISHED"
                let json = """
                {
                  "id": "run-11111111-2222-3333-4444-555555555555",
                  "agentId": "bc-123",
                  "status": "\(status)",
                  "durationMs": 1500,
                  "git": { "branches": [{ "branch": "cursor/fix", "prUrl": "https://github.com/org/repo/pull/7" }] },
                  "result": { "summary": "All tests pass" }
                }
                """
                return (Data(json.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "--json", "send", "bc-123", "run tests", "--steer", "--wait", "--interval", "0"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let outText = stdout.value.joined(separator: "\n")
        #expect(outText.contains("\"status\" : \"FINISHED\""))
        #expect(outText.contains("https://github.com/org/repo/pull/7"))
        #expect(!outText.contains("\\/"))
        #expect(stderr.value.isEmpty)
    }

    @Test("send on busy agent returns actionable 409 conflict with active run ID")
    func testSendBusy409ActionableError() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let transport = MockTransport { request in
            if request.httpMethod == "POST", request.url?.path == "/v1/agents/bc-busy/runs" {
                let err = #"{"error":{"code":"agent_busy","message":"Agent has an active run"}}"#
                return (Data(err.utf8), HTTPResponseMeta(statusCode: 409, headers: [:]))
            }
            if request.httpMethod == "GET", request.url?.path == "/v1/agents/bc-busy/runs" {
                let list = #"{"runs":[{"id":"run-active-999","status":"RUNNING"}]}"#
                return (Data(list.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.httpMethod == "GET", request.url?.path == "/v1/agents/bc-busy/runs/run-active-999" {
                let detail = #"{"id":"run-active-999","status":"RUNNING"}"#
                return (Data(detail.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "send", "bc-busy", "do more work"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.conflict.rawValue)
        let errText = stderr.value.joined(separator: "\n")
        #expect(errText.contains("run-active-999"))
        #expect(errText.contains("RUNNING"))
        #expect(errText.contains("cursor-cloud steer bc-busy"))
        #expect(errText.contains("cursor-cloud wait bc-busy"))
        #expect(errText.contains("--wait-idle"))
    }

    @Test("send --wait-idle waits for active run then dispatches")
    func testSendWaitIdle() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])
        let pollCalls = LockIsolated<Int>(0)

        let transport = MockTransport { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/agents/bc-idle/runs" {
                let list = #"{"runs":[{"id":"run-prev","status":"RUNNING"}]}"#
                return (Data(list.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.httpMethod == "GET", request.url?.path == "/v1/agents/bc-idle/runs/run-prev" {
                let c = pollCalls.withValue { v -> Int in v += 1; return v }
                let status = c == 1 ? "RUNNING" : "FINISHED"
                let detail = #"{"id":"run-prev","status":"\#(status)"}"#
                return (Data(detail.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.httpMethod == "POST", request.url?.path == "/v1/agents/bc-idle/runs" {
                let created = #"{"run":{"id":"run-next","status":"CREATING"}}"#
                return (Data(created.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "--json", "send", "bc-idle", "follow up", "--wait-idle", "--interval", "0"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        #expect(stdout.value.joined(separator: "\n").contains("run-next"))
        #expect(stderr.value.isEmpty)
    }

    @Test("runs --latest --json returns single full AgentRun object")
    func testRunsLatestJSON() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let transport = MockTransport { request in
            if request.url?.path == "/v1/agents/bc-1/runs" {
                let list = #"{"runs":[{"id":"run-latest-1","status":"FINISHED"}]}"#
                return (Data(list.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.url?.path == "/v1/agents/bc-1/runs/run-latest-1" {
                let detail = """
                {
                  "id": "run-latest-1",
                  "status": "FINISHED",
                  "durationMs": 4200,
                  "git": { "branches": [{ "branch": "cursor/latest-branch" }] },
                  "result": { "summary": "## Completed\\nFixed all bugs" }
                }
                """
                return (Data(detail.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "--json", "runs", "bc-1", "--latest"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let out = stdout.value.joined(separator: "\n")
        #expect(out.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"))
        #expect(out.contains("run-latest-1"))
        #expect(out.contains("cursor/latest-branch"))
        #expect(out.contains("Fixed all bugs"))
    }

    @Test("runs table enriches summaries, formats branches and live duration")
    func testRunsTableFormatting() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])
        let recentDate = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-12))

        let transport = MockTransport { request in
            if request.url?.path == "/v1/agents/bc-tbl/runs" {
                let list = """
                {
                  "runs": [
                    {"id": "run-11111111-1111-1111-1111-111111111111", "status": "RUNNING", "createdAt": "\(recentDate)"},
                    {"id": "run-22222222-2222-2222-2222-222222222222", "status": "FINISHED", "durationMs": 3200}
                  ]
                }
                """
                return (Data(list.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.url?.path == "/v1/agents/bc-tbl/runs/run-11111111-1111-1111-1111-111111111111" {
                let d1 = #"{"id":"run-11111111-1111-1111-1111-111111111111","status":"RUNNING","createdAt":"\#(recentDate)","prompt":{"text":"Working on tests"}}"#
                return (Data(d1.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.url?.path == "/v1/agents/bc-tbl/runs/run-22222222-2222-2222-2222-222222222222" {
                let d2 = """
                {"id":"run-22222222-2222-2222-2222-222222222222","status":"FINISHED","durationMs":3200,"git":{"branches":[{"branch":"cursor/feat"}]},"result":{"summary":"## Done\\nSecond line"}}
                """
                return (Data(d2.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "runs", "bc-tbl"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let out = stdout.value.joined(separator: "\n")
        #expect(out.contains("run-11111111-1111-1111-1111-111111111111"))
        #expect(out.contains("(live)"))
        #expect(out.contains("cursor/feat"))
        #expect(out.contains("Done"))
        #expect(!out.contains("## Done"))
    }

    @Test("wait command outputs run JSON and exits 1 when run ends in ERROR")
    func testWaitCommandErrorExitCode() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let transport = MockTransport { request in
            if request.url?.path == "/v1/agents/bc-w/runs" {
                let list = #"{"runs":[{"id":"run-err-1","status":"ERROR"}]}"#
                return (Data(list.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            if request.url?.path == "/v1/agents/bc-w/runs/run-err-1" {
                let detail = #"{"id":"run-err-1","status":"ERROR","error":{"code":"exec_fail","message":"Build failed"}}"#
                return (Data(detail.utf8), HTTPResponseMeta(statusCode: 200, headers: [:]))
            }
            return (Data("{}".utf8), HTTPResponseMeta(statusCode: 404, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "test-key", "--json", "wait", "bc-w", "--interval", "0"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )

        let code = await app.run()
        #expect(code == ExitCode.generalError.rawValue)
        #expect(stdout.value.joined(separator: "\n").contains("run-err-1"))
        #expect(stderr.value.joined(separator: "\n").contains("RUN_FAILED"))
    }
}
