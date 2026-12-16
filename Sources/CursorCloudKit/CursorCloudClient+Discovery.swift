import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

extension CursorCloudClient {
    public func listModels() async throws -> [CursorModelInfo] {
        struct ModelsEnvelope: Codable {
            let items: [CursorModelInfo]?
            let models: [CursorModelInfo]?
            let data: [CursorModelInfo]?
        }

        let request = try makeRequest(method: "GET", path: "/v1/models")
        let (data, _) = try await executeWithRetry(request)

        if let directList = try? JSONDecoder().decode([CursorModelInfo].self, from: data) {
            return directList
        }
        if let envelope = try? JSONDecoder().decode(ModelsEnvelope.self, from: data) {
            return envelope.items ?? envelope.models ?? envelope.data ?? []
        }
        throw CursorCloudError.decodingError("Failed to decode model list")
    }

    public func listRepositories() async throws -> [CursorRepositoryInfo] {
        struct ReposEnvelope: Codable {
            let items: [CursorRepositoryInfo]?
            let repositories: [CursorRepositoryInfo]?
            let repos: [CursorRepositoryInfo]?
            let data: [CursorRepositoryInfo]?
        }

        let request = try makeRequest(method: "GET", path: "/v1/repositories")
        let (data, _) = try await executeWithRetry(request)

        if let directList = try? JSONDecoder().decode([CursorRepositoryInfo].self, from: data) {
            return directList
        }
        if let envelope = try? JSONDecoder().decode(ReposEnvelope.self, from: data) {
            return envelope.items ?? envelope.repositories ?? envelope.repos ?? envelope.data ?? []
        }
        throw CursorCloudError.decodingError("Failed to decode repositories list")
    }

    public func listEnvironments() async throws -> [CloudEnvironment] {
        struct EnvsEnvelope: Codable {
            let items: [CloudEnvironment]?
            let environments: [CloudEnvironment]?
            let data: [CloudEnvironment]?
        }

        let request = try makeRequest(method: "GET", path: "/v1/environments")
        let (data, _) = try await executeWithRetry(request)

        if let directList = try? JSONDecoder().decode([CloudEnvironment].self, from: data) {
            return directList
        }
        if let envelope = try? JSONDecoder().decode(EnvsEnvelope.self, from: data) {
            return envelope.items ?? envelope.environments ?? envelope.data ?? []
        }
        throw CursorCloudError.decodingError("Failed to decode environments list")
    }

    public func getEnvironment(id: String) async throws -> CloudEnvironment {
        try await send(method: "GET", path: "/v1/environments/\(id)")
    }

    public func createEnvironment(_ request: CreateEnvironmentRequest) async throws -> CloudEnvironment {
        try await send(method: "POST", path: "/v1/environments", body: request)
    }

    public func deleteEnvironment(id: String) async throws {
        try await sendVoid(method: "DELETE", path: "/v1/environments/\(id)")
    }

    public func downloadArtifact(agentId: String, path: String) async throws -> Data {
        try await downloadArtifactData(agentId: agentId, path: path)
    }

    public func createEnvironment(name: String, image: String? = nil, description: String? = nil) async throws -> CloudEnvironment {
        let req = CreateEnvironmentRequest(owner: "", name: name, environmentJson: description)
        return try await createEnvironment(req)
    }

    public func listArtifacts(agentId: String) async throws -> [AgentArtifact] {
        struct ArtifactsEnvelope: Codable {
            let items: [AgentArtifact]?
            let artifacts: [AgentArtifact]?
            let data: [AgentArtifact]?
        }

        let request = try makeRequest(method: "GET", path: "/v1/agents/\(agentId)/artifacts")
        let (data, _) = try await executeWithRetry(request)

        if let directList = try? JSONDecoder().decode([AgentArtifact].self, from: data) {
            return directList
        }
        if let envelope = try? JSONDecoder().decode(ArtifactsEnvelope.self, from: data) {
            return envelope.items ?? envelope.artifacts ?? envelope.data ?? []
        }
        throw CursorCloudError.decodingError("Failed to decode artifacts list")
    }

    public func getArtifactDownloadURL(agentId: String, path: String) async throws -> ArtifactDownloadInfo {
        let query = [URLQueryItem(name: "path", value: path)]
        return try await send(
            method: "GET",
            path: "/v1/agents/\(agentId)/artifacts/download",
            queryItems: query
        )
    }

    public func downloadArtifactData(agentId: String, path: String) async throws -> Data {
        let downloadInfo = try await getArtifactDownloadURL(agentId: agentId, path: path)
        guard let downloadURL = URL(string: downloadInfo.downloadUrl) else {
            throw CursorCloudError.invalidRequest("Invalid download URL: \(downloadInfo.downloadUrl)")
        }

        var downloadRequest = URLRequest(url: downloadURL)
        downloadRequest.httpMethod = "GET"

        let (data, meta) = try await transport.execute(downloadRequest)
        if meta.statusCode >= 400 {
            throw CursorCloudError(
                statusCode: meta.statusCode,
                payload: nil,
                defaultMessage: "Failed to download artifact data"
            )
        }
        return data
    }
}
