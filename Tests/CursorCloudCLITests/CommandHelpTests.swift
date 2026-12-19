import Foundation
import Testing
@testable import CursorCloudCLI
@testable import CursorCloudKit

@Suite("Command Help Tests")
struct CommandHelpTests {
    private func run(_ arguments: [String], transport: MockTransport? = nil) async -> (code: Int32, stdout: String, stderr: String) {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])
        let app = CLIApplication(
            arguments: arguments,
            environment: [:],
            stdoutWriter: { line in stdout.withValue { $0.append(line) } },
            stderrWriter: { line in stderr.withValue { $0.append(line) } },
            transport: transport
        )
        let code = await app.run()
        return (code, stdout.value.joined(separator: "\n"), stderr.value.joined(separator: "\n"))
    }

    @Test("Command --help shows the options of that command")
    func testCommandHelp() async {
        let result = await run(["new", "--help"])
        #expect(result.code == ExitCode.success.rawValue)
        #expect(result.stdout.contains("cursor-cloud new [options]"))
        #expect(result.stdout.contains("--auto-pr"))
        #expect(result.stdout.contains("--current-branch"))
        #expect(!result.stdout.contains("GLOBAL OPTIONS:"))
        #expect(result.stderr.isEmpty)
    }

    @Test("Subcommand --help and -h show the parent command help")
    func testSubcommandHelp() async {
        for arguments in [["agents", "list", "--help"], ["agents", "-h"]] {
            let result = await run(arguments)
            #expect(result.code == ExitCode.success.rawValue)
            #expect(result.stdout.contains("--no-archived"))
            #expect(result.stdout.contains("--limit <n>"))
        }
    }

    @Test("help <command> shows command help, including aliases")
    func testHelpCommandTopic() async {
        let send = await run(["help", "send"])
        #expect(send.stdout.contains("--wait-idle"))
        #expect(send.stdout.contains("--steer-if-busy"))

        let create = await run(["help", "create"])
        #expect(create.stdout.contains("cursor-cloud new"))

        let stop = await run(["stop", "--help"])
        #expect(stop.stdout.contains("cursor-cloud cancel"))

        let agents = await run(["help", "agents", "list"])
        #expect(agents.stdout.contains("--no-archived"))
    }

    @Test("Every documented command option appears in its command help")
    func testAllCommandsHaveHelp() async {
        let expected: [String: [String]] = [
            "auth": ["--stdin"],
            "agents": ["--no-archived", "--all", "--status <status>"],
            "new": ["--stream", "--timeout <sec>"],
            "send": ["--wait-idle", "--steer"],
            "steer": ["--watch, --stream"],
            "watch": ["--run <run-id>", "--last-event-id <id>"],
            "wait": ["--interval <sec>"],
            "cancel": ["--run <run-id>"],
            "runs": ["--latest", "--full"],
            "artifacts": ["--output <file>"],
            "envs": ["--owner <owner>"],
            "chat": ["cursor-cloud chat <agent-id>"],
            "pr": ["cursor-cloud pr <agent-id>"],
            "usage": ["cursor-cloud usage <agent-id>"],
            "models": ["cursor-cloud models"],
            "repos": ["cursor-cloud repos"]
        ]
        for (command, snippets) in expected {
            let result = await run([command, "--help"])
            #expect(result.code == ExitCode.success.rawValue)
            for snippet in snippets {
                #expect(result.stdout.contains(snippet), "\(command) help is missing \(snippet)")
            }
        }
    }

    @Test("General help is unchanged for --help, help, and unknown commands")
    func testGeneralHelpFallback() async {
        for arguments in [["--help"], ["help"], ["help", "bogus"], ["bogus", "--help"]] {
            let result = await run(arguments)
            #expect(result.code == ExitCode.success.rawValue)
            #expect(result.stdout.contains("GLOBAL OPTIONS:"))
            #expect(result.stdout.contains("cursor-cloud <command> --help"))
        }
    }

    @Test("agents list includes archived agents unless --no-archived is passed")
    func testAgentsListArchivedDefault() async {
        let queries = LockIsolated<[String]>([])
        let transport = MockTransport { request in
            queries.withValue { $0.append(request.url?.query ?? "") }
            let data = try! JSONEncoder().encode(AgentListPage(agents: [], nextCursor: nil))
            return (data, HTTPResponseMeta(statusCode: 200, headers: [:]))
        }

        for arguments in [
            ["--api-key", "test-key", "agents", "list"],
            ["--api-key", "test-key", "agents", "list", "--all"],
            ["--api-key", "test-key", "agents", "list", "--no-archived"]
        ] {
            let result = await run(arguments, transport: transport)
            #expect(result.code == ExitCode.success.rawValue)
        }

        let recorded = queries.value
        #expect(recorded.count == 3)
        #expect(recorded[0].contains("includeArchived=true"))
        #expect(recorded[1].contains("includeArchived=true"))
        #expect(recorded[2].contains("includeArchived=false"))
    }
}
