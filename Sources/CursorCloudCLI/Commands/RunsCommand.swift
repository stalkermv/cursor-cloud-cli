import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud runs <agent-id> [run-id] [--latest] [--limit <n>]`.
public enum RunsCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'runs <agent-id> [run-id]'.")
        }

        let explicitRunId = (context.parsed.positionalArgs.count > 1 ? context.parsed.positionalArgs[1] : nil)
            ?? context.parsed.value(for: "run")
        let useLatest = context.parsed.hasFlag("latest")
        let client = try context.makeClient()

        if let runId = explicitRunId {
            let run = try await client.getRun(agentId: agentId, runId: runId)
            outputSingleRun(run, context: context)
            return
        }

        if useLatest {
            guard let latest = try await client.getLatestRun(agentId: agentId) else {
                throw CLIError.notFound("No runs found for agent \(agentId).")
            }
            outputSingleRun(latest, context: context)
            return
        }

        let limit = try context.parsed.value(for: "limit").map {
            try RunFormatting.parsePositiveInt($0, optionName: "limit")
        }
        var runs = try await fetchRuns(client: client, agentId: agentId, limit: limit)

        let includeFull = context.parsed.hasFlag("full")
        if !context.console.isJSONMode || includeFull {
            let enrichCap = includeFull ? runs.count : min(runs.count, 10)
            runs = await client.enrichRunsWithDetails(agentId: agentId, runs: runs, maxCount: enrichCap)
        }

        if context.console.isJSONMode {
            context.console.printJSON(runs)
            return
        }

        if runs.isEmpty {
            context.console.printOut("No runs found for agent \(agentId).")
            return
        }

        context.console.printOut(
            String(format: "%-40@ %-12@ %-12@ %-24@ %@", "RUN ID", "STATUS", "DURATION", "BRANCH", "SUMMARY")
        )
        context.console.printOut(String(repeating: "-", count: 120))
        for r in runs {
            let dur = RunFormatting.durationString(for: r)
            let branch = RunFormatting.resolveBranch(for: r) ?? "-"
            let sum = RunFormatting.firstLineSummary(r.summary ?? r.promptText, maxLength: 50)
            context.console.printOut(
                String(format: "%-40@ %-12@ %-12@ %-24@ %@", r.id, r.status.rawValue, dur, branch, sum)
            )
        }
    }

    private static func outputSingleRun(_ run: AgentRun, context: CLIContext) {
        if context.console.isJSONMode {
            context.console.printJSON(run)
        } else {
            RunFormatting.printRunDetails(run, context: context)
        }
    }

    private static func fetchRuns(
        client: CursorCloudClient,
        agentId: String,
        limit: Int?
    ) async throws -> [AgentRun] {
        guard let limit else {
            return try await client.listAllRuns(agentId: agentId)
        }
        var collected: [AgentRun] = []
        var nextCursor: String?
        var seenCursors: Set<String> = []

        repeat {
            let pageSize = min(50, limit - collected.count)
            let page = try await client.listRuns(agentId: agentId, limit: pageSize, cursor: nextCursor)
            collected.append(contentsOf: page.runs)
            guard collected.count < limit, !page.runs.isEmpty else { break }
            guard let cursor = page.nextCursor, !cursor.isEmpty, seenCursors.insert(cursor).inserted else {
                break
            }
            nextCursor = cursor
        } while true

        return Array(collected.prefix(limit))
    }
}
