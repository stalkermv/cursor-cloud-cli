import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension CursorCloudClient {
    public func listRuns(
        agentId: String,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> RunListPage {
        var items: [URLQueryItem] = []
        if let limit { items.append(URLQueryItem(name: "limit", value: String(limit))) }
        if let cursor { items.append(URLQueryItem(name: "cursor", value: cursor)) }

        return try await send(
            method: "GET",
            path: "/v1/agents/\(agentId)/runs",
            queryItems: items.isEmpty ? nil : items
        )
    }

    public func listAllRuns(agentId: String) async throws -> [AgentRun] {
        var allRuns: [AgentRun] = []
        var nextCursor: String?
        var seenCursors: Set<String> = []

        repeat {
            let page = try await listRuns(agentId: agentId, limit: 50, cursor: nextCursor)
            allRuns.append(contentsOf: page.runs)
            nextCursor = page.nextCursor
            if page.runs.isEmpty {
                break
            }
            if let cursor = nextCursor {
                if cursor.isEmpty || !seenCursors.insert(cursor).inserted {
                    break
                }
            }
        } while nextCursor != nil

        return allRuns
    }

    public func getRun(agentId: String, runId: String) async throws -> AgentRun {
        try await send(method: "GET", path: "/v1/agents/\(agentId)/runs/\(runId)")
    }

    public func createRun(agentId: String, request: CreateRunRequest) async throws -> AgentRun {
        try await send(method: "POST", path: "/v1/agents/\(agentId)/runs", body: request)
    }

    public func steerAgent(
        agentId: String,
        text: String,
        images: [PromptImageInput]? = nil
    ) async throws -> AgentRun {
        let request = CreateRunRequest(prompt: PromptInput(text: text, images: images), delivery: "steer")
        return try await createRun(agentId: agentId, request: request)
    }

    public func cancelRun(agentId: String, runId: String) async throws {
        try await sendVoid(method: "POST", path: "/v1/agents/\(agentId)/runs/\(runId)/cancel")
    }

    public func getLatestRun(agentId: String) async throws -> AgentRun? {
        guard let runId = try await resolveLatestRunId(agentId: agentId) else {
            return nil
        }
        return try await getRun(agentId: agentId, runId: runId)
    }

    public func waitForRun(
        agentId: String,
        runId: String? = nil,
        pollIntervalSeconds: Double = 2.0,
        timeoutSeconds: Double? = nil
    ) async throws -> AgentRun {
        let targetRunId: String
        if let runId, !runId.isEmpty {
            targetRunId = runId
        } else if let resolved = try await resolveLatestRunId(agentId: agentId) {
            targetRunId = resolved
        } else {
            throw CursorCloudError.notFound(
                code: "no_runs",
                message: "No runs found for agent \(agentId)"
            )
        }

        let startTime = Date()
        while true {
            try Task.checkCancellation()
            let run = try await getRun(agentId: agentId, runId: targetRunId)
            if run.status.isTerminal {
                return run
            }

            if let timeoutSeconds {
                let elapsed = Date().timeIntervalSince(startTime)
                if elapsed >= timeoutSeconds {
                    throw CursorCloudError.transportError(
                        "Timed out waiting for run \(targetRunId) after \(Int(timeoutSeconds))s (last status: \(run.status.rawValue))"
                    )
                }
                let remaining = max(0, timeoutSeconds - elapsed)
                let delay = min(max(0, pollIntervalSeconds), remaining)
                if delay > 0 {
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                } else {
                    await Task.yield()
                }
            } else if pollIntervalSeconds > 0 {
                try await Task.sleep(nanoseconds: UInt64(pollIntervalSeconds * 1_000_000_000))
            } else {
                await Task.yield()
            }
        }
    }

    public func waitUntilAgentIdle(
        agentId: String,
        pollIntervalSeconds: Double = 2.0,
        timeoutSeconds: Double? = nil
    ) async throws {
        let startTime = Date()
        let page = try await listRuns(agentId: agentId, limit: 5)
        let activeRuns = page.runs.filter { !$0.status.isTerminal }

        for activeRun in activeRuns {
            let remaining = timeoutSeconds.map { max(0, $0 - Date().timeIntervalSince(startTime)) }
            _ = try await waitForRun(
                agentId: agentId,
                runId: activeRun.id,
                pollIntervalSeconds: pollIntervalSeconds,
                timeoutSeconds: remaining
            )
        }
    }

    public func enrichRunsWithDetails(
        agentId: String,
        runs: [AgentRun],
        maxCount: Int = 10
    ) async -> [AgentRun] {
        guard !runs.isEmpty, maxCount > 0 else { return runs }
        let limit = min(runs.count, maxCount)
        var enriched = runs

        await withTaskGroup(of: (Int, AgentRun).self) { group in
            for idx in 0..<limit {
                let run = runs[idx]
                guard run.summary == nil || run.git == nil else { continue }
                group.addTask {
                    if let detailed = try? await self.getRun(agentId: agentId, runId: run.id) {
                        return (idx, detailed)
                    }
                    return (idx, run)
                }
            }
            for await (idx, detailed) in group {
                enriched[idx] = detailed
            }
        }
        return enriched
    }

    public func aggregateUsage(
        agentId: String
    ) async throws -> (runs: [AgentRun], totalUsage: RunTokenUsage, totalDurationMs: Int) {
        let runs = try await listAllRuns(agentId: agentId)
        let usages = runs.compactMap(\.usage)
        let totalUsage = RunTokenUsage(accumulating: usages)
        let totalDurationMs = runs.reduce(0) { $0 + ($1.durationMs ?? 0) }
        return (runs: runs, totalUsage: totalUsage, totalDurationMs: totalDurationMs)
    }

    private func resolveLatestRunId(agentId: String) async throws -> String? {
        do {
            let page = try await listRuns(agentId: agentId, limit: 1)
            if let runId = page.runs.first?.id, !runId.isEmpty {
                return runId
            }
            return try? await getAgent(id: agentId).latestRunId
        } catch CursorCloudError.notFound {
            let agent = try? await getAgent(id: agentId)
            return agent?.latestRunId
        }
    }
}
