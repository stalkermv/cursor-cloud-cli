import Foundation

extension AgentRun: Codable {
    private enum CodingKeys: String, CodingKey {
        case run, delivery
        case id, runId, run_id, agentId, agent_id, status
        case createdAt, created_at, updatedAt, updated_at, durationMs, duration_ms
        case promptText, prompt_text, prompt, summary, result
        case pullRequestUrl, pull_request_url, prUrl, pr_url, git, usage, error
    }

    public init(from decoder: Decoder) throws {
        let top = try decoder.container(keyedBy: CodingKeys.self)
        let topDelivery = try top.decodeIfPresent(String.self, forKey: .delivery)
        let topAgentId = try top.decodeIfPresent(String.self, forKey: .agentId)
            ?? top.decodeIfPresent(String.self, forKey: .agent_id)
        let c = (try? top.nestedContainer(keyedBy: CodingKeys.self, forKey: .run)) ?? top

        let decodedDelivery = (try? c.decodeIfPresent(String.self, forKey: .delivery)) ?? topDelivery
        let rawId = try c.decodeIfPresent(String.self, forKey: .id)
            ?? c.decodeIfPresent(String.self, forKey: .runId)
            ?? c.decodeIfPresent(String.self, forKey: .run_id)

        let resolvedId: String
        let isPureDeliveryAck: Bool
        if let rawId, !rawId.isEmpty {
            resolvedId = rawId
            isPureDeliveryAck = false
        } else if let decodedDelivery, !decodedDelivery.isEmpty {
            resolvedId = "steered"
            isPureDeliveryAck = true
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing run id")
            )
        }

        let decodedStatus = try? c.decode(RunStatus.self, forKey: .status)
        let resolvedStatus = decodedStatus ?? (isPureDeliveryAck ? .running : .unknown)

        let decodedAgentId = try c.decodeIfPresent(String.self, forKey: .agentId)
            ?? c.decodeIfPresent(String.self, forKey: .agent_id)
            ?? topAgentId
        let decodedCreatedAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
            ?? c.decodeIfPresent(String.self, forKey: .created_at)
        let decodedUpdatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
            ?? c.decodeIfPresent(String.self, forKey: .updated_at)
        let decodedDurationMs = try c.decodeIfPresent(Int.self, forKey: .durationMs)
            ?? c.decodeIfPresent(Int.self, forKey: .duration_ms)

        let decodedPrompt = Self.decodePromptText(from: c)
        let (decodedSummary, resultPR) = Self.decodeSummaryAndPR(from: c)
        let decodedGit = try c.decodeIfPresent(RunGitMetadata.self, forKey: .git)
        let decodedUsage = try c.decodeIfPresent(RunTokenUsage.self, forKey: .usage)
        let decodedError = try c.decodeIfPresent(CursorAPIErrorPayload.Detail.self, forKey: .error)

        let rawTopPR = try c.decodeIfPresent(String.self, forKey: .pullRequestUrl)
            ?? c.decodeIfPresent(String.self, forKey: .pull_request_url)
            ?? c.decodeIfPresent(String.self, forKey: .prUrl)
            ?? c.decodeIfPresent(String.self, forKey: .pr_url)
        let resolvedPR = Self.nonEmpty(rawTopPR)
            ?? Self.nonEmpty(resultPR)
            ?? Self.nonEmpty(decodedGit?.pullRequestUrl)
            ?? decodedGit?.branches?.compactMap(\.prUrl).first(where: { !$0.isEmpty })

        self.init(
            id: resolvedId,
            agentId: decodedAgentId,
            status: resolvedStatus,
            createdAt: decodedCreatedAt,
            updatedAt: decodedUpdatedAt,
            durationMs: decodedDurationMs,
            promptText: decodedPrompt,
            summary: decodedSummary,
            pullRequestUrl: resolvedPR,
            git: decodedGit,
            usage: decodedUsage,
            error: decodedError,
            delivery: decodedDelivery
        )
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(agentId, forKey: .agentId)
        try c.encode(status, forKey: .status)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(durationMs, forKey: .durationMs)
        try c.encodeIfPresent(promptText, forKey: .promptText)
        try c.encodeIfPresent(summary, forKey: .summary)
        try c.encodeIfPresent(pullRequestUrl, forKey: .pullRequestUrl)
        try c.encodeIfPresent(git, forKey: .git)
        try c.encodeIfPresent(usage, forKey: .usage)
        try c.encodeIfPresent(error, forKey: .error)
        try c.encodeIfPresent(delivery, forKey: .delivery)
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func decodePromptText(from c: KeyedDecodingContainer<CodingKeys>) -> String? {
        if let direct = try? c.decode(String.self, forKey: .promptText) { return direct }
        if let snake = try? c.decode(String.self, forKey: .prompt_text) { return snake }
        if let input = try? c.decode(PromptInput.self, forKey: .prompt) { return input.text }
        if let string = try? c.decode(String.self, forKey: .prompt) { return string }
        return nil
    }

    private static func decodeSummaryAndPR(
        from c: KeyedDecodingContainer<CodingKeys>
    ) -> (summary: String?, prUrl: String?) {
        var decodedSummary = try? c.decodeIfPresent(String.self, forKey: .summary)
        var decodedPR: String?
        if let resultString = try? c.decode(String.self, forKey: .result) {
            if decodedSummary == nil { decodedSummary = resultString }
        } else if let resultDict = try? c.decode([String: JSONValue].self, forKey: .result) {
            if decodedSummary == nil,
               case .string(let s) = resultDict["summary"] ?? resultDict["text"] ?? resultDict["message"] {
                decodedSummary = s
            }
            if case .string(let pr) = resultDict["pullRequestUrl"]
                ?? resultDict["pull_request_url"]
                ?? resultDict["prUrl"]
                ?? resultDict["pr_url"]
                ?? resultDict["url"] {
                decodedPR = pr
            }
        }
        return (decodedSummary, decodedPR)
    }
}
