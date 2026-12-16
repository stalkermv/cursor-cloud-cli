import Foundation

public enum CursorCloudAuthScheme: String, Sendable, Equatable, Codable {
    case bearer
    case basic
}

public struct CursorCloudCredentials: Sendable, Equatable, Codable, CustomStringConvertible, CustomDebugStringConvertible {
    public let apiKey: String
    public let scheme: CursorCloudAuthScheme

    public init(apiKey: String, scheme: CursorCloudAuthScheme = .bearer) throws {
        let trimmed = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw CursorCloudError.invalidCredentials("API key cannot be empty or whitespace.")
        }
        self.apiKey = trimmed
        self.scheme = scheme
    }

    public var authorizationHeaderValue: String {
        switch scheme {
        case .bearer:
            return "Bearer \(apiKey)"
        case .basic:
            let credentialString = "\(apiKey):"
            let encoded = Data(credentialString.utf8).base64EncodedString()
            return "Basic \(encoded)"
        }
    }

    public var description: String {
        "CursorCloudCredentials(scheme: \(scheme.rawValue), apiKey: [REDACTED])"
    }

    public var debugDescription: String {
        "CursorCloudCredentials(scheme: \(scheme.rawValue), apiKey: [REDACTED])"
    }
}

public struct CursorCloudCredentialStore: Sendable {
    public let configFileURL: URL
    public let environment: [String: String]

    public init(
        configFileURL: URL? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        self.environment = environment
        if let configFileURL {
            self.configFileURL = configFileURL
        } else {
            if let xdg = environment["XDG_CONFIG_HOME"]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !xdg.isEmpty {
                self.configFileURL = URL(fileURLWithPath: xdg)
                    .appendingPathComponent("cursor-cloud", isDirectory: true)
                    .appendingPathComponent("credentials.json")
            } else {
                let home = FileManager.default.homeDirectoryForCurrentUser
                self.configFileURL = home
                    .appendingPathComponent(".config", isDirectory: true)
                    .appendingPathComponent("cursor-cloud", isDirectory: true)
                    .appendingPathComponent("credentials.json")
            }
        }
    }

    public func resolve(
        explicitAPIKey: String? = nil,
        scheme: CursorCloudAuthScheme? = nil
    ) throws -> CursorCloudCredentials {
        if let explicit = explicitAPIKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !explicit.isEmpty {
            return try CursorCloudCredentials(apiKey: explicit, scheme: scheme ?? .bearer)
        }

        if let envKey = environment["CURSOR_API_KEY"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !envKey.isEmpty {
            return try CursorCloudCredentials(apiKey: envKey, scheme: scheme ?? .bearer)
        }

        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: configFileURL.path) {
            do {
                let data = try Data(contentsOf: configFileURL)
                let decoder = JSONDecoder()
                let stored = try decoder.decode(StoredCredentialRepresentation.self, from: data)
                let resolvedScheme = scheme ?? stored.scheme ?? .bearer
                return try CursorCloudCredentials(apiKey: stored.apiKey, scheme: resolvedScheme)
            } catch let error as CursorCloudError {
                throw error
            } catch {
                throw CursorCloudError.decodingError(
                    "Failed to read credentials file at \(configFileURL.path): \(error.localizedDescription)"
                )
            }
        }

        throw CursorCloudError.missingCredentials
    }

    public func save(_ credentials: CursorCloudCredentials) throws {
        let fileManager = FileManager.default
        let directoryURL = configFileURL.deletingLastPathComponent()

        do {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        } catch {
            throw CursorCloudError.transportError(
                "Failed to create directory \(directoryURL.path): \(error.localizedDescription)"
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data: Data
        do {
            data = try encoder.encode(credentials)
        } catch {
            throw CursorCloudError.decodingError("Failed to encode credentials: \(error.localizedDescription)")
        }

        let filePath = configFileURL.path
        if fileManager.fileExists(atPath: filePath) {
            try? fileManager.removeItem(atPath: filePath)
        }

        let created = fileManager.createFile(
            atPath: filePath,
            contents: data,
            attributes: [.posixPermissions: 0o600]
        )

        guard created else {
            throw CursorCloudError.transportError("Failed to write credentials file at \(filePath)")
        }
    }

    public func remove() throws {
        let fileManager = FileManager.default
        let path = configFileURL.path
        if fileManager.fileExists(atPath: path) {
            do {
                try fileManager.removeItem(atPath: path)
            } catch {
                throw CursorCloudError.transportError(
                    "Failed to remove credentials file at \(path): \(error.localizedDescription)"
                )
            }
        }
    }
}

private struct StoredCredentialRepresentation: Codable {
    let apiKey: String
    let scheme: CursorCloudAuthScheme?
}
