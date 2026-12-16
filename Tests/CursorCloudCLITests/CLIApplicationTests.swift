import Foundation
import Testing
@testable import CursorCloudCLI
@testable import CursorCloudKit

@Suite("CLIApplication Tests")
struct CLIApplicationTests {
    @Test("Help returns exit code 0")
    func testHelp() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let app = CLIApplication(
            arguments: ["--help"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } }
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        #expect(!stdout.value.isEmpty)
        #expect(stderr.value.isEmpty)
    }

    @Test("Unknown command returns invalidArguments exit code 2")
    func testUnknownCommand() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let app = CLIApplication(
            arguments: ["nonexistent-command"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } }
        )

        let code = await app.run()
        #expect(code == ExitCode.invalidArguments.rawValue)
        #expect(stdout.value.isEmpty)
        #expect(!stderr.value.isEmpty)
    }

    @Test("Missing API key produces authentication error exit code 3")
    func testMissingAPIKey() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let app = CLIApplication(
            arguments: ["auth", "status"],
            environment: ["XDG_CONFIG_HOME": "/tmp/nonexistent-cursor-cloud-test-config"],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } }
        )

        let code = await app.run()
        #expect(code == ExitCode.authenticationError.rawValue)
        #expect(stdout.value.isEmpty)
        #expect(!stderr.value.isEmpty)
    }

    @Test("JSON mode emits structured error to stderr on failure")
    func testJSONErrorEmission() async {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let app = CLIApplication(
            arguments: ["--json", "auth", "status"],
            environment: ["XDG_CONFIG_HOME": "/tmp/nonexistent-cursor-cloud-test-config"],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } }
        )

        let code = await app.run()
        #expect(code == ExitCode.authenticationError.rawValue)
        #expect(stdout.value.isEmpty)
        let errOutput = stderr.value.joined()
        #expect(errOutput.contains("\"code\" : \"AUTH_ERROR\""))
        #expect(errOutput.contains("\"exitCode\" : 3"))
    }

    @Test("Auth status succeeds with valid mocked response")
    func testAuthStatusSuccess() async throws {
        let stdout = LockIsolated<[String]>([])
        let stderr = LockIsolated<[String]>([])

        let mockTransport = MockTransport { request in
            #expect(request.url?.path == "/v1/me")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer mock-token")
            let identity = UserIdentity(
                apiKeyName: "default-key",
                userId: 12345,
                userEmail: "dev@example.com",
                userFirstName: "Agent",
                userLastName: "Developer"
            )
            let encoder = JSONEncoder()
            let data = try! encoder.encode(identity)
            return (data, HTTPResponseMeta(statusCode: 200, headers: [:]))
        }

        let app = CLIApplication(
            arguments: ["--api-key", "mock-token", "auth", "status"],
            environment: [:],
            stdoutWriter: { line in stdout.withValue { arr in arr.append(line) } },
            stderrWriter: { line in stderr.withValue { arr in arr.append(line) } },
            transport: mockTransport
        )

        let code = await app.run()
        #expect(code == ExitCode.success.rawValue)
        let output = stdout.value.joined(separator: "\n")
        #expect(output.contains("12345"))
        #expect(output.contains("dev@example.com"))
        #expect(stderr.value.isEmpty)
    }
}

final class LockIsolated<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Value

    init(_ value: Value) {
        self._value = value
    }

    var value: Value {
        lock.lock()
        defer { lock.unlock() }
        return _value
    }

    func withValue<T>(_ block: (inout Value) -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return block(&_value)
    }
}
