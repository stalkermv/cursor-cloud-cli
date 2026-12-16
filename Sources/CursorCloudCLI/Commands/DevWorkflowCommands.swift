import Foundation
import CursorCloudKit

/// Handler for developer workflow commands: `models`, `repos`, and `envs`.
public enum DevWorkflowCommands {
    public static func runModels(context: CLIContext) async throws {
        let client = try context.makeClient()
        let models = try await client.listModels()

        if context.console.isJSONMode {
            context.console.printJSON(models)
        } else {
            if models.isEmpty {
                context.console.printOut("No models available.")
                return
            }
            context.console.printOut(String(format: "%-32@ %-24@ %@", "MODEL ID", "NAME", "DEFAULT"))
            context.console.printOut(String(repeating: "-", count: 68))
            for m in models {
                let name = m.name ?? m.id
                let def = (m.isDefault == true) ? "✓" : ""
                context.console.printOut(String(format: "%-32@ %-24@ %@", m.id, name, def))
            }
        }
    }

    public static func runRepos(context: CLIContext) async throws {
        let client = try context.makeClient()
        let repos = try await client.listRepositories()

        if context.console.isJSONMode {
            context.console.printJSON(repos)
        } else {
            if repos.isEmpty {
                context.console.printOut("No repositories connected.")
                return
            }
            context.console.printOut(String(format: "%-36@ %-16@ %@", "REPOSITORY", "DEFAULT BRANCH", "URL"))
            context.console.printOut(String(repeating: "-", count: 76))
            for r in repos {
                let name = r.fullName ?? r.name ?? r.url
                let branch = r.defaultBranch ?? "main"
                context.console.printOut(String(format: "%-36@ %-16@ %@", name, branch, r.url))
            }
        }
    }

    public static func runEnvs(context: CLIContext) async throws {
        let sub = context.parsed.commandPath.count > 1 ? context.parsed.commandPath[1] : "list"
        let client = try context.makeClient()

        switch sub {
        case "list":
            let envs = try await client.listEnvironments()
            if context.console.isJSONMode {
                context.console.printJSON(envs)
            } else {
                if envs.isEmpty {
                    context.console.printOut("No environments found.")
                    return
                }
                context.console.printOut(String(format: "%-20@ %-24@ %@", "ENV ID", "NAME", "OWNER"))
                context.console.printOut(String(repeating: "-", count: 68))
                for e in envs {
                    context.console.printOut(String(format: "%-20@ %-24@ %@", e.id, e.name, e.owner ?? "-"))
                }
            }
        case "show":
            guard let id = context.parsed.positionalArgs.first else {
                throw CLIError.invalidArguments("Environment ID is required for 'envs show <id>'.")
            }
            let env = try await client.getEnvironment(id: id)
            if context.console.isJSONMode {
                context.console.printJSON(env)
            } else {
                context.console.printOut("Environment: \(env.id)")
                context.console.printOut("Name:        \(env.name)")
                if let owner = env.owner { context.console.printOut("Owner:       \(owner)") }
                if let created = env.createdAt { context.console.printOut("Created:     \(created)") }
            }
        case "create":
            guard let name = context.parsed.value(for: "name") ?? context.parsed.positionalArgs.first else {
                throw CLIError.invalidArguments("Environment name is required for 'envs create'. Pass --name <name>.")
            }
            let owner = context.parsed.value(for: "owner") ?? "default"
            let request = CreateEnvironmentRequest(owner: owner, name: name)
            let created = try await client.createEnvironment(request)
            if context.console.isJSONMode {
                context.console.printJSON(created)
            } else {
                context.console.printOut("✓ Created environment \(created.id) (\(created.name))")
            }
        case "delete":
            guard let id = context.parsed.positionalArgs.first else {
                throw CLIError.invalidArguments("Environment ID is required for 'envs delete <id>'.")
            }
            try await client.deleteEnvironment(id: id)
            if context.console.isJSONMode {
                context.console.printJSON(["status": "deleted", "id": id])
            } else {
                context.console.printOut("✓ Deleted environment \(id)")
            }
        default:
            throw CLIError.invalidArguments("Unknown envs subcommand '\(sub)'.")
        }
    }
}
