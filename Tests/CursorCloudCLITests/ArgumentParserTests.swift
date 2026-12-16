import Testing
@testable import CursorCloudCLI

@Suite("ArgumentParser Tests")
struct ArgumentParserTests {
    @Test("Parses global flags and subcommands")
    func testGlobalFlags() throws {
        let args = ["--json", "--api-key", "test-key", "agents", "list", "--limit", "50"]
        let parsed = try ArgumentParser.parse(arguments: args)

        #expect(parsed.isJSON)
        #expect(parsed.apiKey == "test-key")
        #expect(parsed.commandPath == ["agents", "list"])
        #expect(parsed.value(for: "limit") == "50")
    }

    @Test("Parses inline equal options")
    func testInlineEquals() throws {
        let args = ["--api-key=secret-key", "--base-url", "https://custom.api.com", "models"]
        let parsed = try ArgumentParser.parse(arguments: args)

        #expect(parsed.apiKey == "secret-key")
        #expect(parsed.baseURL?.absoluteString == "https://custom.api.com")
        #expect(parsed.commandPath == ["models"])
    }

    @Test("Parses repeated options")
    func testRepeatedOptions() throws {
        let args = ["new", "build a feature", "--repo", "owner/repo1", "--repo", "owner/repo2"]
        let parsed = try ArgumentParser.parse(arguments: args)

        #expect(parsed.commandPath == ["new"])
        #expect(parsed.positionalArgs == ["build a feature"])
        #expect(parsed.values(for: "repo") == ["owner/repo1", "owner/repo2"])
    }

    @Test("Detects help and version")
    func testHelpAndVersion() throws {
        let helpParsed = try ArgumentParser.parse(arguments: ["-h"])
        #expect(helpParsed.isHelp)

        let versionParsed = try ArgumentParser.parse(arguments: ["--version"])
        #expect(versionParsed.isVersion)
    }

    @Test("Parses wait options, inline auth-scheme/base-url, and -- delimiter")
    func testWaitOptionsAndDelimiter() throws {
        let waitParsed = try ArgumentParser.parse(
            arguments: ["--auth-scheme=basic", "--base-url=https://custom.api.com", "wait", "bc-123", "run-456", "--timeout", "120", "--interval", "1.5"]
        )
        #expect(waitParsed.authScheme == .basic)
        #expect(waitParsed.baseURL?.absoluteString == "https://custom.api.com")
        #expect(waitParsed.commandPath == ["wait"])
        #expect(waitParsed.positionalArgs == ["bc-123", "run-456"])
        #expect(waitParsed.value(for: "timeout") == "120")
        #expect(waitParsed.value(for: "interval") == "1.5")

        let delimParsed = try ArgumentParser.parse(arguments: ["send", "bc-123", "--", "--literal-prompt"])
        #expect(delimParsed.positionalArgs == ["bc-123", "--literal-prompt"])
    }
}
