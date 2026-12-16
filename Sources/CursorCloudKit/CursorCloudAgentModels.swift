import Foundation

public struct UserIdentity: Sendable, Equatable, Codable {
    public let apiKeyName: String?, userId: Int?, userEmail: String?
    public let userFirstName: String?, userLastName: String?, createdAt: String?

    public init(
        apiKeyName: String? = nil, userId: Int? = nil, userEmail: String? = nil,
        userFirstName: String? = nil, userLastName: String? = nil, createdAt: String? = nil
    ) {
        self.apiKeyName = apiKeyName; self.userId = userId; self.userEmail = userEmail
        self.userFirstName = userFirstName; self.userLastName = userLastName; self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case apiKeyName, api_key_name, userId, user_id, userEmail, user_email, email
        case userFirstName, user_first_name, firstName, first_name, userLastName, user_last_name, lastName, last_name, createdAt, created_at
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.apiKeyName = try c.decodeIfPresent(String.self, forKey: .apiKeyName) ?? c.decodeIfPresent(String.self, forKey: .api_key_name)
        self.userId = try c.decodeIfPresent(Int.self, forKey: .userId) ?? c.decodeIfPresent(Int.self, forKey: .user_id)
        self.userEmail = try c.decodeIfPresent(String.self, forKey: .userEmail) ?? c.decodeIfPresent(String.self, forKey: .user_email) ?? c.decodeIfPresent(String.self, forKey: .email)
        self.userFirstName = try c.decodeIfPresent(String.self, forKey: .userFirstName) ?? c.decodeIfPresent(String.self, forKey: .user_first_name) ?? c.decodeIfPresent(String.self, forKey: .firstName) ?? c.decodeIfPresent(String.self, forKey: .first_name)
        self.userLastName = try c.decodeIfPresent(String.self, forKey: .userLastName) ?? c.decodeIfPresent(String.self, forKey: .user_last_name) ?? c.decodeIfPresent(String.self, forKey: .lastName) ?? c.decodeIfPresent(String.self, forKey: .last_name)
        self.createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt) ?? c.decodeIfPresent(String.self, forKey: .created_at)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(apiKeyName, forKey: .apiKeyName); try c.encodeIfPresent(userId, forKey: .userId)
        try c.encodeIfPresent(userEmail, forKey: .userEmail); try c.encodeIfPresent(userFirstName, forKey: .userFirstName)
        try c.encodeIfPresent(userLastName, forKey: .userLastName); try c.encodeIfPresent(createdAt, forKey: .createdAt)
    }
}

public enum AgentStatus: String, Sendable, Equatable, Codable {
    case active = "ACTIVE", archived = "ARCHIVED", unknown = "UNKNOWN"

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self = AgentStatus(rawValue: (try c.decode(String.self)).uppercased()) ?? .unknown
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(rawValue)
    }
}

public struct RepositorySpec: Sendable, Equatable, Codable {
    public let url: String
    public let startingRef: String?
    public let prUrl: String?

    public init(url: String, startingRef: String? = nil, prUrl: String? = nil) {
        self.url = url; self.startingRef = startingRef; self.prUrl = prUrl
    }

    private enum CodingKeys: String, CodingKey { case url, startingRef, starting_ref, prUrl, pr_url }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.url = try c.decode(String.self, forKey: .url)
        self.startingRef = try c.decodeIfPresent(String.self, forKey: .startingRef) ?? c.decodeIfPresent(String.self, forKey: .starting_ref)
        self.prUrl = try c.decodeIfPresent(String.self, forKey: .prUrl) ?? c.decodeIfPresent(String.self, forKey: .pr_url)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(url, forKey: .url); try c.encodeIfPresent(startingRef, forKey: .startingRef); try c.encodeIfPresent(prUrl, forKey: .prUrl)
    }
}

public struct AgentEnvironmentSpec: Sendable, Equatable, Codable {
    public let id: String?, type: String?, name: String?
    public init(id: String? = nil, type: String? = nil, name: String? = nil) { self.id = id; self.type = type; self.name = name }
}

public struct AgentModelSpec: Sendable, Equatable, Codable {
    public let id: String
    public let params: [String: JSONValue]?
    public init(id: String, params: [String: JSONValue]? = nil) { self.id = id; self.params = params }
}

public struct PromptImageInput: Sendable, Equatable, Codable {
    public let url: String?, data: String?, mimeType: String?
    public init(url: String? = nil, data: String? = nil, mimeType: String? = nil) {
        self.url = url; self.data = data; self.mimeType = mimeType
    }
    private enum CodingKeys: String, CodingKey { case url, data, mimeType, mime_type }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.url = try c.decodeIfPresent(String.self, forKey: .url)
        self.data = try c.decodeIfPresent(String.self, forKey: .data)
        self.mimeType = try c.decodeIfPresent(String.self, forKey: .mimeType) ?? c.decodeIfPresent(String.self, forKey: .mime_type)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(url, forKey: .url); try c.encodeIfPresent(data, forKey: .data); try c.encodeIfPresent(mimeType, forKey: .mimeType)
    }
}
public struct PromptInput: Sendable, Equatable, Codable {
    public let text: String
    public let images: [PromptImageInput]?
    public init(text: String, images: [PromptImageInput]? = nil) { self.text = text; self.images = images }
    public init(_ text: String) { self.text = text; self.images = nil }
}

public struct CloudAgent: Sendable, Equatable, Identifiable {
    public let id: String
    public let name: String?
    public let status: String?
    public let archived: Bool?
    public let createdAt: String?
    public let updatedAt: String?
    public let latestRunId: String?
    public let repos: [RepositorySpec]?
    public let branch: String?
    public let prUrl: String?
    public let modelId: String?
    public let environmentName: String?
    public let url: String?

    public init(
        id: String, name: String? = nil, status: String? = nil, archived: Bool? = nil,
        createdAt: String? = nil, updatedAt: String? = nil, latestRunId: String? = nil,
        repos: [RepositorySpec]? = nil, branch: String? = nil, prUrl: String? = nil,
        modelId: String? = nil, environmentName: String? = nil, url: String? = nil
    ) {
        self.id = id; self.name = name; self.status = status; self.archived = archived
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.latestRunId = latestRunId
        self.repos = repos; self.branch = branch; self.prUrl = prUrl
        self.modelId = modelId; self.environmentName = environmentName; self.url = url
    }
}

public struct CreateAgentRequest: Sendable, Equatable, Codable {
    public let prompt: PromptInput
    public let repos: [RepositorySpec]?
    public let env: AgentEnvironmentSpec?
    public let model: AgentModelSpec?
    public let name: String?
    public let workOnCurrentBranch: Bool?
    public let autoCreatePR: Bool?
    public let envVars: [String: String]?
    public let mode: String?

    public init(
        prompt: PromptInput, repos: [RepositorySpec]? = nil, env: AgentEnvironmentSpec? = nil,
        model: AgentModelSpec? = nil, name: String? = nil, workOnCurrentBranch: Bool? = nil,
        autoCreatePR: Bool? = nil, envVars: [String: String]? = nil, mode: String? = nil
    ) {
        self.prompt = prompt; self.repos = repos; self.env = env; self.model = model; self.name = name
        self.workOnCurrentBranch = workOnCurrentBranch; self.autoCreatePR = autoCreatePR; self.envVars = envVars; self.mode = mode
    }

    private enum CodingKeys: String, CodingKey {
        case prompt, repos, env, model, name, workOnCurrentBranch, work_on_current_branch, autoCreatePR, auto_create_pr, envVars, env_vars, mode
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.prompt = try c.decode(PromptInput.self, forKey: .prompt)
        self.repos = try c.decodeIfPresent([RepositorySpec].self, forKey: .repos)
        self.env = try c.decodeIfPresent(AgentEnvironmentSpec.self, forKey: .env)
        self.model = try c.decodeIfPresent(AgentModelSpec.self, forKey: .model)
        self.name = try c.decodeIfPresent(String.self, forKey: .name)
        self.workOnCurrentBranch = try c.decodeIfPresent(Bool.self, forKey: .workOnCurrentBranch) ?? c.decodeIfPresent(Bool.self, forKey: .work_on_current_branch)
        self.autoCreatePR = try c.decodeIfPresent(Bool.self, forKey: .autoCreatePR) ?? c.decodeIfPresent(Bool.self, forKey: .auto_create_pr)
        self.envVars = try c.decodeIfPresent([String: String].self, forKey: .envVars) ?? c.decodeIfPresent([String: String].self, forKey: .env_vars)
        self.mode = try c.decodeIfPresent(String.self, forKey: .mode)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(prompt, forKey: .prompt); try c.encodeIfPresent(repos, forKey: .repos)
        try c.encodeIfPresent(env, forKey: .env); try c.encodeIfPresent(model, forKey: .model)
        try c.encodeIfPresent(name, forKey: .name); try c.encodeIfPresent(workOnCurrentBranch, forKey: .workOnCurrentBranch)
        try c.encodeIfPresent(autoCreatePR, forKey: .autoCreatePR); try c.encodeIfPresent(envVars, forKey: .envVars); try c.encodeIfPresent(mode, forKey: .mode)
    }
}
public struct CreateAgentResponse: Sendable, Equatable, Codable {
    public let agent: CloudAgent
    public let run: AgentRun?

    public init(agent: CloudAgent, run: AgentRun? = nil) {
        self.agent = agent; self.run = run
    }

    private enum CodingKeys: String, CodingKey { case agent, run }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let nestedAgent = try? c.decode(CloudAgent.self, forKey: .agent) {
            self.agent = nestedAgent; self.run = try? c.decode(AgentRun.self, forKey: .run)
        } else {
            self.agent = try CloudAgent(from: decoder); self.run = try? c.decode(AgentRun.self, forKey: .run)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(agent, forKey: .agent); try c.encodeIfPresent(run, forKey: .run)
    }
}
public struct AgentListPage: Sendable, Equatable, Codable, RandomAccessCollection {
    public let agents: [CloudAgent]
    public let nextCursor: String?

    public init(agents: [CloudAgent], nextCursor: String? = nil) { self.agents = agents; self.nextCursor = nextCursor }

    public var startIndex: Int { agents.startIndex }
    public var endIndex: Int { agents.endIndex }
    public subscript(position: Int) -> CloudAgent { agents[position] }

    private enum CodingKeys: String, CodingKey { case items, agents, data, nextCursor, next_cursor, cursor }

    public init(from decoder: Decoder) throws {
        if let directList = try? [CloudAgent](from: decoder) {
            self.agents = directList; self.nextCursor = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.agents = try c.decodeIfPresent([CloudAgent].self, forKey: .items)
            ?? c.decodeIfPresent([CloudAgent].self, forKey: .agents)
            ?? c.decodeIfPresent([CloudAgent].self, forKey: .data) ?? []
        self.nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
            ?? c.decodeIfPresent(String.self, forKey: .next_cursor) ?? c.decodeIfPresent(String.self, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(agents, forKey: .agents); try c.encodeIfPresent(nextCursor, forKey: .nextCursor)
    }
}
