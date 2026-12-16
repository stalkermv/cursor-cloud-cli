import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud wait <agent-id> [run-id] [--timeout <sec>] [--interval <sec>] [--json]`.
public enum WaitCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'wait <agent-id> [run-id]'.")
        }

        let explicitRunId = (context.parsed.positionalArgs.count > 1 ? context.parsed.positionalArgs[1] : nil)
            ?? context.parsed.value(for: "run")
        let timeoutSeconds = try RunFormatting.parseTimeoutOption(context.parsed)
        let intervalSeconds = try RunFormatting.parseIntervalOption(context.parsed)

        let client = try context.makeClient()
        try await waitAndOutput(
            client: client,
            agentId: agentId,
            runId: explicitRunId,
            pollIntervalSeconds: intervalSeconds,
            timeoutSeconds: timeoutSeconds,
            context: context
        )
    }

    public static func waitAndOutput(
        client: CursorCloudClient,
        agentId: String,
        runId: String?,
        pollIntervalSeconds: Double = 2.0,
        timeoutSeconds: Double? = nil,
        context: CLIContext
    ) async throws {
        let finalRun = try await client.waitForRun(
            agentId: agentId,
            runId: runId,
            pollIntervalSeconds: pollIntervalSeconds,
            timeoutSeconds: timeoutSeconds
        )

        if context.console.isJSONMode {
            context.console.printJSON(finalRun)
        } else {
            RunFormatting.printRunDetails(finalRun, context: context)
        }

        switch finalRun.status {
        case .finished:
            return
        case .error:
            let detail = finalRun.error?.message ?? "Run \(finalRun.id) failed with status ERROR."
            throw CLIError(code: "RUN_FAILED", message: detail, exitCode: .generalError)
        case .cancelled:
            throw CLIError(
                code: "RUN_CANCELLED",
                message: "Run \(finalRun.id) was cancelled.",
                exitCode: .generalError
            )
        default:
            throw CLIError(
                code: "RUN_NOT_FINISHED",
                message: "Run \(finalRun.id) ended with status \(finalRun.status.rawValue).",
                exitCode: .generalError
            )
        }
    }
}
