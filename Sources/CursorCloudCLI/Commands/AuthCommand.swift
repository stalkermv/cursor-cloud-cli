import Foundation
import CursorCloudKit

/// Handler for `cursor-cloud auth` subcommands.
public enum AuthCommand {
    public static func run(context: CLIContext) async throws {
        let sub = context.parsed.commandPath.count > 1 ? context.parsed.commandPath[1] : "status"
        switch sub {
        case "status", "whoami":
            try await status(context: context)
        case "login":
            try await login(context: context)
        case "logout":
            try logout(context: context)
        default:
            throw CLIError.invalidArguments("Unknown auth subcommand '\(sub)'. Expected 'status', 'whoami', 'login', or 'logout'.")
        }
    }

    private static func status(context: CLIContext) async throws {
        let client = try context.makeClient()
        let identity = try await client.verifyIdentity()

        if context.console.isJSONMode {
            context.console.printJSON(identity)
        } else {
            let bold = { (t: String) in ANSIColor.bold.wrap(t, enabled: context.console.colorsEnabled) }
            let cyan = { (t: String) in ANSIColor.cyan.wrap(t, enabled: context.console.colorsEnabled) }
            let green = { (t: String) in ANSIColor.green.wrap(t, enabled: context.console.colorsEnabled) }

            context.console.printOut(bold("Cursor Cloud Authentication"))
            context.console.printOut("---------------------------")
            context.console.printOut("Status:       \(green("Authenticated"))")
            if let keyName = identity.apiKeyName {
                context.console.printOut("Key Name:     \(cyan(keyName))")
            }
            if let userId = identity.userId {
                context.console.printOut("User ID:      \(userId)")
            }
            if let email = identity.userEmail {
                context.console.printOut("Email:        \(email)")
            }
            let fullName = [identity.userFirstName, identity.userLastName].compactMap { $0 }.joined(separator: " ")
            if !fullName.isEmpty {
                context.console.printOut("Name:         \(fullName)")
            }
            if let created = identity.createdAt {
                context.console.printOut("Created At:   \(created)")
            }
        }
    }

    private static func login(context: CLIContext) async throws {
        var key: String? = context.parsed.value(for: "api-key")
        if key == nil && (context.parsed.hasFlag("stdin") || context.parsed.positionalArgs.first == "-") {
            key = context.console.readPipedOrInteractivePrompt()
        }
        if key == nil && !context.parsed.positionalArgs.isEmpty {
            key = context.parsed.positionalArgs[0]
        }
        if key == nil {
            if let promptKey = context.console.stdinReader()?.trimmingCharacters(in: .whitespacesAndNewlines), !promptKey.isEmpty {
                key = promptKey
            }
        }

        guard let apiKey = key, !apiKey.isEmpty else {
            throw CLIError.invalidArguments("API key is required for login. Pass via '--api-key <key>', argument, or '--stdin'.")
        }

        let creds = try CursorCloudCredentials(apiKey: apiKey, scheme: context.parsed.authScheme)
        try context.credentialsStore.save(creds)

        if context.console.isJSONMode {
            context.console.printJSON(["status": "logged_in", "path": context.credentialsStore.configFileURL.path])
        } else {
            let green = ANSIColor.green.wrap("✓ Successfully saved credentials to", enabled: context.console.colorsEnabled)
            context.console.printOut("\(green) \(context.credentialsStore.configFileURL.path)")
        }
    }

    private static func logout(context: CLIContext) throws {
        try context.credentialsStore.remove()
        if context.console.isJSONMode {
            context.console.printJSON(["status": "logged_out"])
        } else {
            context.console.printOut("✓ Successfully logged out and cleared stored credentials.")
        }
    }
}
