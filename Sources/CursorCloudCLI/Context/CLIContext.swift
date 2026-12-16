import Foundation
import CursorCloudKit

/// Runtime environment and services passed into CLI command handlers.
public final class CLIContext: Sendable {
    public let parsed: ParsedCommandLine
    public let environment: [String: String]
    public let console: ConsoleIO
    public let credentialsStore: CursorCloudCredentialStore
    public let transport: (any CursorCloudHTTPTransport)?

    public init(
        parsed: ParsedCommandLine,
        environment: [String: String],
        console: ConsoleIO,
        credentialsStore: CursorCloudCredentialStore? = nil,
        transport: (any CursorCloudHTTPTransport)? = nil
    ) {
        self.parsed = parsed
        self.environment = environment
        self.console = console
        self.credentialsStore = credentialsStore ?? CursorCloudCredentialStore(environment: environment)
        self.transport = transport
    }

    /// Resolves active credentials from flag, env, or credentials file.
    public func resolveCredentials() throws -> CursorCloudCredentials {
        do {
            return try credentialsStore.resolve(
                explicitAPIKey: parsed.apiKey,
                scheme: parsed.authScheme
            )
        } catch let cloudError as CursorCloudError {
            if case .missingCredentials = cloudError {
                throw CLIError.authentication("Missing Cursor API key. Set CURSOR_API_KEY or run 'cursor-cloud auth login'.")
            }
            throw CLIError.authentication(cloudError.errorDescription ?? cloudError.localizedDescription)
        } catch {
            throw CLIError.authentication("Missing Cursor API key. Set CURSOR_API_KEY or run 'cursor-cloud auth login'.")
        }
    }

    /// Resolves active base URL.
    public func resolveBaseURL() -> URL {
        if let base = parsed.baseURL {
            return base
        }
        if let envBase = environment["CURSOR_BASE_URL"], let url = URL(string: envBase) {
            return url
        }
        return URL(string: "https://api.cursor.com")!
    }

    /// Builds a configured CursorCloudClient instance.
    public func makeClient() throws -> CursorCloudClient {
        let creds = try resolveCredentials()
        let retries = environment["CURSOR_MAX_RETRIES"].flatMap(Int.init) ?? 3
        let config = CursorCloudClientConfiguration(baseURL: resolveBaseURL(), maxRetryAttempts: retries)
        if let transport {
            return CursorCloudClient(credentials: creds, configuration: config, transport: transport)
        } else {
            return CursorCloudClient(credentials: creds, configuration: config)
        }
    }
}
