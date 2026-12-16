import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud cancel <agent-id> [--run <run-id>]` (alias `stop`).
public enum CancelCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'cancel <agent-id>'.")
        }

        let explicitRunId = context.parsed.value(for: "run")
        let client = try context.makeClient()

        let runId: String
        if let explicit = explicitRunId {
            runId = explicit
        } else {
            let runs = try await client.listAllRuns(agentId: agentId)
            if let active = runs.first(where: { !$0.status.isTerminal }) {
                runId = active.id
            } else if let latest = runs.first {
                runId = latest.id
            } else {
                throw CLIError.notFound("No runs found to cancel for agent \(agentId).")
            }
        }

        try await client.cancelRun(agentId: agentId, runId: runId)

        if context.console.isJSONMode {
            context.console.printJSON(["status": "cancelled", "agent_id": agentId, "run_id": runId])
        } else {
            let yellow = ANSIColor.yellow.wrap("✓ Cancelled run", enabled: context.console.colorsEnabled)
            context.console.printOut("\(yellow) \(runId) for agent \(agentId)")
        }
    }
}
