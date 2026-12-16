import Foundation

/// Provides CLI usage documentation and version information.
public enum HelpCommand {
    public static let version = "0.1.0"

    public static func showVersion(context: CLIContext) {
        if context.console.isJSONMode {
            context.console.printJSON(["version": version, "name": "cursor-cloud"])
        } else {
            context.console.printOut("cursor-cloud CLI v\(version)")
        }
    }

    public static func showHelp(context: CLIContext) {
        let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
        let cyan = { (t: String) in ANSIColor.cyan.wrap(t, enabled: context.console.colorsEnabled) }

        let text = """
\(bold("cursor-cloud")) - Fast, deterministic, agent-first CLI for Cursor Cloud

\(bold("USAGE:"))
  cursor-cloud [global-options] <command> [options] [arguments]

\(bold("COMMANDS:"))
  \(cyan("auth"))          Manage Cursor API authentication (status/whoami, login, logout)
  \(cyan("agents"))        List, inspect, search, archive, unarchive, or delete cloud agents
  \(cyan("new"))           Create a new cloud agent (alias: create)
  \(cyan("send"))          Send a follow-up prompt to an existing agent
  \(cyan("steer"))         Steer an active/running agent
  \(cyan("watch"))         Stream real-time SSE execution events for an agent run
  \(cyan("wait"))          Block until an agent run reaches a terminal status
  \(cyan("chat"))          Interactive line REPL with run history and live SSE streaming
  \(cyan("cancel"))        Cancel an active or queued run (alias: stop)
  \(cyan("runs"))          List or inspect runs for an agent
  \(cyan("pr"))            Inspect Pull Requests and branch references for an agent
  \(cyan("usage"))         Inspect run count, duration, and token/cost metrics
  \(cyan("artifacts"))     List or download agent workspace artifacts
  \(cyan("models"))        List available AI models
  \(cyan("repos"))         List connected git repositories
  \(cyan("envs"))          List, inspect, create, or delete execution environments
  \(cyan("help"))          Show help documentation
  \(cyan("version"))       Show CLI version

\(bold("GLOBAL OPTIONS:"))
  --json, -j               Output structured JSON (or JSONL / NDJSON for streaming)
  --api-key <key>          Explicit Cursor API key override
  --auth-scheme <scheme>   Authorization scheme: bearer (default) or basic
  --base-url <url>         Override API base URL (default: https://api.cursor.com)
  --no-color               Disable ANSI terminal colors
  --help, -h               Show this help message
  --version, -v            Show version information

Run 'cursor-cloud <command> --help' or 'cursor-cloud help <command>' for command options.

\(bold("STDIN SUPPORT:"))
  Any prompt argument (new, send, steer, chat) accepts '-' or piped stdin.
"""
        context.console.printOut(text)
    }
}
