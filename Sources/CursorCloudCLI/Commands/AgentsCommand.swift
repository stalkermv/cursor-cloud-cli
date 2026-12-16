import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud agents` command and subcommands.
public enum AgentsCommand {
    public static func run(context: CLIContext) async throws {
        let sub = context.parsed.commandPath.count > 1 ? context.parsed.commandPath[1] : "list"
        switch sub {
        case "list":
            try await list(context: context)
        case "show":
            try await show(context: context)
        case "search":
            try await search(context: context)
        case "archive":
            try await archive(context: context)
        case "unarchive":
            try await unarchive(context: context)
        case "delete":
            try await delete(context: context)
        default:
            try await show(context: context, explicitId: sub)
        }
    }

    private static func list(context: CLIContext) async throws {
        let client = try context.makeClient()
        let repo = context.parsed.value(for: "repo")
        let status = context.parsed.value(for: "status")
        let includeArchived = context.parsed.hasFlag("all") || !context.parsed.hasFlag("no-archived")
        let limit = try context.parsed.value(for: "limit").map {
            try RunFormatting.parsePositiveInt($0, optionName: "limit")
        }

        var agents = try await client.listAllAgents(
            includeArchived: includeArchived,
            repoFilter: repo,
            statusFilter: status
        )
        if let limit {
            agents = Array(agents.prefix(limit))
        }

        if context.console.isJSONMode {
            context.console.printJSON(agents)
        } else {
            if agents.isEmpty {
                context.console.printOut("No agents found.")
                return
            }
            context.console.printOut(
                String(format: "%-39@ %-24@ %-12@ %-28@ %@", "AGENT ID", "NAME", "STATUS", "REPO", "BRANCH")
            )
            context.console.printOut(String(repeating: "-", count: 118))
            for a in agents {
                let name = a.name ?? "(unnamed)"
                let repoStr = a.repos?.first?.url ?? "-"
                let branchStr = a.branch ?? a.repos?.first?.startingRef ?? "-"
                let statusStr = a.status ?? (a.archived == true ? "ARCHIVED" : "ACTIVE")
                context.console.printOut(
                    String(format: "%-39@ %-24@ %-12@ %-28@ %@", a.id, name, statusStr, repoStr, branchStr)
                )
            }
        }
    }

    private static func show(context: CLIContext, explicitId: String? = nil) async throws {
        guard let id = explicitId ?? context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'agents show <id>'.")
        }
        let client = try context.makeClient()
        let agent = try await client.getAgent(id: id)

        var latestRun: AgentRun?
        if let runId = agent.latestRunId {
            latestRun = try? await client.getRun(agentId: id, runId: runId)
        }
        if latestRun == nil {
            latestRun = try? await client.getLatestRun(agentId: id)
        }

        if context.console.isJSONMode {
            struct ShowResponse: Encodable {
                let agent: CloudAgent
                let latestRun: AgentRun?
            }
            context.console.printJSON(ShowResponse(agent: agent, latestRun: latestRun))
        } else {
            let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
            let branchStr = agent.branch
                ?? latestRun.flatMap(RunFormatting.resolveBranch(for:))
                ?? agent.repos?.first?.startingRef
                ?? "-"
            let prUrl = agent.prUrl
                ?? latestRun.flatMap(RunFormatting.resolvePRUrl(for:))
                ?? agent.repos?.first?.prUrl

            context.console.printOut(bold("Agent: \(agent.id)"))
            context.console.printOut("Name:        \(agent.name ?? "(none)")")
            context.console.printOut("Status:      \(agent.status ?? "-")")
            context.console.printOut("Repository:  \(agent.repos?.first?.url ?? "-")")
            context.console.printOut("Branch:      \(branchStr)")
            context.console.printOut("Model:       \(agent.modelId ?? "(default / auto)")")
            context.console.printOut("Environment: \(agent.environmentName ?? "-")")
            context.console.printOut("Archived:    \(agent.archived == true ? "Yes" : "No")")
            if let prUrl {
                context.console.printOut("PR URL:      \(prUrl)")
            }
            if let latestRun {
                context.console.printOut("\nLatest Run (\(latestRun.id)):")
                context.console.printOut("  Status:    \(latestRun.status.rawValue)")
                if let summary = latestRun.summary {
                    let formatted = RunFormatting.formatMultilineField(summary, indent: "             ")
                    context.console.printOut("  Summary:   \(formatted)")
                }
                if let err = latestRun.error {
                    context.console.printOut("  Error:     \(err.message)")
                }
            }
        }
    }

    private static func search(context: CLIContext) async throws {
        guard let query = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Search query is required for 'agents search <query>'.")
        }
        let client = try context.makeClient()
        let results = try await client.listAllAgents(includeArchived: true, searchQuery: query)

        if context.console.isJSONMode {
            context.console.printJSON(results)
        } else {
            if results.isEmpty {
                context.console.printOut("No agents matched query '\(query)'.")
                return
            }
            for a in results {
                let repo = a.repos?.first?.url ?? ""
                context.console.printOut("\(a.id)\t\(a.name ?? "")\t\(a.status ?? "")\t\(repo)")
            }
        }
    }

    private static func archive(context: CLIContext) async throws {
        guard let id = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID required for 'agents archive <id>'.")
        }
        let client = try context.makeClient()
        try await client.archiveAgent(id: id)
        if context.console.isJSONMode { context.console.printJSON(["status": "archived", "id": id]) }
        else { context.console.printOut("✓ Archived agent \(id)") }
    }

    private static func unarchive(context: CLIContext) async throws {
        guard let id = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID required for 'agents unarchive <id>'.")
        }
        let client = try context.makeClient()
        try await client.unarchiveAgent(id: id)
        if context.console.isJSONMode { context.console.printJSON(["status": "unarchived", "id": id]) }
        else { context.console.printOut("✓ Unarchived agent \(id)") }
    }

    private static func delete(context: CLIContext) async throws {
        guard let id = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID required for 'agents delete <id>'.")
        }
        let client = try context.makeClient()
        try await client.deleteAgent(id: id)
        if context.console.isJSONMode { context.console.printJSON(["status": "deleted", "agent_id": id]) }
        else { context.console.printOut("✓ Permanently deleted agent \(id)") }
    }
}
