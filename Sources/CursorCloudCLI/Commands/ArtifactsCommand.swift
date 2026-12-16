import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud artifacts <agent-id> [download <path> [--output <file>]]`.
public enum ArtifactsCommand {
    public static func run(context: CLIContext) async throws {
        guard let agentId = context.parsed.positionalArgs.first else {
            throw CLIError.invalidArguments("Agent ID is required for 'artifacts <agent-id>'.")
        }

        let isDownload = context.parsed.commandPath.count > 1 && context.parsed.commandPath[1] == "download" ||
                         (context.parsed.positionalArgs.count > 1 && context.parsed.positionalArgs[1] == "download")

        let client = try context.makeClient()

        if isDownload {
            let pathIndex = context.parsed.commandPath.count > 1 ? 1 : 2
            guard pathIndex < context.parsed.positionalArgs.count else {
                throw CLIError.invalidArguments("Artifact path is required for 'artifacts download <path>'.")
            }
            let artifactPath = context.parsed.positionalArgs[pathIndex]
            let data = try await client.downloadArtifactData(agentId: agentId, path: artifactPath)

            if let outputPath = context.parsed.value(for: "output") {
                let fileURL = URL(fileURLWithPath: outputPath)
                try data.write(to: fileURL)
                if context.console.isJSONMode {
                    struct DownloadSummary: Encodable {
                        let status: String
                        let path: String
                        let output: String
                        let sizeBytes: Int
                    }
                    context.console.printJSON(DownloadSummary(status: "downloaded", path: artifactPath, output: outputPath, sizeBytes: data.count))
                } else {
                    context.console.printOut("✓ Saved \(artifactPath) (\(data.count) bytes) to \(outputPath)")
                }
            } else {
                if let stringContent = String(data: data, encoding: .utf8) {
                    context.console.printOut(stringContent)
                } else {
                    context.console.printOut(data.base64EncodedString())
                }
            }
        } else {
            let artifacts = try await client.listArtifacts(agentId: agentId)
            if context.console.isJSONMode {
                context.console.printJSON(artifacts)
            } else {
                if artifacts.isEmpty {
                    context.console.printOut("No artifacts found for agent \(agentId).")
                    return
                }
                context.console.printOut(String(format: "%-40@ %-12@ %@", "PATH", "SIZE", "CREATED"))
                context.console.printOut(String(repeating: "-", count: 70))
                for a in artifacts {
                    let created = a.createdAt ?? "-"
                    let size = a.sizeBytes.map { "\($0)B" } ?? "-"
                    context.console.printOut(String(format: "%-40@ %-12@ %@", a.path, size, created))
                }
            }
        }
    }
}
