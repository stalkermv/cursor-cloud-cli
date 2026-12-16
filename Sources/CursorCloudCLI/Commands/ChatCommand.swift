import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud chat <agent-id> [--run <run-id>]` line-oriented REPL.
public enum ChatCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'chat <agent-id>'.")
        }

        let client = try context.makeClient()
        let agent = try await client.getAgent(id: agentId)
        let runs = try await client.listAllRuns(agentId: agentId)

        let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
        let cyan = { (t: String) in ANSIColor.cyan.wrap(t, enabled: context.console.colorsEnabled) }
        let gray = { (t: String) in ANSIColor.gray.wrap(t, enabled: context.console.colorsEnabled) }

        context.console.printOut(bold("Cursor Cloud Agent Chat: \(agent.id)"))
        if let name = agent.name { context.console.printOut("Name: \(name)") }
        context.console.printOut(gray("Note: Cursor v1 API provides run summaries and live SSE streaming (not full historical transcripts)."))
        context.console.printOut(String(repeating: "-", count: 64))

        if !runs.isEmpty {
            context.console.printOut("Recent Runs (\(runs.count)):")
            for r in runs.prefix(5) {
                let status = r.status.rawValue
                let summary = r.summary ?? r.promptText ?? "(no description)"
                context.console.printOut("  [\(r.id)] \(status) - \(summary)")
            }
        }

        // If there's an active run, stream it first
        if let latest = runs.first, !latest.status.isTerminal {
            context.console.printOut("\nAttaching to active run \(latest.id)...")
            try await WatchCommand.stream(agentId: agentId, runId: latest.id, context: context)
        }

        context.console.printOut("\nEnter commands (:steer <msg>, :cancel, :runs, :status, :quit) or type a prompt:")

        while true {
            context.console.printOut(cyan("> "))
            guard let line = context.console.stdinReader()?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                break
            }
            if line.isEmpty { continue }

            if line == ":quit" || line == ":exit" || line == "exit" || line == "quit" {
                context.console.printOut("Exiting chat session.")
                break
            } else if line.hasPrefix(":steer ") {
                let instruction = String(line.dropFirst(7))
                let steerRun = try await client.steerAgent(agentId: agentId, text: instruction)
                let targetId: String?
                if steerRun.id != "steered", !steerRun.id.isEmpty {
                    targetId = steerRun.id
                } else {
                    let curRuns = try? await client.listRuns(agentId: agentId, limit: 5)
                    if let activeId = curRuns?.runs.first(where: { !$0.status.isTerminal })?.id {
                        targetId = activeId
                    } else {
                        targetId = (try? await client.getLatestRun(agentId: agentId))?.id
                    }
                }
                if let targetId {
                    try await WatchCommand.stream(agentId: agentId, runId: targetId, context: context)
                } else {
                    context.console.printOut("Steer instruction delivered.")
                }
            } else if line == ":cancel" {
                let curRuns = try await client.listAllRuns(agentId: agentId)
                if let active = curRuns.first(where: { !$0.status.isTerminal }) {
                    try await client.cancelRun(agentId: agentId, runId: active.id)
                    context.console.printOut("Cancelled active run \(active.id).")
                } else {
                    context.console.printOut("No active run to cancel.")
                }
            } else if line == ":runs" {
                let curRuns = try await client.listAllRuns(agentId: agentId)
                for r in curRuns {
                    context.console.printOut("  \(r.id) [\(r.status.rawValue)] \(r.summary ?? r.promptText ?? "")")
                }
            } else if line == ":status" {
                let curAgent = try await client.getAgent(id: agentId)
                context.console.printOut("Agent \(curAgent.id) status: \(curAgent.status ?? "ACTIVE")")
            } else {
                let request = CreateRunRequest(prompt: PromptInput(text: line))
                let newRun = try await client.createRun(agentId: agentId, request: request)
                try await WatchCommand.stream(agentId: agentId, runId: newRun.id, context: context)
            }
        }
    }
}
