import Foundation

extension HelpCommand {
    struct CommandHelp {
        let usage: [String]
        let summary: String
        let details: [String]
        let options: [(String, String)]
    }

    /// Maps command aliases to the command whose help is shown.
    static func canonicalCommand(_ name: String) -> String {
        switch name {
        case "create": return "new"
        case "stop": return "cancel"
        case "whoami": return "auth"
        default: return name
        }
    }

    static let commandHelp: [String: CommandHelp] = [
        "auth": CommandHelp(
            usage: [
                "cursor-cloud auth [status|whoami]",
                "cursor-cloud auth login [--api-key <key> | --stdin | - | <key>]",
                "cursor-cloud auth logout"
            ],
            summary: "Manage Cursor API authentication.",
            details: [
                "status (the default) and whoami check the active key with GET /v1/me.",
                "login saves a key to the credentials file. The key can be passed with",
                "--api-key, read from stdin with --stdin or '-', passed as an argument,",
                "or entered at the prompt.",
                "logout removes the credentials file."
            ],
            options: [
                ("--api-key <key>", "API key to save (login)"),
                ("--stdin", "Read the API key from stdin (login)")
            ]
        ),
        "agents": CommandHelp(
            usage: [
                "cursor-cloud agents [list] [options]",
                "cursor-cloud agents show <agent-id>",
                "cursor-cloud agents search <query>",
                "cursor-cloud agents archive|unarchive|delete <agent-id>"
            ],
            summary: "List, inspect, search, archive, unarchive, or delete cloud agents.",
            details: [
                "list is the default subcommand. It includes archived agents unless",
                "--no-archived is passed."
            ],
            options: [
                ("--repo <repo>", "Filter by repository, for example owner/repo (list)"),
                ("--status <status>", "Filter by status (list)"),
                ("--limit <n>", "Show at most n agents (list)"),
                ("--no-archived", "Exclude archived agents (list)"),
                ("--all", "Include archived agents; kept for compatibility, same as the default (list)")
            ]
        ),
        "new": CommandHelp(
            usage: ["cursor-cloud new [options] [\"<prompt>\" | -]"],
            summary: "Create a new cloud agent (alias: create).",
            details: [
                "The prompt can be passed as an argument, as '-' to read it from stdin,",
                "or piped on stdin."
            ],
            options: [
                ("--repo <repo>", "owner/repo, an HTTPS URL, or an SSH URL; can be repeated"),
                ("--branch, --ref <name>", "Starting branch or ref"),
                ("--model <id>", "Model to run, for example composer-2.5"),
                ("--env <name>", "Custom environment name"),
                ("--name <name>", "Label for the agent"),
                ("--auto-pr", "Open a pull request when the run finishes"),
                ("--current-branch", "Commit and push to the target branch instead of a new branch"),
                ("--image <url>", "Attach an image"),
                ("--watch, --stream", "Stream live events until the run finishes"),
                ("--wait", "Block until the first run finishes, fails, or is cancelled"),
                ("--timeout <sec>", "Give up waiting after this many seconds (with --wait)"),
                ("--interval <sec>", "Polling interval in seconds (with --wait, default 2)")
            ]
        ),
        "send": CommandHelp(
            usage: ["cursor-cloud send <agent-id> [options] [\"<prompt>\" | -]"],
            summary: "Send a follow-up prompt to an existing agent.",
            details: [
                "If the prompt is omitted or '-', it is read from stdin."
            ],
            options: [
                ("--model <id>", "Model to run"),
                ("--image <url>", "Attach an image"),
                ("--wait-idle", "Wait until the agent is idle before sending"),
                ("--steer", "Deliver the prompt to the active run instead of starting a new one"),
                ("--steer-if-busy", "If the agent is busy, deliver the prompt to the active run"),
                ("--watch, --stream", "Stream live events until the run finishes"),
                ("--wait", "Block until the run finishes, fails, or is cancelled"),
                ("--timeout <sec>", "Give up waiting after this many seconds (with --wait or --wait-idle)"),
                ("--interval <sec>", "Polling interval in seconds (with --wait or --wait-idle, default 2)")
            ]
        ),
        "steer": CommandHelp(
            usage: ["cursor-cloud steer <agent-id> [options] [\"<prompt>\" | -]"],
            summary: "Steer an active or running agent.",
            details: [
                "If the prompt is omitted or '-', it is read from stdin."
            ],
            options: [
                ("--watch, --stream", "Stream live events until the run finishes"),
                ("--wait", "Block until the run finishes, fails, or is cancelled"),
                ("--timeout <sec>", "Give up waiting after this many seconds (with --wait)"),
                ("--interval <sec>", "Polling interval in seconds (with --wait, default 2)")
            ]
        ),
        "watch": CommandHelp(
            usage: ["cursor-cloud watch <agent-id> [run-id] [options]"],
            summary: "Stream real-time SSE execution events for an agent run.",
            details: [
                "Without a run ID, the latest run is streamed."
            ],
            options: [
                ("--run <run-id>", "Run to stream"),
                ("--last-event-id <id>", "Resume the stream after this event ID")
            ]
        ),
        "wait": CommandHelp(
            usage: ["cursor-cloud wait <agent-id> [run-id] [options]"],
            summary: "Block until an agent run reaches a terminal status.",
            details: [
                "Without a run ID, the latest run is polled. Exits 0 on FINISHED and 1 on",
                "ERROR or CANCELLED."
            ],
            options: [
                ("--run <run-id>", "Run to wait for"),
                ("--timeout <sec>", "Give up after this many seconds"),
                ("--interval <sec>", "Polling interval in seconds (default 2)")
            ]
        ),
        "chat": CommandHelp(
            usage: ["cursor-cloud chat <agent-id>"],
            summary: "Interactive line REPL with run history and live SSE streaming.",
            details: [
                "Inside the session, :steer <msg>, :cancel, :runs, :status, and :quit are",
                "available. Any other line is sent as a follow-up prompt."
            ],
            options: []
        ),
        "cancel": CommandHelp(
            usage: ["cursor-cloud cancel <agent-id> [--run <run-id>]"],
            summary: "Cancel an active or queued run (alias: stop).",
            details: [
                "Without --run, the active run is cancelled, or the latest run if none is active."
            ],
            options: [
                ("--run <run-id>", "Run to cancel")
            ]
        ),
        "runs": CommandHelp(
            usage: ["cursor-cloud runs <agent-id> [run-id] [options]"],
            summary: "List or inspect runs for an agent.",
            details: [],
            options: [
                ("--run <run-id>", "Show this run"),
                ("--latest", "Show the latest run"),
                ("--limit <n>", "Show at most n runs"),
                ("--full", "In --json mode, include run details for every listed run")
            ]
        ),
        "pr": CommandHelp(
            usage: ["cursor-cloud pr <agent-id>"],
            summary: "Inspect pull requests and branch references for an agent.",
            details: [],
            options: []
        ),
        "usage": CommandHelp(
            usage: ["cursor-cloud usage <agent-id>"],
            summary: "Inspect run count, duration, and token and cost metrics.",
            details: [],
            options: []
        ),
        "artifacts": CommandHelp(
            usage: [
                "cursor-cloud artifacts <agent-id>",
                "cursor-cloud artifacts <agent-id> download <path> [--output <file>]"
            ],
            summary: "List or download agent workspace artifacts.",
            details: [
                "Without --output, a downloaded artifact is written to stdout."
            ],
            options: [
                ("--output <file>", "Save the downloaded artifact to this file")
            ]
        ),
        "models": CommandHelp(
            usage: ["cursor-cloud models"],
            summary: "List available AI models.",
            details: [],
            options: []
        ),
        "repos": CommandHelp(
            usage: ["cursor-cloud repos"],
            summary: "List connected git repositories.",
            details: [],
            options: []
        ),
        "envs": CommandHelp(
            usage: [
                "cursor-cloud envs [list]",
                "cursor-cloud envs show <env-id>",
                "cursor-cloud envs create --name <name> [--owner <owner>]",
                "cursor-cloud envs delete <env-id>"
            ],
            summary: "List, inspect, create, or delete execution environments.",
            details: [],
            options: [
                ("--name <name>", "Environment name (create)"),
                ("--owner <owner>", "Environment owner (create, default \"default\")")
            ]
        )
    ]

    /// Prints help for one command. Returns false if the command is unknown.
    @discardableResult
    public static func showCommandHelp(_ name: String, context: CLIContext) -> Bool {
        let canonical = canonicalCommand(name)
        guard let help = commandHelp[canonical] else { return false }

        let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
        var lines: [String] = [bold("USAGE:")]
        lines += help.usage.map { "  \($0)" }
        lines.append("")
        lines.append(help.summary)
        if !help.details.isEmpty {
            lines.append("")
            lines += help.details
        }
        if !help.options.isEmpty {
            let width = help.options.map(\.0.count).max() ?? 0
            lines.append("")
            lines.append(bold("OPTIONS:"))
            for (flag, description) in help.options {
                let padding = String(repeating: " ", count: width - flag.count + 2)
                lines.append("  \(flag)\(padding)\(description)")
            }
        }
        lines.append("")
        lines.append("Global options such as --json and --api-key are listed by 'cursor-cloud --help'.")
        context.console.printOut(lines.joined(separator: "\n"))
        return true
    }
}
