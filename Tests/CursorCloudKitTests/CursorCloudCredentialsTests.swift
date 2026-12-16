import Foundation
import Testing
@testable import CursorCloudKit

@Suite("CursorCloudCredentials Tests")
struct CursorCloudCredentialsTests {
    @Test("Validates and formats Bearer scheme")
    func testBearerScheme() throws {
        let creds = try CursorCloudCredentials(apiKey: "key_12345", scheme: .bearer)
        #expect(creds.apiKey == "key_12345")
        #expect(creds.scheme == .bearer)
        #expect(creds.authorizationHeaderValue == "Bearer key_12345")
    }

    @Test("Validates and formats Basic scheme")
    func testBasicScheme() throws {
        let creds = try CursorCloudCredentials(apiKey: "key_67890", scheme: .basic)
        #expect(creds.scheme == .basic)
        let expectedEncoded = Data("key_67890:".utf8).base64EncodedString()
        #expect(creds.authorizationHeaderValue == "Basic \(expectedEncoded)")
    }

    @Test("Rejects empty or whitespace API key")
    func testEmptyAPIKeyValidation() {
        #expect(throws: CursorCloudError.self) {
            _ = try CursorCloudCredentials(apiKey: "")
        }
        #expect(throws: CursorCloudError.self) {
            _ = try CursorCloudCredentials(apiKey: "   \n\t  ")
        }
    }

    @Test("Redacts apiKey in description and debugDescription")
    func testRedaction() throws {
        let secret = "super_secret_cursor_api_key_999"
        let creds = try CursorCloudCredentials(apiKey: secret)
        #expect(!creds.description.contains(secret))
        #expect(!creds.debugDescription.contains(secret))
        #expect(creds.description.contains("[REDACTED]"))
        #expect(creds.debugDescription.contains("[REDACTED]"))
    }

    @Test("CredentialStore resolves explicit override with highest priority")
    func testCredentialStoreExplicitPriority() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = tempDir.appendingPathComponent("creds.json")
        let store = CursorCloudCredentialStore(
            configFileURL: fileURL,
            environment: ["CURSOR_API_KEY": "env_key"]
        )

        let resolved = try store.resolve(explicitAPIKey: "override_key", scheme: .basic)
        #expect(resolved.apiKey == "override_key")
        #expect(resolved.scheme == .basic)
    }

    @Test("CredentialStore resolves environment variable over file")
    func testCredentialStoreEnvPriority() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = tempDir.appendingPathComponent("creds.json")
        let store = CursorCloudCredentialStore(
            configFileURL: fileURL,
            environment: ["CURSOR_API_KEY": "env_key_only"]
        )

        let resolved = try store.resolve()
        #expect(resolved.apiKey == "env_key_only")
        #expect(resolved.scheme == .bearer)
    }

    @Test("CredentialStore saves, reads, and removes credentials")
    func testCredentialStoreSaveReadRemove() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let fileURL = tempDir.appendingPathComponent("creds.json")
        let store = CursorCloudCredentialStore(configFileURL: fileURL, environment: [:])

        let original = try CursorCloudCredentials(apiKey: "disk_stored_key", scheme: .bearer)
        try store.save(original)

        let loaded = try store.resolve()
        #expect(loaded.apiKey == "disk_stored_key")
        #expect(loaded.scheme == .bearer)

        try store.remove()
        #expect(throws: CursorCloudError.self) {
            _ = try store.resolve()
        }
    }
}
