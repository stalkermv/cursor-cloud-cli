import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud send <agent-id> [prompt]`.
public enum SendCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'send <agent-id> [prompt]'.")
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
            throw CLIError.invalidArguments("Prompt text is required for send.")
        }

        let model = context.parsed.value(for: "model").map { AgentModelSpec(id: $0) }
        let imageUrl = context.parsed.value(for: "image")
        let images = imageUrl.map { [PromptImageInput(url: $0)] }
        let shouldWatch = context.parsed.hasFlag("watch") || context.parsed.hasFlag("stream")
        let shouldWait = context.parsed.hasFlag("wait")
        let waitIdle = context.parsed.hasFlag("wait-idle")
        let steer = context.parsed.hasFlag("steer")
        let steerIfBusy = context.parsed.hasFlag("steer-if-busy")
        let timeoutSeconds = try RunFormatting.parseTimeoutOption(context.parsed)
        let intervalSeconds = try RunFormatting.parseIntervalOption(context.parsed)

        let client = try context.makeClient()
        if waitIdle {
            try await client.waitUntilAgentIdle(
                agentId: agentId,
                pollIntervalSeconds: intervalSeconds,
                timeoutSeconds: timeoutSeconds
            )
        }

        let delivery: String? = steer ? "steer" : nil
        let promptInput = PromptInput(text: prompt, images: images)
        let run = try await dispatchRun(
            client: client,
            agentId: agentId,
            request: CreateRunRequest(prompt: promptInput, model: model, delivery: delivery),
            steerIfBusy: steerIfBusy
        )

        if shouldWait {
            let targetRunId = try await resolveRunId(run, agentId: agentId, client: client)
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
            let targetRunId = try await resolveRunId(run, agentId: agentId, client: client)
            try await WatchCommand.stream(agentId: agentId, runId: targetRunId, context: context)
            return
        }

        if context.console.isJSONMode {
            context.console.printJSON(run)
        } else {
            let green = ANSIColor.green.wrap("✓ Dispatched run:", enabled: context.console.colorsEnabled)
            context.console.printOut("\(green) \(run.id) (status: \(run.status.rawValue))")
        }
    }

    private static func dispatchRun(
        client: CursorCloudClient,
        agentId: String,
        request: CreateRunRequest,
        steerIfBusy: Bool
    ) async throws -> AgentRun {
        do {
            return try await client.createRun(agentId: agentId, request: request)
        } catch CursorCloudError.conflict(let code, let message) {
            if steerIfBusy, request.delivery == nil {
                let steerRequest = CreateRunRequest(
                    prompt: request.prompt,
                    model: request.model,
                    mode: request.mode,
                    delivery: "steer"
                )
                return try await client.createRun(agentId: agentId, request: steerRequest)
            }
            let activeRun = try? await client.getLatestRun(agentId: agentId)
            let activeInfo = activeRun.map { " with run \($0.id) (\($0.status.rawValue))" } ?? ""
            let detail = code.map { "\($0): \(message)" } ?? message
            throw CLIError.conflict(
                "Agent \(agentId) is currently busy\(activeInfo) (\(detail)). "
                    + "Use 'cursor-cloud steer \(agentId) \"...\"' to steer the active run, "
                    + "'cursor-cloud wait \(agentId)' to wait for it, or pass '--wait-idle' to 'send'."
            )
        }
    }

    private static func resolveRunId(
        _ run: AgentRun,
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
        throw CLIError.notFound("Dispatched steer instruction, but no active run ID was found for agent \(agentId).")
    }
}
