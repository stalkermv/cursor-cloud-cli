import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud usage <agent-id>`.
public enum UsageCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'usage <agent-id>'.")
        }

        let client = try context.makeClient()
        let result = try await client.aggregateUsage(agentId: agentId)

        let durationSeconds = Double(result.totalDurationMs) / 1000.0
        let totalTokens = result.totalUsage.totalTokens ?? ((result.totalUsage.inputTokens ?? 0) + (result.totalUsage.outputTokens ?? 0))
        let promptTokens = result.totalUsage.inputTokens ?? 0
        let completionTokens = result.totalUsage.outputTokens ?? 0
        let costUSD = result.totalUsage.costUsd ?? 0.0

        struct UsageSummary: Encodable {
            let agentId: String
            let runCount: Int
            let totalDurationSeconds: Double
            let promptTokens: Int
            let completionTokens: Int
            let totalTokens: Int
            let estimatedCostUSD: Double
        }

        let summary = UsageSummary(
            agentId: agentId,
            runCount: result.runs.count,
            totalDurationSeconds: durationSeconds,
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            totalTokens: totalTokens,
            estimatedCostUSD: costUSD
        )

        if context.console.isJSONMode {
            context.console.printJSON(summary)
        } else {
            let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
            context.console.printOut(bold("Usage Summary for Agent: \(agentId)"))
            context.console.printOut(String(repeating: "-", count: 48))
            context.console.printOut("Total Runs:         \(result.runs.count)")
            context.console.printOut("Total Duration:     \(String(format: "%.1f", durationSeconds))s")
            context.console.printOut("Prompt Tokens:      \(promptTokens)")
            context.console.printOut("Completion Tokens:  \(completionTokens)")
            context.console.printOut("Total Tokens:       \(totalTokens)")
            context.console.printOut("Estimated Cost:     $\(String(format: "%.4f", costUSD))")
        }
    }
}
