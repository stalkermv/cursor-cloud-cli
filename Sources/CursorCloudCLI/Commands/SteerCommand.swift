import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud steer <agent-id> [prompt]`.
public enum SteerCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'steer <agent-id> [prompt]'.")
        }

        let promptText: String?
        if context.parsed.positionalArgs.count > 1 {
            let promptTokens = context.parsed.positionalArgs.dropFirst()
            if promptTokens.first == "-" {
                promptText = context.console.readPipedOrInteractivePrompt()
            } else {
                promptText = promptTokens.joined(separator: " ")
            }
        } else {
            promptText = context.console.readPipedOrInteractivePrompt()
        }

        guard let prompt = promptText, !prompt.isEmpty else {
            throw CLIError.invalidArguments("Steer prompt is required.")
        }

        let shouldWatch = context.parsed.hasFlag("watch") || context.parsed.hasFlag("stream")
        let shouldWait = context.parsed.hasFlag("wait")
        let timeoutSeconds = try RunFormatting.parseTimeoutOption(context.parsed)
        let intervalSeconds = try RunFormatting.parseIntervalOption(context.parsed)
        let client = try context.makeClient()
        let run = try await client.steerAgent(agentId: agentId, text: prompt)

        if shouldWait {
            let targetRunId = try await resolveActiveRunId(from: run, agentId: agentId, client: client)
            try await WaitCommand.waitAndOutput(
                client: client,
                agentId: agentId,
                runId: targetRunId,
                pollIntervalSeconds: intervalSeconds,
                timeoutSeconds: timeoutSeconds,
                context: context
            )
            return
        }

        if shouldWatch {
            let targetRunId = try await resolveActiveRunId(from: run, agentId: agentId, client: client)
            try await WatchCommand.stream(agentId: agentId, runId: targetRunId, context: context)
            return
        }

        if context.console.isJSONMode {
            context.console.printJSON(run)
        } else {
            let green = ANSIColor.green.wrap("✓ Sent steer instruction:", enabled: context.console.colorsEnabled)
            let suffix = run.id == "steered" ? "(delivered to active run)" : "run \(run.id)"
            context.console.printOut("\(green) \(suffix)")
        }
    }

    private static func resolveActiveRunId(
        from run: AgentRun,
        agentId: String,
        client: CursorCloudClient
    ) async throws -> String {
        if run.id != "steered", !run.id.isEmpty {
            return run.id
        }
        let page = try? await client.listRuns(agentId: agentId, limit: 5)
        if let active = page?.runs.first(where: { !$0.status.isTerminal }) {
            return active.id
        }
        if let latest = try? await client.getLatestRun(agentId: agentId) {
            return latest.id
        }
        throw CLIError.notFound("Steer was delivered, but no active run ID could be resolved for agent \(agentId).")
    }
}
