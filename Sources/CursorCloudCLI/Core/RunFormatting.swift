import Foundation
import CursorCloudKit

/// Shared formatting and display helpers for agent runs.
public enum RunFormatting {
    public static func parseISO8601(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: value) {
            return date
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        return standard.date(from: value)
    }

    public static func durationString(for run: AgentRun, now: Date = Date()) -> String {
        if let durationMs = run.durationMs {
            return String(format: "%.1fs", Double(durationMs) / 1000.0)
        }
        if !run.status.isTerminal {
            if let created = parseISO8601(run.createdAt) {
                let elapsed = max(0, Int(now.timeIntervalSince(created)))
                return "\(elapsed)s (live)"
            }
            return "running"
        }
        return "-"
    }

    public static func firstLineSummary(_ text: String?, maxLength: Int = 50) -> String {
        guard let text else { return "-" }
        let lines = text.components(separatedBy: .newlines)
        guard let firstNonEmpty = lines.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
            return "-"
        }
        var line = firstNonEmpty.trimmingCharacters(in: .whitespacesAndNewlines)
        while line.hasPrefix("#") {
            line.removeFirst()
        }
        line = line.trimmingCharacters(in: .whitespaces)
        line = line.replacingOccurrences(of: "\t", with: " ")
        guard !line.isEmpty else { return "-" }
        guard maxLength > 1, line.count > maxLength else {
            return line
        }
        return String(line.prefix(maxLength - 1)) + "…"
    }

    public static func resolveBranch(for run: AgentRun) -> String? {
        run.branch
            ?? run.git?.branch
            ?? run.git?.branches?.compactMap(\.branch).first(where: { !$0.isEmpty })
    }

    public static func resolvePRUrl(for run: AgentRun) -> String? {
        run.pullRequestUrl
            ?? run.git?.pullRequestUrl
            ?? run.git?.branches?.compactMap(\.prUrl).first(where: { !$0.isEmpty })
    }

    public static func formatMultilineField(_ text: String, indent: String = "             ") -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.components(separatedBy: .newlines)
        guard lines.count > 1 else { return trimmed }
        return ([lines[0]] + lines.dropFirst().map { indent + $0 }).joined(separator: "\n")
    }

    public static func printRunDetails(_ run: AgentRun, context: CLIContext) {
        let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
        context.console.printOut(bold("Run: \(run.id)"))
        if let agentId = run.agentId {
            context.console.printOut("Agent ID:    \(agentId)")
        }
        context.console.printOut("Status:      \(run.status.rawValue)")
        if let pr = resolvePRUrl(for: run) {
            context.console.printOut("PR URL:      \(pr)")
        }
        if let branch = resolveBranch(for: run) {
            context.console.printOut("Branch:      \(branch)")
        }
        let dur = durationString(for: run)
        if dur != "-" {
            context.console.printOut("Duration:    \(dur)")
        }
        if let summary = run.summary ?? run.promptText {
            context.console.printOut("Summary:     \(formatMultilineField(summary))")
        }
        if let err = run.error {
            context.console.printOut("Error:       \(err.message)")
        }
        if let usage = run.usage {
            let total = usage.totalTokens ?? ((usage.inputTokens ?? 0) + (usage.outputTokens ?? 0))
            context.console.printOut("Tokens:      \(total) (input: \(usage.inputTokens ?? 0), output: \(usage.outputTokens ?? 0))")
            if let cost = usage.costUsd {
                context.console.printOut("Est. Cost:   $\(String(format: "%.4f", cost))")
            }
        }
    }

    public static func parsePositiveInt(_ raw: String, optionName: String) throws -> Int {
        guard let value = Int(raw), value > 0 else {
            throw CLIError.invalidArguments("Invalid value '\(raw)' for --\(optionName). Expected a positive integer.")
        }
        return value
    }

    public static func parseTimeoutOption(_ parsed: ParsedCommandLine) throws -> Double? {
        guard let raw = parsed.value(for: "timeout") else { return nil }
        guard let val = Double(raw), val > 0 else {
            throw CLIError.invalidArguments("Invalid value '\(raw)' for --timeout. Expected a positive number of seconds.")
        }
        return val
    }

    public static func parseIntervalOption(_ parsed: ParsedCommandLine, defaultValue: Double = 2.0) throws -> Double {
        guard let raw = parsed.value(for: "interval") else { return defaultValue }
        guard let val = Double(raw), val >= 0 else {
            throw CLIError.invalidArguments("Invalid value '\(raw)' for --interval. Expected a non-negative number of seconds.")
        }
        return val
    }
}
