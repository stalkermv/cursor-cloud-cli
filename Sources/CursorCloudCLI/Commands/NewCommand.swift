import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud new` (or `cursor-cloud create`).
public enum NewCommand {
    public static func run(context: CLIContext) async throws {
        var promptText: String?

        if let firstArg = context.parsed.positionalArgs.first {
            if firstArg == "-" {
                promptText = context.console.readPipedOrInteractivePrompt()
            } else {
                promptText = context.parsed.positionalArgs.joined(separator: " ")
            }
        } else {
            promptText = context.console.readPipedOrInteractivePrompt()
        }

        guard let prompt = promptText, !prompt.isEmpty else {
            throw CLIError.invalidArguments("Prompt text is required. Pass as argument or pipe via stdin.")
        }

        let repoValues = context.parsed.values(for: "repo")
        let branch = context.parsed.value(for: "branch") ?? context.parsed.value(for: "ref")
        let repos: [RepositorySpec]? = repoValues.isEmpty ? nil : repoValues.map {
            RepositorySpec(url: expandRepository($0), startingRef: branch)
        }

        let model = context.parsed.value(for: "model").map { AgentModelSpec(id: $0) }
        let env = context.parsed.value(for: "env").map { AgentEnvironmentSpec(name: $0) }
        let name = context.parsed.value(for: "name")
        let autoPR = context.parsed.hasFlag("auto-pr")
        let currentBranch = context.parsed.hasFlag("current-branch")
        let imageUrl = context.parsed.value(for: "image")
        let images = imageUrl.map { [PromptImageInput(url: $0)] }
        let promptInput = PromptInput(text: prompt, images: images)

        let shouldWatch = context.parsed.hasFlag("watch") || context.parsed.hasFlag("stream")
        let shouldWait = context.parsed.hasFlag("wait")
        let timeoutSeconds = try RunFormatting.parseTimeoutOption(context.parsed)
        let intervalSeconds = try RunFormatting.parseIntervalOption(context.parsed)

        let client = try context.makeClient()
        let request = CreateAgentRequest(
            prompt: promptInput,
            repos: repos,
            env: env,
            model: model,
            name: name,
            workOnCurrentBranch: currentBranch ? true : nil,
            autoCreatePR: autoPR ? true : nil
        )

        let response = try await client.createAgent(request)
        let agent = response.agent
        let runId = response.run?.id ?? agent.latestRunId

        if shouldWait {
            try await WaitCommand.waitAndOutput(
                client: client,
                agentId: agent.id,
                runId: runId,
                pollIntervalSeconds: intervalSeconds,
                timeoutSeconds: timeoutSeconds,
                context: context
            )
            return
        }

        if shouldWatch {
            if let runId {
                try await WatchCommand.stream(agentId: agent.id, runId: runId, context: context)
            } else if context.console.isJSONMode {
                context.console.printJSON(response)
            } else {
                context.console.printOut("Agent created (\(agent.id)), but no run ID was returned to watch.")
            }
            return
        }

        if context.console.isJSONMode {
            context.console.printJSON(response)
        } else {
            let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
            let green = { (t: String) in ANSIColor.green.wrap(t, enabled: context.console.colorsEnabled) }
            context.console.printOut("\(green("✓ Created agent:")) \(bold(agent.id))")
            if let name = agent.name { context.console.printOut("  Name:   \(name)") }
            if let r = agent.repos?.first?.url { context.console.printOut("  Repo:   \(r)") }
            if let b = agent.branch ?? agent.repos?.first?.startingRef { context.console.printOut("  Branch: \(b)") }
            context.console.printOut("  Status: \(agent.status ?? "ACTIVE")")
        }
    }

    private static func expandRepository(_ input: String) -> String {
        if input.hasPrefix("http://") || input.hasPrefix("https://") || input.hasPrefix("git@") {
            return input
        }
        let parts = input.split(separator: "/")
        if parts.count == 2 {
            return "https://github.com/\(parts[0])/\(parts[1])"
        }
        return input
    }
}
