import Foundation
import CursorCloudKit

/// Testable runner for the `cursor-cloud` CLI.
public struct CLIApplication: Sendable {
    public let arguments: [String]
    public let environment: [String: String]
    public let stdinReader: @Sendable () -> String?
    public let stdoutWriter: @Sendable (String) -> Void
    public let stderrWriter: @Sendable (String) -> Void
    public let transport: (any CursorCloudHTTPTransport)?

    public init(
        arguments: [String],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        stdinReader: @escaping @Sendable () -> String? = { readLine() },
        stdoutWriter: @escaping @Sendable (String) -> Void = { print($0) },
        stderrWriter: @escaping @Sendable (String) -> Void = {
            FileHandle.standardError.write(Data(($0 + "\n").utf8))
        },
        transport: (any CursorCloudHTTPTransport)? = nil
    ) {
        self.arguments = arguments
        self.environment = environment
        self.stdinReader = stdinReader
        self.stdoutWriter = stdoutWriter
        self.stderrWriter = stderrWriter
        self.transport = transport
    }

    public func run() async -> Int32 {
        var isJSON = arguments.contains("--json") || arguments.contains("-j")
        var colors = !isJSON

        do {
            let parsed = try ArgumentParser.parse(arguments: arguments)
            isJSON = parsed.isJSON
            let noColorEnv = environment["NO_COLOR"] != nil && !(environment["NO_COLOR"]?.isEmpty ?? true)
            colors = !parsed.noColor && !noColorEnv && !isJSON

            let console = ConsoleIO(
                stdoutWriter: stdoutWriter,
                stderrWriter: stderrWriter,
                stdinReader: stdinReader,
                isJSONMode: isJSON,
                colorsEnabled: colors
            )

            let context = CLIContext(
                parsed: parsed,
                environment: environment,
                console: console,
                transport: transport
            )

            if parsed.isVersion || parsed.commandPath.first == "version" {
                HelpCommand.showVersion(context: context)
                return ExitCode.success.rawValue
            }

            if parsed.commandPath.first == "help", parsed.commandPath.count > 1 || !parsed.positionalArgs.isEmpty {
                let topic = parsed.commandPath.count > 1 ? parsed.commandPath[1] : parsed.positionalArgs[0]
                if HelpCommand.showCommandHelp(topic, context: context) {
                    return ExitCode.success.rawValue
                }
            }

            if parsed.isHelp || parsed.commandPath.isEmpty || parsed.commandPath.first == "help" {
                if parsed.isHelp, let command = parsed.commandPath.first, command != "help",
                   HelpCommand.showCommandHelp(command, context: context) {
                    return ExitCode.success.rawValue
                }
                HelpCommand.showHelp(context: context)
                return ExitCode.success.rawValue
            }

            let primary = parsed.commandPath[0]
            switch primary {
            case "auth", "whoami":
                try await AuthCommand.run(context: context)
            case "agents":
                try await AgentsCommand.run(context: context)
            case "new", "create":
                try await NewCommand.run(context: context)
            case "send":
                try await SendCommand.run(context: context)
            case "steer":
                try await SteerCommand.run(context: context)
            case "watch":
                try await WatchCommand.run(context: context)
            case "wait":
                try await WaitCommand.run(context: context)
            case "chat":
                try await ChatCommand.run(context: context)
            case "cancel", "stop":
                try await CancelCommand.run(context: context)
            case "runs":
                try await RunsCommand.run(context: context)
            case "pr":
                try await PRCommand.run(context: context)
            case "usage":
                try await UsageCommand.run(context: context)
            case "artifacts":
                try await ArtifactsCommand.run(context: context)
            case "models":
                try await DevWorkflowCommands.runModels(context: context)
            case "repos":
                try await DevWorkflowCommands.runRepos(context: context)
            case "envs":
                try await DevWorkflowCommands.runEnvs(context: context)
            default:
                throw CLIError.invalidArguments("Unknown command '\(primary)'. Run 'cursor-cloud --help' for usage.")
            }

            return ExitCode.success.rawValue
        } catch {
            let cliError = CLIError.from(error: error)
            let console = ConsoleIO(
                stdoutWriter: stdoutWriter,
                stderrWriter: stderrWriter,
                stdinReader: stdinReader,
                isJSONMode: isJSON,
                colorsEnabled: colors
            )
            console.emitError(cliError)
            return cliError.exitCode.rawValue
        }
    }
}
