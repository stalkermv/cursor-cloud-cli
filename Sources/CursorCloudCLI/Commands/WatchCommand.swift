import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud watch <agent-id> [--run <run-id>] [--last-event-id <id>]`.
public enum WatchCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'watch <agent-id>'.")
        }

        let explicitRunId = context.parsed.value(for: "run")
            ?? (context.parsed.positionalArgs.count > 1 ? context.parsed.positionalArgs[1] : nil)
        let client = try context.makeClient()

        let runId: String
        if let explicit = explicitRunId {
            runId = explicit
        } else {
            let agent = try await client.getAgent(id: agentId)
            if let latest = agent.latestRunId {
                runId = latest
            } else {
                let runs = try await client.listAllRuns(agentId: agentId)
                guard let first = runs.first else {
                    throw CLIError.notFound("No runs found for agent \(agentId).")
                }
                runId = first.id
            }
        }

        try await stream(agentId: agentId, runId: runId, context: context)
    }

    public static func stream(agentId: String, runId: String, context: CLIContext) async throws {
        let client = try context.makeClient()
        let lastEventId = context.parsed.value(for: "last-event-id")
        let stream = client.streamRun(agentId: agentId, runId: runId, lastEventID: lastEventId)

        let colors = context.console.colorsEnabled
        var terminalFailure: CLIError?
        for try await event in stream {
            if context.console.isJSONMode {
                context.console.printJSONLine(event)
                switch event.payload {
                case .error(let code, let message):
                    terminalFailure = CLIError(code: code ?? "RUN_FAILED", message: message, exitCode: .generalError)
                case .status(_, .error):
                    terminalFailure = CLIError(code: "RUN_FAILED", message: "Run \(runId) failed with status ERROR.", exitCode: .generalError)
                case .status(_, .cancelled):
                    terminalFailure = CLIError(code: "RUN_CANCELLED", message: "Run \(runId) was cancelled.", exitCode: .generalError)
                default:
                    break
                }
                continue
            }

            switch event.payload {
            case .status(_, let status):
                let tag = ANSIColor.blue.wrap("[status]", enabled: colors)
                context.console.printOut("\(tag) \(status.rawValue)")
                if status == .error {
                    terminalFailure = CLIError(code: "RUN_FAILED", message: "Run \(runId) failed with status ERROR.", exitCode: .generalError)
                } else if status == .cancelled {
                    terminalFailure = CLIError(code: "RUN_CANCELLED", message: "Run \(runId) was cancelled.", exitCode: .generalError)
                }
            case .thinking(let delta, _):
                let tag = ANSIColor.gray.wrap("[thinking]", enabled: colors)
                context.console.printOut("\(tag) \(delta)")
            case .assistant(let delta, _):
                context.console.printOut(delta)
            case .toolCall(_, let name, let status, _, _):
                let tag = ANSIColor.yellow.wrap("[tool: \(name)]", enabled: colors)
                let detail = status ?? ""
                context.console.printOut("\(tag) \(detail)")
            case .interactionUpdate(_, let delta, _):
                if let delta, !delta.isEmpty {
                    context.console.printOut(delta)
                }
            case .result(let summary, _, _, _):
                let tag = ANSIColor.green.wrap("[result]", enabled: colors)
                if let summary {
                    context.console.printOut("\(tag) \(summary)")
                }
            case .error(let code, let message):
                let tag = ANSIColor.red.wrap("[error]", enabled: colors)
                let prefix = code.map { "(\($0)) " } ?? ""
                context.console.printErr("\(tag) \(prefix)\(message)")
                terminalFailure = CLIError(code: code ?? "RUN_FAILED", message: message, exitCode: .generalError)
            case .done:
                let tag = ANSIColor.green.wrap("[done]", enabled: colors)
                context.console.printOut("\(tag) Run \(runId) completed.")
            case .heartbeat, .unknown:
                break
            }
        }

        if let terminalFailure {
            throw terminalFailure
        }
    }
}
