import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct CursorCloudClientConfiguration: Sendable, Equatable {
    public let baseURL: URL
    public let maxRetryAttempts: Int
    public let maxStreamReconnects: Int

    public init(
        baseURL: URL = URL(string: "https://api.cursor.com")!,
        maxRetryAttempts: Int = 3,
        maxStreamReconnects: Int = 3
    ) {
        self.baseURL = baseURL
        self.maxRetryAttempts = maxRetryAttempts
        self.maxStreamReconnects = maxStreamReconnects
    }
}

public struct CursorCloudClient: Sendable {
    public let configuration: CursorCloudClientConfiguration
    public let credentials: CursorCloudCredentials
    public let transport: any CursorCloudHTTPTransport

    public init(
        credentials: CursorCloudCredentials,
        configuration: CursorCloudClientConfiguration = CursorCloudClientConfiguration(),
        transport: any CursorCloudHTTPTransport = URLSessionHTTPTransport()
    ) {
        self.credentials = credentials
        self.configuration = configuration
        self.transport = transport
    }

    func makeRequest(
        method: String,
        path: String,
        queryItems: [URLQueryItem]? = nil,
        body: Data? = nil,
        contentType: String? = nil,
        accept: String? = "application/json"
    ) throws -> URLRequest {
        var baseComponents = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: true)
        let basePath = baseComponents?.path ?? ""
        let cleanedBasePath = basePath.hasSuffix("/") ? String(basePath.dropLast()) : basePath
        let cleanedPath = path.hasPrefix("/") ? path : "/\(path)"
        baseComponents?.path = "\(cleanedBasePath)\(cleanedPath)"

        if let queryItems, !queryItems.isEmpty {
            baseComponents?.queryItems = queryItems
        }

        guard let url = baseComponents?.url else {
            throw CursorCloudError.invalidRequest("Failed to construct URL for path '\(path)'")
        }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(credentials.authorizationHeaderValue, forHTTPHeaderField: "Authorization")
        request.setValue("CursorCloudKit/1.0", forHTTPHeaderField: "User-Agent")

        if let accept {
            request.setValue(accept, forHTTPHeaderField: "Accept")
        }
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        request.httpBody = body
        return request
    }

    /// Methods that can be safely retried after an ambiguous failure (5xx or
    /// transport error), because repeating them cannot create duplicate work.
    static func isIdempotentMethod(_ method: String) -> Bool {
        switch method.uppercased() {
        case "GET", "HEAD", "PUT", "DELETE", "OPTIONS", "TRACE":
            return true
        default:
            return false
        }
    }

    func executeWithRetry(_ request: URLRequest) async throws -> (Data, HTTPResponseMeta) {
        let method = request.httpMethod ?? "GET"
        let isIdempotent = Self.isIdempotentMethod(method)
        var attempt = 0

        func backoffDelay() -> UInt64 {
            UInt64(pow(2.0, Double(attempt - 1)) * 0.5 * 1_000_000_000)
        }

        while true {
            do {
                let (data, meta) = try await transport.execute(request)
                if meta.statusCode < 400 {
                    return (data, meta)
                }

                let payload = try? JSONDecoder().decode(CursorAPIErrorPayload.self, from: data)
                let retryAfterSec = meta.headerValue(for: "Retry-After").flatMap(Int.init)
                let rawBody = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let defaultMessage = (rawBody?.isEmpty == false) ? rawBody : nil
                let error = CursorCloudError(
                    statusCode: meta.statusCode,
                    payload: payload,
                    retryAfterSeconds: retryAfterSec,
                    defaultMessage: defaultMessage
                )

                // 429 means the request was rejected by the rate limiter before
                // processing, so it is safe to retry for every method. A 5xx on a
                // non-idempotent request (POST/PATCH) may arrive after the server
                // already accepted the work; retrying could duplicate agents/runs.
                let isRateLimited = meta.statusCode == 429
                let isServerFailure = meta.statusCode >= 500 && meta.statusCode <= 599
                let canRetryStatus = isRateLimited || (isServerFailure && isIdempotent)
                if canRetryStatus && attempt < configuration.maxRetryAttempts {
                    attempt += 1
                    let delay = retryAfterSec.map { min(Double($0), 30.0) }
                        ?? (pow(2.0, Double(attempt - 1)) * 0.5)
                    try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
                    continue
                }

                throw error
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as CursorCloudError {
                // Only network-level failures are ambiguous enough to retry, and
                // only for idempotent methods. Never retry a POST/PATCH whose
                // outcome is unknown.
                if case .transportError = error, isIdempotent, attempt < configuration.maxRetryAttempts {
                    attempt += 1
                    try await Task.sleep(nanoseconds: backoffDelay())
                    continue
                }
                throw error
            } catch {
                if isIdempotent && attempt < configuration.maxRetryAttempts {
                    attempt += 1
                    try await Task.sleep(nanoseconds: backoffDelay())
                    continue
                }
                throw CursorCloudError.transportError(error.localizedDescription)
            }
        }
    }

    func send<T: Decodable>(
        method: String,
        path: String,
        queryItems: [URLQueryItem]? = nil,
        body: (any Encodable)? = nil
    ) async throws -> T {
        var bodyData: Data?
        var contentType: String?
        if let body {
            let encoder = JSONEncoder()
            bodyData = try encoder.encode(body)
            contentType = "application/json"
        }

        let request = try makeRequest(
            method: method,
            path: path,
            queryItems: queryItems,
            body: bodyData,
            contentType: contentType
        )

        let (data, _) = try await executeWithRetry(request)
        do {
            let decoder = JSONDecoder()
            return try decoder.decode(T.self, from: data)
        } catch {
            throw CursorCloudError.decodingError(
                "Failed to decode response for \(path) into \(T.self): \(error.localizedDescription)"
            )
        }
    }

    func sendVoid(
        method: String,
        path: String,
        queryItems: [URLQueryItem]? = nil,
        body: (any Encodable)? = nil
    ) async throws {
        var bodyData: Data?
        var contentType: String?
        if let body {
            let encoder = JSONEncoder()
            bodyData = try encoder.encode(body)
            contentType = "application/json"
        }

        let request = try makeRequest(
            method: method,
            path: path,
            queryItems: queryItems,
            body: bodyData,
            contentType: contentType
        )

        _ = try await executeWithRetry(request)
    }

    public func verifyIdentity() async throws -> UserIdentity {
        try await send(method: "GET", path: "/v1/me")
    }

    public func listAgents(
        limit: Int? = nil,
        cursor: String? = nil,
        prUrl: String? = nil,
        includeArchived: Bool? = nil
    ) async throws -> AgentListPage {
        var items: [URLQueryItem] = []
        if let limit { items.append(URLQueryItem(name: "limit", value: String(limit))) }
        if let cursor { items.append(URLQueryItem(name: "cursor", value: cursor)) }
        if let prUrl { items.append(URLQueryItem(name: "prUrl", value: prUrl)) }
        if let includeArchived { items.append(URLQueryItem(name: "includeArchived", value: String(includeArchived))) }

        return try await send(
            method: "GET",
            path: "/v1/agents",
            queryItems: items.isEmpty ? nil : items
        )
    }

    public func listAllAgents(
        includeArchived: Bool = true,
        searchQuery: String? = nil,
        repoFilter: String? = nil,
        statusFilter: String? = nil
    ) async throws -> [CloudAgent] {
        var allAgents: [CloudAgent] = []
        var nextCursor: String?
        var seenCursors: Set<String> = []

        repeat {
            let page: AgentListPage = try await listAgents(
                limit: 50,
                cursor: nextCursor,
                includeArchived: includeArchived
            )
            allAgents.append(contentsOf: page.agents)
            nextCursor = page.nextCursor
            if page.agents.isEmpty {
                break
            }
            if let cursor = nextCursor {
                if cursor.isEmpty || !seenCursors.insert(cursor).inserted {
                    break
                }
            }
        } while nextCursor != nil

        return allAgents.filter { agent in
            if !includeArchived && (agent.archived == true || agent.status?.uppercased() == "ARCHIVED") {
                return false
            }
            if let search = searchQuery?.trimmingCharacters(in: .whitespacesAndNewlines), !search.isEmpty {
                let lowerSearch = search.lowercased()
                let matchName = agent.name?.lowercased().contains(lowerSearch) ?? false
                let matchId = agent.id.lowercased().contains(lowerSearch)
                if !matchName && !matchId { return false }
            }
            if let repo = repoFilter?.trimmingCharacters(in: .whitespacesAndNewlines), !repo.isEmpty {
                let lowerRepo = repo.lowercased()
                let hasMatchingRepo = agent.repos?.contains { r in
                    r.url.lowercased().contains(lowerRepo)
                } ?? false
                if !hasMatchingRepo { return false }
            }
            if let status = statusFilter?.trimmingCharacters(in: .whitespacesAndNewlines), !status.isEmpty {
                if agent.status?.uppercased() != status.uppercased() {
                    return false
                }
            }
            return true
        }
    }

    public func getAgent(id: String) async throws -> CloudAgent {
        try await send(method: "GET", path: "/v1/agents/\(id)")
    }

    public func createAgent(_ request: CreateAgentRequest) async throws -> CreateAgentResponse {
        try await send(method: "POST", path: "/v1/agents", body: request)
    }

    public func archiveAgent(id: String) async throws {
        try await sendVoid(method: "POST", path: "/v1/agents/\(id)/archive")
    }

    public func unarchiveAgent(id: String) async throws {
        try await sendVoid(method: "POST", path: "/v1/agents/\(id)/unarchive")
    }

    public func deleteAgent(id: String) async throws {
        try await sendVoid(method: "DELETE", path: "/v1/agents/\(id)")
    }
}
