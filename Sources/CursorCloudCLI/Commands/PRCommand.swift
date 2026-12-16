import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud pr <agent-id>`.
public enum PRCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'pr <agent-id>'.")
        }

        let client = try context.makeClient()
        let agent = try await client.getAgent(id: agentId)
        let runs = try await client.listAllRuns(agentId: agentId)

        struct PRRecord: Encodable {
            let runId: String?
            let branch: String?
            let prUrl: String?
        }

        var prRecords: [PRRecord] = []
        let agentPr = agent.prUrl ?? agent.repos?.first?.prUrl
        let agentBranch = agent.branch ?? agent.repos?.first?.startingRef
        if agentPr != nil || agentBranch != nil {
            prRecords.append(PRRecord(runId: nil, branch: agentBranch, prUrl: agentPr))
        }

        for r in runs {
            let branches = r.git?.branches ?? []
            if !branches.isEmpty {
                for b in branches {
                    let runPr = b.prUrl ?? r.pullRequestUrl ?? r.git?.pullRequestUrl
                    let runBranch = b.branch ?? r.branch ?? r.git?.branch
                    if (runPr != nil || runBranch != nil),
                       !prRecords.contains(where: { $0.prUrl == runPr && $0.branch == runBranch }) {
                        prRecords.append(PRRecord(runId: r.id, branch: runBranch, prUrl: runPr))
                    }
                }
            } else {
                let runPr = r.pullRequestUrl ?? r.git?.pullRequestUrl
                let runBranch = r.branch ?? r.git?.branch
                if (runPr != nil || runBranch != nil),
                   !prRecords.contains(where: { $0.prUrl == runPr && $0.branch == runBranch }) {
                    prRecords.append(PRRecord(runId: r.id, branch: runBranch, prUrl: runPr))
                }
            }
        }

        if context.console.isJSONMode {
            context.console.printJSON(prRecords)
        } else {
            if prRecords.isEmpty {
                context.console.printOut("No Pull Requests or branches found for agent \(agentId).")
                return
            }
            let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
            context.console.printOut(bold("Pull Requests & Branches for Agent: \(agentId)"))
            context.console.printOut(String(repeating: "-", count: 64))
            for record in prRecords {
                let branch = record.branch ?? "(no branch)"
                let url = record.prUrl ?? "(no PR created)"
                let source = record.runId.map { "run \($0)" } ?? "agent default"
                context.console.printOut("• Branch: \(branch) [\(source)]")
                context.console.printOut("  PR URL: \(url)")
            }
        }
    }
}
