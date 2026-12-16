import Foundation

public enum RunStatus: String, Sendable, Equatable, Codable {
    case creating = "CREATING"
    case running = "RUNNING"
    case waitingForBackgroundWork = "WAITING_FOR_BACKGROUND_WORK"
    case finished = "FINISHED"
    case error = "ERROR"
    case cancelled = "CANCELLED"
    case unknown = "UNKNOWN"

    public var isTerminal: Bool {
        self == .finished || self == .error || self == .cancelled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self).uppercased()
        self = RunStatus(rawValue: raw) ?? .unknown
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct GitBranchOutcome: Sendable, Equatable, Codable {
    public let repoUrl: String?
    public let branch: String?
    public let prUrl: String?

    public init(repoUrl: String? = nil, branch: String? = nil, prUrl: String? = nil) {
        self.repoUrl = repoUrl; self.branch = branch; self.prUrl = prUrl
    }

    private enum CodingKeys: String, CodingKey {
        case repoUrl, repo_url, branch, branchName, branch_name, prUrl, pr_url, pullRequestUrl, pull_request_url
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.repoUrl = try c.decodeIfPresent(String.self, forKey: .repoUrl)
            ?? c.decodeIfPresent(String.self, forKey: .repo_url)
        self.branch = try c.decodeIfPresent(String.self, forKey: .branch)
            ?? c.decodeIfPresent(String.self, forKey: .branchName)
            ?? c.decodeIfPresent(String.self, forKey: .branch_name)
        self.prUrl = try c.decodeIfPresent(String.self, forKey: .prUrl)
            ?? c.decodeIfPresent(String.self, forKey: .pr_url)
            ?? c.decodeIfPresent(String.self, forKey: .pullRequestUrl)
            ?? c.decodeIfPresent(String.self, forKey: .pull_request_url)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(repoUrl, forKey: .repoUrl)
        try c.encodeIfPresent(branch, forKey: .branch)
        try c.encodeIfPresent(prUrl, forKey: .prUrl)
    }
}

public struct RunGitMetadata: Sendable, Equatable, Codable {
    public let branches: [GitBranchOutcome]?
    public let pullRequestUrl: String?
    public let branch: String?

    public init(branches: [GitBranchOutcome]? = nil, pullRequestUrl: String? = nil, branch: String? = nil) {
        self.branches = branches; self.pullRequestUrl = pullRequestUrl; self.branch = branch
    }

    private enum CodingKeys: String, CodingKey {
        case branches, pullRequestUrl, pull_request_url, prUrl, pr_url, branch
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedBranches = try c.decodeIfPresent([GitBranchOutcome].self, forKey: .branches)
        self.branches = decodedBranches
        let rawPR = try c.decodeIfPresent(String.self, forKey: .pullRequestUrl)
            ?? c.decodeIfPresent(String.self, forKey: .pull_request_url)
            ?? c.decodeIfPresent(String.self, forKey: .prUrl)
            ?? c.decodeIfPresent(String.self, forKey: .pr_url)
        let nonEmptyPR = (rawPR?.isEmpty == false) ? rawPR : nil
        self.pullRequestUrl = nonEmptyPR
            ?? decodedBranches?.compactMap(\.prUrl).first(where: { !$0.isEmpty })
        let rawBranch = try c.decodeIfPresent(String.self, forKey: .branch)
        let nonEmptyBranch = (rawBranch?.isEmpty == false) ? rawBranch : nil
        self.branch = nonEmptyBranch
            ?? decodedBranches?.compactMap(\.branch).first(where: { !$0.isEmpty })
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(branches, forKey: .branches)
        try c.encodeIfPresent(pullRequestUrl, forKey: .pullRequestUrl)
        try c.encodeIfPresent(branch, forKey: .branch)
    }
}

public struct RunTokenUsage: Sendable, Equatable, Codable {
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let cachedInputTokens: Int?
    public let totalTokens: Int?
    public let costUsd: Double?

    public var promptTokens: Int { inputTokens ?? 0 }
    public var completionTokens: Int { outputTokens ?? 0 }
    public var estimatedCostUSD: Double? { costUsd }

    public init(
        inputTokens: Int? = nil, outputTokens: Int? = nil,
        cachedInputTokens: Int? = nil, totalTokens: Int? = nil, costUsd: Double? = nil
    ) {
        self.inputTokens = inputTokens; self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens; self.totalTokens = totalTokens; self.costUsd = costUsd
    }

    public init(accumulating usages: [RunTokenUsage]) {
        var inTok = 0, outTok = 0, cachedTok = 0, totalTok = 0, cost = 0.0
        for item in usages {
            inTok += item.inputTokens ?? 0
            outTok += item.outputTokens ?? 0
            cachedTok += item.cachedInputTokens ?? 0
            totalTok += item.totalTokens ?? ((item.inputTokens ?? 0) + (item.outputTokens ?? 0))
            cost += item.costUsd ?? 0.0
        }
        self.inputTokens = inTok
        self.outputTokens = outTok
        self.cachedInputTokens = cachedTok
        self.totalTokens = totalTok
        self.costUsd = cost > 0.0 ? cost : nil
    }

    private enum CodingKeys: String, CodingKey {
        case inputTokens, input_tokens, outputTokens, output_tokens
        case cachedInputTokens, cached_input_tokens, totalTokens, total_tokens, costUsd, cost_usd
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.inputTokens = try c.decodeIfPresent(Int.self, forKey: .inputTokens) ?? c.decodeIfPresent(Int.self, forKey: .input_tokens)
        self.outputTokens = try c.decodeIfPresent(Int.self, forKey: .outputTokens) ?? c.decodeIfPresent(Int.self, forKey: .output_tokens)
        self.cachedInputTokens = try c.decodeIfPresent(Int.self, forKey: .cachedInputTokens) ?? c.decodeIfPresent(Int.self, forKey: .cached_input_tokens)
        self.totalTokens = try c.decodeIfPresent(Int.self, forKey: .totalTokens) ?? c.decodeIfPresent(Int.self, forKey: .total_tokens)
        self.costUsd = try c.decodeIfPresent(Double.self, forKey: .costUsd) ?? c.decodeIfPresent(Double.self, forKey: .cost_usd)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(inputTokens, forKey: .inputTokens)
        try c.encodeIfPresent(outputTokens, forKey: .outputTokens)
        try c.encodeIfPresent(cachedInputTokens, forKey: .cachedInputTokens)
        try c.encodeIfPresent(totalTokens, forKey: .totalTokens)
        try c.encodeIfPresent(costUsd, forKey: .costUsd)
    }
}

public struct AgentRun: Sendable, Equatable, Identifiable {
    public let id: String
    public let agentId: String?
    public let status: RunStatus
    public let createdAt: String?
    public let updatedAt: String?
    public let durationMs: Int?
    public let promptText: String?
    public let summary: String?
    public let pullRequestUrl: String?
    public let git: RunGitMetadata?
    public let usage: RunTokenUsage?
    public let error: CursorAPIErrorPayload.Detail?
    public let delivery: String?

    public var branch: String? {
        git?.branch ?? git?.branches?.compactMap(\.branch).first(where: { !$0.isEmpty })
    }
    public var durationSeconds: Double? { durationMs.map { Double($0) / 1000.0 } }

    public init(
        id: String, agentId: String? = nil, status: RunStatus,
        createdAt: String? = nil, updatedAt: String? = nil, durationMs: Int? = nil,
        promptText: String? = nil, summary: String? = nil, pullRequestUrl: String? = nil,
        git: RunGitMetadata? = nil, usage: RunTokenUsage? = nil, error: CursorAPIErrorPayload.Detail? = nil,
        delivery: String? = nil
    ) {
        self.id = id; self.agentId = agentId; self.status = status
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.durationMs = durationMs
        self.promptText = promptText; self.summary = summary
        let nonEmptyPR = (pullRequestUrl?.isEmpty == false) ? pullRequestUrl : nil
        self.pullRequestUrl = nonEmptyPR
            ?? git?.pullRequestUrl
            ?? git?.branches?.compactMap(\.prUrl).first(where: { !$0.isEmpty })
        self.git = git; self.usage = usage; self.error = error; self.delivery = delivery
    }
}

public struct CreateRunRequest: Sendable, Equatable, Codable {
    public let prompt: PromptInput
    public let model: AgentModelSpec?
    public let mode: String?
    public let delivery: String?

    public init(
        prompt: PromptInput,
        model: AgentModelSpec? = nil,
        mode: String? = nil,
        delivery: String? = nil
    ) {
        self.prompt = prompt; self.model = model; self.mode = mode; self.delivery = delivery
    }
}

public struct RunListPage: Sendable, Equatable, Codable {
    public let runs: [AgentRun]
    public let nextCursor: String?

    public init(runs: [AgentRun], nextCursor: String? = nil) {
        self.runs = runs; self.nextCursor = nextCursor
    }

    private enum CodingKeys: String, CodingKey { case items, runs, data, nextCursor, next_cursor, cursor }

    public init(from decoder: Decoder) throws {
        if let directList = try? [AgentRun](from: decoder) {
            self.runs = directList; self.nextCursor = nil
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.runs = try c.decodeIfPresent([AgentRun].self, forKey: .items)
            ?? c.decodeIfPresent([AgentRun].self, forKey: .runs)
            ?? c.decodeIfPresent([AgentRun].self, forKey: .data) ?? []
        self.nextCursor = try c.decodeIfPresent(String.self, forKey: .nextCursor)
            ?? c.decodeIfPresent(String.self, forKey: .next_cursor) ?? c.decodeIfPresent(String.self, forKey: .cursor)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(runs, forKey: .runs)
        try c.encodeIfPresent(nextCursor, forKey: .nextCursor)
    }
}

extension RunListPage: RandomAccessCollection {
    public var startIndex: Int { runs.startIndex }
    public var endIndex: Int { runs.endIndex }
    public subscript(position: Int) -> AgentRun { runs[position] }
}
