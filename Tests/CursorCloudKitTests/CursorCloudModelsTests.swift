import Foundation
import Testing
@testable import CursorCloudKit

@Suite("CursorCloudKit Models & Errors Tests")
struct CursorCloudModelsTests {
    @Test("Error exit codes and descriptions")
    func testErrorExitCodes() {
        #expect(CursorCloudError.invalidRequest("bad").exitCode == 2)
        #expect(CursorCloudError.missingCredentials.exitCode == 3)
        #expect(CursorCloudError.unauthorized(code: "unauth", message: "no").exitCode == 3)
        #expect(CursorCloudError.notFound(code: nil, message: "404").exitCode == 4)
        #expect(CursorCloudError.conflict(code: "agent_busy", message: "busy").exitCode == 5)
        #expect(CursorCloudError.rateLimited(retryAfterSeconds: 10, message: "slow").exitCode == 6)
        #expect(CursorCloudError.serverError(statusCode: 500, code: nil, message: "err").exitCode == 7)
        #expect(CursorCloudError.transportError("network").exitCode == 7)
        #expect(CursorCloudError.streamInterrupted(lastEventID: nil, reason: "cut").exitCode == 7)
        #expect(CursorCloudError.decodingError("corrupt").exitCode == 1)
    }

    @Test("HTTP status mapping to CursorCloudError")
    func testErrorStatusMapping() {
        let e400 = CursorCloudError(statusCode: 400, payload: nil, defaultMessage: "bad req")
        #expect(e400 == .invalidRequest("bad req"))

        let e401 = CursorCloudError(statusCode: 401, payload: CursorAPIErrorPayload(code: "unauth", message: "no token"))
        #expect(e401 == .unauthorized(code: "unauth", message: "no token"))

        let e404 = CursorCloudError(statusCode: 404, payload: nil)
        #expect(e404 == .notFound(code: nil, message: "HTTP 404"))

        let e409 = CursorCloudError(statusCode: 409, payload: CursorAPIErrorPayload(code: "agent_busy", message: "busy"))
        #expect(e409 == .conflict(code: "agent_busy", message: "busy"))

        let e429 = CursorCloudError(statusCode: 429, payload: nil, retryAfterSeconds: 30)
        #expect(e429 == .rateLimited(retryAfterSeconds: 30, message: "HTTP 429"))

        let e503 = CursorCloudError(statusCode: 503, payload: nil)
        #expect(e503 == .serverError(statusCode: 503, code: nil, message: "HTTP 503"))
    }

    @Test("JSONValue codable and literal expressibility")
    func testJSONValue() throws {
        let val: JSONValue = [
            "name": "agent",
            "count": 42,
            "cost": 0.05,
            "active": true,
            "tags": ["cloud", "swift"],
            "extra": nil
        ]

        let data = try JSONEncoder().encode(val)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        #expect(decoded == val)
    }

    @Test("Resilient CloudAgent decoding from nested and flat formats")
    func testCloudAgentDecoding() throws {
        let jsonNested = """
        {
            "id": "agent_123",
            "name": "RefactorAgent",
            "status": "ARCHIVED",
            "source": {
                "repos": [{ "url": "https://github.com/test/repo", "starting_ref": "main" }],
                "branch": "feat/refactor",
                "pr_url": "https://github.com/test/repo/pull/1"
            },
            "config": {
                "model": { "id": "claude-3-7-sonnet" },
                "env": { "name": "swift6-env" }
            }
        }
        """

        let agent = try JSONDecoder().decode(CloudAgent.self, from: Data(jsonNested.utf8))
        #expect(agent.id == "agent_123")
        #expect(agent.name == "RefactorAgent")
        #expect(agent.archived == true)
        #expect(agent.repos?.first?.url == "https://github.com/test/repo")
        #expect(agent.repos?.first?.startingRef == "main")
        #expect(agent.branch == "feat/refactor")
        #expect(agent.prUrl == "https://github.com/test/repo/pull/1")
        #expect(agent.modelId == "claude-3-7-sonnet")
        #expect(agent.environmentName == "swift6-env")
    }

    @Test("Resilient AgentRun decoding and token accumulation")
    func testAgentRunDecoding() throws {
        let jsonRun = """
        {
            "runId": "run_999",
            "agent_id": "agent_123",
            "status": "FINISHED",
            "duration_ms": 5400,
            "result": {
                "summary": "Completed migration",
                "pullRequestUrl": "https://github.com/test/repo/pull/2"
            },
            "usage": {
                "input_tokens": 100,
                "output_tokens": 50,
                "cached_input_tokens": 20,
                "cost_usd": 0.0045
            }
        }
        """

        let run = try JSONDecoder().decode(AgentRun.self, from: Data(jsonRun.utf8))
        #expect(run.id == "run_999")
        #expect(run.agentId == "agent_123")
        #expect(run.status == .finished)
        #expect(run.durationMs == 5400)
        #expect(run.durationSeconds == 5.4)
        #expect(run.summary == "Completed migration")
        #expect(run.pullRequestUrl == "https://github.com/test/repo/pull/2")
        #expect(run.usage?.inputTokens == 100)
        #expect(run.usage?.outputTokens == 50)
        #expect(run.usage?.promptTokens == 100)
        #expect(run.usage?.completionTokens == 50)

        let accumulated = RunTokenUsage(accumulating: [run.usage!, run.usage!])
        #expect(accumulated.inputTokens == 200)
        #expect(accumulated.outputTokens == 100)
        #expect(accumulated.totalTokens == 300)
    }

    @Test("AgentListPage and RunListPage RandomAccessCollection behavior")
    func testCollections() {
        let runs = [
            AgentRun(id: "r1", status: .running),
            AgentRun(id: "r2", status: .finished)
        ]
        let page = RunListPage(runs: runs, nextCursor: "cursor_abc")
        #expect(page.count == 2)
        #expect(page[0].id == "r1")
        #expect(page[1].id == "r2")
        #expect(page.nextCursor == "cursor_abc")

        var iteratedIDs: [String] = []
        for r in page { iteratedIDs.append(r.id) }
        #expect(iteratedIDs == ["r1", "r2"])
    }

    @Test("AgentRun wrapped envelope, pure steer ack, and git.branches fallback")
    func testWrappedAgentRunAndGitBranches() throws {
        let wrappedJSON = """
        {
            "delivery": "steered",
            "run": {
                "id": "run-abc",
                "status": "CREATING",
                "git": {
                    "branches": [
                        { "repoUrl": "https://github.com/org/repo", "branch": "cursor/fix-1", "prUrl": "https://github.com/org/repo/pull/42" }
                    ]
                }
            }
        }
        """
        let wrappedRun = try JSONDecoder().decode(AgentRun.self, from: Data(wrappedJSON.utf8))
        #expect(wrappedRun.id == "run-abc")
        #expect(wrappedRun.status == .creating)
        #expect(wrappedRun.delivery == "steered")
        #expect(wrappedRun.branch == "cursor/fix-1")
        #expect(wrappedRun.git?.branch == "cursor/fix-1")
        #expect(wrappedRun.pullRequestUrl == "https://github.com/org/repo/pull/42")

        let pureAckJSON = """
        { "delivery": "steered" }
        """
        let ackRun = try JSONDecoder().decode(AgentRun.self, from: Data(pureAckJSON.utf8))
        #expect(ackRun.id == "steered")
        #expect(ackRun.status == .running)
        #expect(ackRun.delivery == "steered")

        let steerReq = CreateRunRequest(prompt: PromptInput("fix it"), delivery: "steer")
        let steerData = try JSONEncoder().encode(steerReq)
        let steerDict = try JSONDecoder().decode([String: JSONValue].self, from: steerData)
        #expect(steerDict["delivery"] == "steer")

        let normalReq = CreateRunRequest(prompt: PromptInput("run it"))
        let normalData = try JSONEncoder().encode(normalReq)
        let normalDict = try JSONDecoder().decode([String: JSONValue].self, from: normalData)
        #expect(normalDict["delivery"] == nil)
    }

    @Test("CloudAgent wrapped envelope, model string, url, and branch fallbacks")
    func testCloudAgentWrappedAndBranchFallbacks() throws {
        let wrappedAgentJSON = """
        {
            "agent": {
                "id": "bc-123",
                "status": "RUNNING",
                "model": "composer-2.5",
                "url": "https://cursor.com/agents/bc-123",
                "source": {
                    "repository": "https://github.com/org/repo",
                    "ref": "main"
                },
                "target": {
                    "branchName": "cursor/feature-x",
                    "prUrl": "https://github.com/org/repo/pull/99"
                }
            }
        }
        """
        let agent = try JSONDecoder().decode(CloudAgent.self, from: Data(wrappedAgentJSON.utf8))
        #expect(agent.id == "bc-123")
        #expect(agent.modelId == "composer-2.5")
        #expect(agent.url == "https://cursor.com/agents/bc-123")
        #expect(agent.branch == "cursor/feature-x")
        #expect(agent.prUrl == "https://github.com/org/repo/pull/99")
        #expect(agent.repos?.first?.url == "https://github.com/org/repo")

        let refFallbackJSON = """
        { "id": "bc-456", "model": { "id": "gpt-5" }, "source": { "ref": "develop" } }
        """
        let refAgent = try JSONDecoder().decode(CloudAgent.self, from: Data(refFallbackJSON.utf8))
        #expect(refAgent.modelId == "gpt-5")
        #expect(refAgent.branch == "develop")
    }

    @Test("CursorAPIErrorPayload decodes nested and flat error shapes")
    func testErrorPayloadShapes() throws {
        let shapes = [
            "{\"error\": {\"code\": \"agent_busy\", \"message\": \"Agent has active run\"}}",
            "{\"code\": \"agent_busy\", \"message\": \"Agent has active run\"}",
            "{\"message\": \"Agent has active run\"}",
            "{\"code\": \"agent_busy\"}"
        ]
        for json in shapes {
            let payload = try JSONDecoder().decode(CursorAPIErrorPayload.self, from: Data(json.utf8))
            #expect(!payload.error.message.isEmpty)
        }
    }

    @Test("CloudEnvironment unwraps envelope and CursorRepositoryInfo derives url")
    func testDiscoveryModelFallbacks() throws {
        let envJSON = """
        { "environment": { "id": "env_1", "name": "swift-env", "owner": "acme" } }
        """
        let env = try JSONDecoder().decode(CloudEnvironment.self, from: Data(envJSON.utf8))
        #expect(env.id == "env_1")
        #expect(env.name == "swift-env")
        #expect(env.owner == "acme")

        let repoJSON = """
        { "owner": "acme", "name": "pet-cli", "default_branch": "main" }
        """
        let repo = try JSONDecoder().decode(CursorRepositoryInfo.self, from: Data(repoJSON.utf8))
        #expect(repo.url == "https://github.com/acme/pet-cli")
        #expect(repo.fullName == "acme/pet-cli")
        #expect(repo.defaultBranch == "main")
    }
}
