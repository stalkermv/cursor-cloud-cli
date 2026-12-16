import Foundation
import CursorCloudKit

/// Zero-dependency command line parser.
public enum ArgumentParser {
    private static let valueOptions: Set<String> = [
        "api-key",
        "auth-scheme",
        "base-url",
        "limit",
        "cursor",
        "repo",
        "status",
        "pr",
        "branch",
        "ref",
        "model",
        "env",
        "name",
        "image",
        "run",
        "last-event-id",
        "output",
        "timeout",
        "interval",
        "owner"
    ]

    public static func parse(arguments: [String]) throws -> ParsedCommandLine {
        var parsed = ParsedCommandLine()
        var i = 0

        while i < arguments.count {
            let arg = arguments[i]

            if arg == "--" {
                parsed.positionalArgs.append(contentsOf: arguments[(i + 1)...])
                break
            } else if arg == "--json" || arg == "-j" {
                parsed.isJSON = true
                i += 1
            } else if arg == "--no-color" {
                parsed.noColor = true
                i += 1
            } else if arg == "--help" || arg == "-h" {
                parsed.isHelp = true
                i += 1
            } else if arg == "--version" || arg == "-v" {
                parsed.isVersion = true
                i += 1
            } else if arg == "--api-key" {
                guard i + 1 < arguments.count else {
                    throw CLIError.invalidArguments("Missing value for --api-key")
                }
                parsed.apiKey = arguments[i + 1]
                i += 2
            } else if arg.hasPrefix("--api-key=") {
                parsed.apiKey = String(arg.dropFirst("--api-key=".count))
                i += 1
            } else if arg == "--auth-scheme" {
                guard i + 1 < arguments.count else {
                    throw CLIError.invalidArguments("Missing value for --auth-scheme")
                }
                parsed.authScheme = try parseAuthScheme(arguments[i + 1])
                i += 2
            } else if arg.hasPrefix("--auth-scheme=") {
                parsed.authScheme = try parseAuthScheme(String(arg.dropFirst("--auth-scheme=".count)))
                i += 1
            } else if arg == "--base-url" {
                guard i + 1 < arguments.count else {
                    throw CLIError.invalidArguments("Missing value for --base-url")
                }
                parsed.baseURL = try parseBaseURL(arguments[i + 1])
                i += 2
            } else if arg.hasPrefix("--base-url=") {
                parsed.baseURL = try parseBaseURL(String(arg.dropFirst("--base-url=".count)))
                i += 1
            } else if arg.hasPrefix("--") {
                let stripped = String(arg.dropFirst(2))
                if let eqIndex = stripped.firstIndex(of: "=") {
                    let key = String(stripped[..<eqIndex])
                    let val = String(stripped[stripped.index(after: eqIndex)...])
                    parsed.options[key, default: []].append(val)
                    i += 1
                } else if valueOptions.contains(stripped) {
                    guard i + 1 < arguments.count else {
                        throw CLIError.invalidArguments("Missing required value for --\(stripped)")
                    }
                    parsed.options[stripped, default: []].append(arguments[i + 1])
                    i += 2
                } else {
                    parsed.options[stripped, default: []].append("true")
                    i += 1
                }
            } else if arg.hasPrefix("-") && arg.count > 1 && arg != "-" {
                let flag = String(arg.dropFirst())
                parsed.options[flag, default: []].append("true")
                i += 1
            } else {
                if parsed.commandPath.isEmpty {
                    parsed.commandPath.append(arg)
                } else if parsed.commandPath.count == 1 && isSubcommandToken(parsed.commandPath[0], arg) {
                    parsed.commandPath.append(arg)
                } else {
                    parsed.positionalArgs.append(arg)
                }
                i += 1
            }
        }

        return parsed
    }

    private static func parseAuthScheme(_ raw: String) throws -> CursorCloudAuthScheme {
        guard let scheme = CursorCloudAuthScheme(rawValue: raw.lowercased()) else {
            throw CLIError.invalidArguments("Invalid auth scheme '\(raw)'. Expected 'bearer' or 'basic'.")
        }
        return scheme
    }

    private static func parseBaseURL(_ raw: String) throws -> URL {
        guard let url = URL(string: raw),
              let scheme = url.scheme, !scheme.isEmpty,
              let host = url.host, !host.isEmpty else {
            throw CLIError.invalidArguments("Invalid URL '\(raw)' for --base-url")
        }
        return url
    }

    private static func isSubcommandToken(_ primary: String, _ next: String) -> Bool {
        switch primary {
        case "auth":
            return ["status", "whoami", "login", "logout"].contains(next)
        case "agents":
            return ["list", "show", "search", "archive", "unarchive", "delete"].contains(next)
        case "artifacts":
            return ["download", "list"].contains(next)
        case "envs":
            return ["list", "show", "create", "delete"].contains(next)
        default:
            return false
        }
    }
}
