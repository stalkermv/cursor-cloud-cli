import Foundation

extension CloudAgent: Codable {
    private enum CodingKeys: String, CodingKey {
        case agent
        case id, agentId, agent_id, name, status, archived, createdAt, created_at, updatedAt, updated_at
        case latestRunId, latest_run_id, latestRun, latest_run
        case repos, source, target, config, model, env, branch, prUrl, pr_url, pullRequestUrl, pull_request_url
        case modelId, model_id, environmentName, environment_name, url
    }

    private struct RunRef: Decodable {
        let id: String?, runId: String?, run_id: String?
        var resolvedId: String? { id ?? runId ?? run_id }
    }

    private struct SourceContainer: Decodable {
        let repos: [RepositorySpec]?
        let repository: RepositorySpec?
        let branch: String?
        let ref: String?
        let startingRef: String?
        let prUrl: String?

        enum Keys: String, CodingKey {
            case repos, repository, branch, ref, startingRef, starting_ref, prUrl, pr_url
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            self.repos = try c.decodeIfPresent([RepositorySpec].self, forKey: .repos)
            let decodedRef = try c.decodeIfPresent(String.self, forKey: .ref)
            let decodedStartingRef = try c.decodeIfPresent(String.self, forKey: .startingRef)
                ?? c.decodeIfPresent(String.self, forKey: .starting_ref)
            self.ref = decodedRef
            self.startingRef = decodedStartingRef
            self.branch = try c.decodeIfPresent(String.self, forKey: .branch)
            self.prUrl = try c.decodeIfPresent(String.self, forKey: .prUrl)
                ?? c.decodeIfPresent(String.self, forKey: .pr_url)

            if let repoObj = try? c.decodeIfPresent(RepositorySpec.self, forKey: .repository) {
                self.repository = repoObj
            } else if let repoURL = try? c.decodeIfPresent(String.self, forKey: .repository), !repoURL.isEmpty {
                self.repository = RepositorySpec(url: repoURL, startingRef: decodedRef ?? decodedStartingRef, prUrl: self.prUrl)
            } else {
                self.repository = nil
            }
        }
    }

    private struct TargetContainer: Decodable {
        let branchName: String?, branch_name: String?, branch: String?
        let prUrl: String?, pr_url: String?, pullRequestUrl: String?, pull_request_url: String?
        let url: String?

        var resolvedBranch: String? { branchName ?? branch_name ?? branch }
        var resolvedPR: String? { prUrl ?? pr_url ?? pullRequestUrl ?? pull_request_url }
    }

    private struct ConfigContainer: Decodable {
        let modelSpec: AgentModelSpec?, modelString: String?, modelId: String?, model_id: String?, env: AgentEnvironmentSpec?
        enum Keys: String, CodingKey { case model, modelId, model_id, env }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            self.modelSpec = try? c.decodeIfPresent(AgentModelSpec.self, forKey: .model)
            self.modelString = try? c.decodeIfPresent(String.self, forKey: .model)
            self.modelId = try c.decodeIfPresent(String.self, forKey: .modelId)
            self.model_id = try c.decodeIfPresent(String.self, forKey: .model_id)
            self.env = try? c.decodeIfPresent(AgentEnvironmentSpec.self, forKey: .env)
        }
    }

    public init(from decoder: Decoder) throws {
        let top = try decoder.container(keyedBy: CodingKeys.self)
        let c = (try? top.nestedContainer(keyedBy: CodingKeys.self, forKey: .agent)) ?? top

        guard let validId = try c.decodeIfPresent(String.self, forKey: .id)
            ?? c.decodeIfPresent(String.self, forKey: .agentId)
            ?? c.decodeIfPresent(String.self, forKey: .agent_id) else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing agent id")
            )
        }

        let name = try c.decodeIfPresent(String.self, forKey: .name)
        let status = try c.decodeIfPresent(String.self, forKey: .status)
        let archived: Bool? = if let isArchived = try c.decodeIfPresent(Bool.self, forKey: .archived) {
            isArchived
        } else if let status {
            status.uppercased() == "ARCHIVED"
        } else {
            nil
        }

        let createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
            ?? c.decodeIfPresent(String.self, forKey: .created_at)
        let updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
            ?? c.decodeIfPresent(String.self, forKey: .updated_at)

        let latestRunObj = (try? c.decodeIfPresent(RunRef.self, forKey: .latestRun))
            ?? (try? c.decodeIfPresent(RunRef.self, forKey: .latest_run))
        let latestRunId = try c.decodeIfPresent(String.self, forKey: .latestRunId)
            ?? c.decodeIfPresent(String.self, forKey: .latest_run_id)
            ?? latestRunObj?.resolvedId

        let source = try? c.decode(SourceContainer.self, forKey: .source)
        let target = try? c.decode(TargetContainer.self, forKey: .target)
        let config = try? c.decode(ConfigContainer.self, forKey: .config)
        let directEnv = try? c.decode(AgentEnvironmentSpec.self, forKey: .env)

        let repos: [RepositorySpec]? = if let directRepos = try? c.decode([RepositorySpec].self, forKey: .repos) {
            directRepos
        } else if let sourceRepos = source?.repos {
            sourceRepos
        } else if let singleRepo = source?.repository {
            [singleRepo]
        } else {
            nil
        }

        let branch = Self.firstNonEmpty([
            try c.decodeIfPresent(String.self, forKey: .branch),
            target?.resolvedBranch,
            source?.branch,
            source?.ref,
            source?.startingRef,
            repos?.first?.startingRef
        ])

        let prUrl = Self.firstNonEmpty([
            try c.decodeIfPresent(String.self, forKey: .prUrl),
            try c.decodeIfPresent(String.self, forKey: .pr_url),
            try c.decodeIfPresent(String.self, forKey: .pullRequestUrl),
            try c.decodeIfPresent(String.self, forKey: .pull_request_url),
            target?.resolvedPR,
            source?.prUrl,
            repos?.first?.prUrl
        ])

        let topModelString = try? c.decodeIfPresent(String.self, forKey: .model)
        let topModelObj = try? c.decodeIfPresent(AgentModelSpec.self, forKey: .model)
        let modelId = Self.firstNonEmpty([
            try c.decodeIfPresent(String.self, forKey: .modelId),
            try c.decodeIfPresent(String.self, forKey: .model_id),
            topModelString,
            topModelObj?.id,
            config?.modelId,
            config?.model_id,
            config?.modelSpec?.id,
            config?.modelString
        ])

        let environmentName = Self.firstNonEmpty([
            try c.decodeIfPresent(String.self, forKey: .environmentName),
            try c.decodeIfPresent(String.self, forKey: .environment_name),
            directEnv?.name, directEnv?.id, directEnv?.type,
            config?.env?.name, config?.env?.id, config?.env?.type
        ])

        let url = Self.firstNonEmpty([
            try c.decodeIfPresent(String.self, forKey: .url),
            target?.url
        ])

        self.init(
            id: validId, name: name, status: status, archived: archived,
            createdAt: createdAt, updatedAt: updatedAt, latestRunId: latestRunId,
            repos: repos, branch: branch, prUrl: prUrl,
            modelId: modelId, environmentName: environmentName, url: url
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(status, forKey: .status); try c.encodeIfPresent(archived, forKey: .archived)
        try c.encodeIfPresent(createdAt, forKey: .createdAt); try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(latestRunId, forKey: .latestRunId); try c.encodeIfPresent(repos, forKey: .repos)
        try c.encodeIfPresent(branch, forKey: .branch); try c.encodeIfPresent(prUrl, forKey: .prUrl)
        try c.encodeIfPresent(modelId, forKey: .modelId); try c.encodeIfPresent(environmentName, forKey: .environmentName)
        try c.encodeIfPresent(url, forKey: .url)
    }

    private static func firstNonEmpty(_ candidates: [String?]) -> String? {
        for value in candidates {
            if let value, !value.isEmpty { return value }
        }
        return nil
    }
}
