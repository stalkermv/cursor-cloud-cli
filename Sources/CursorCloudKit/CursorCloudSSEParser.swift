import Foundation

public struct RawSSEFrame: Sendable, Equatable {
    public let id: String?
    public let event: String?
    public let data: String

    public init(id: String? = nil, event: String? = nil, data: String) {
        self.id = id
        self.event = event
        self.data = data
    }
}

public enum RunStreamEventPayload: Sendable, Equatable, Codable {
    case status(runId: String?, status: RunStatus)
    case assistant(delta: String, turnId: String?)
    case thinking(delta: String, durationMs: Int?)
    case toolCall(id: String?, name: String, status: String?, arguments: JSONValue?, result: JSONValue?)
    case interactionUpdate(kind: String, delta: String?, raw: JSONValue)
    case result(summary: String?, durationMs: Int?, git: RunGitMetadata?, usage: RunTokenUsage?)
    case error(code: String?, message: String)
    case heartbeat(timestamp: Int?)
    case done
    case unknown(event: String?, data: String)
}

public struct RunStreamEvent: Sendable, Equatable, Codable {
    public let id: String?
    public let event: String?
    public let payload: RunStreamEventPayload

    public init(id: String? = nil, event: String? = nil, payload: RunStreamEventPayload) {
        self.id = id
        self.event = event
        self.payload = payload
    }
}

public struct SSEFrameAccumulator: Sendable {
    private var currentId: String?
    private var currentEvent: String?
    private var dataLines: [String] = []

    public init() {}

    public mutating func feed(line: String) -> RawSSEFrame? {
        let cleanLine = line.hasSuffix("\r") ? String(line.dropLast()) : line
        if cleanLine.isEmpty {
            return flush()
        }

        if cleanLine.hasPrefix(":") {
            return nil
        }

        if cleanLine.hasPrefix("id:") {
            let value = extractValue(from: cleanLine, prefixLength: 3)
            currentId = value
        } else if cleanLine.hasPrefix("event:") {
            let value = extractValue(from: cleanLine, prefixLength: 6)
            currentEvent = value
        } else if cleanLine.hasPrefix("data:") {
            let value = extractValue(from: cleanLine, prefixLength: 5)
            dataLines.append(value)
        }
        return nil
    }

    public mutating func finish() -> RawSSEFrame? {
        flush()
    }

    private mutating func flush() -> RawSSEFrame? {
        guard currentId != nil || currentEvent != nil || !dataLines.isEmpty else {
            return nil
        }
        let joinedData = dataLines.joined(separator: "\n")
        let frame = RawSSEFrame(id: currentId, event: currentEvent, data: joinedData)
        currentId = nil
        currentEvent = nil
        dataLines.removeAll(keepingCapacity: true)
        return frame
    }

    private func extractValue(from line: String, prefixLength: Int) -> String {
        let index = line.index(line.startIndex, offsetBy: prefixLength)
        let remainder = line[index...]
        if remainder.hasPrefix(" ") {
            let valueIndex = remainder.index(after: remainder.startIndex)
            return String(remainder[valueIndex...])
        }
        return String(remainder)
    }
}

extension RunStreamEvent {
    public init(rawFrame: RawSSEFrame) {
        self.id = rawFrame.id
        self.event = rawFrame.event

        let trimmedData = rawFrame.data.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedData == "[DONE]" || rawFrame.event == "done" {
            self.payload = .done
            return
        }

        let eventLower = rawFrame.event?.lowercased()

        if eventLower == "heartbeat" || eventLower == "ping" {
            let ts = RunStreamEvent.extractTimestamp(from: rawFrame.data)
            self.payload = .heartbeat(timestamp: ts)
            return
        }

        guard let dataBytes = rawFrame.data.data(using: .utf8),
              let json = try? JSONDecoder().decode([String: JSONValue].self, from: dataBytes) else {
            if eventLower == "assistant" && !trimmedData.isEmpty {
                self.payload = .assistant(delta: trimmedData, turnId: nil)
            } else if eventLower == "thinking" && !trimmedData.isEmpty {
                self.payload = .thinking(delta: trimmedData, durationMs: nil)
            } else {
                self.payload = .unknown(event: rawFrame.event, data: rawFrame.data)
            }
            return
        }

        if eventLower == "tool_call" || eventLower == "toolcall" {
            let toolContainer = json["tool_call"] ?? json["toolCall"] ?? .object(json)
            self.payload = RunStreamEvent.extractToolCall(from: toolContainer, fallback: json)
            return
        }

        if eventLower == "interaction_update" || eventLower == "interactionupdate" {
            let kind = RunStreamEvent.stringVal(json["kind"] ?? json["type"]) ?? "interaction"
            let delta = RunStreamEvent.stringVal(json["delta"])
            self.payload = .interactionUpdate(kind: kind, delta: delta, raw: .object(json))
            return
        }

        if eventLower == "error" {
            let err = try? JSONDecoder().decode(CursorAPIErrorPayload.self, from: dataBytes)
            let code = err?.error.code ?? RunStreamEvent.stringVal(json["code"])
            let msg = err?.error.message ?? RunStreamEvent.stringVal(json["message"]) ?? trimmedData
            self.payload = .error(code: code, message: msg)
            return
        }

        if eventLower == "result" {
            let summary = RunStreamEvent.stringVal(json["summary"] ?? json["result"] ?? json["message"])
            let duration = RunStreamEvent.intVal(json["durationMs"] ?? json["duration_ms"])
            let git = try? JSONDecoder().decode(RunGitMetadata.self, from: dataBytes)
            let usage = try? JSONDecoder().decode(RunTokenUsage.self, from: dataBytes)
            self.payload = .result(summary: summary, durationMs: duration, git: git, usage: usage)
            return
        }

        if eventLower == "thinking" {
            let delta = RunStreamEvent.stringVal(json["delta"] ?? json["thinking"] ?? json["text"]) ?? ""
            let dur = RunStreamEvent.intVal(json["durationMs"] ?? json["duration_ms"])
            self.payload = .thinking(delta: delta, durationMs: dur)
            return
        }

        if eventLower == "status" {
            let runId = RunStreamEvent.stringVal(json["runId"] ?? json["run_id"])
            if let st = RunStreamEvent.stringVal(json["status"]) {
                let status = RunStatus(rawValue: st.uppercased()) ?? .unknown
                self.payload = .status(runId: runId, status: status)
                return
            }
        }

        if eventLower == "assistant" || eventLower == "message" {
            let turnId = RunStreamEvent.stringVal(json["turnId"] ?? json["turn_id"])
            let delta = RunStreamEvent.extractDelta(from: json)
            self.payload = .assistant(delta: delta, turnId: turnId)
            return
        }

        if eventLower == nil {
            if json["tool_call"] != nil || json["toolCall"] != nil {
                let toolContainer = json["tool_call"] ?? json["toolCall"] ?? .object(json)
                self.payload = RunStreamEvent.extractToolCall(from: toolContainer, fallback: json)
                return
            }
            if json["kind"] != nil && json["delta"] != nil {
                let kind = RunStreamEvent.stringVal(json["kind"] ?? json["type"]) ?? "interaction"
                let delta = RunStreamEvent.stringVal(json["delta"])
                self.payload = .interactionUpdate(kind: kind, delta: delta, raw: .object(json))
                return
            }
            if json["error"] != nil {
                let err = try? JSONDecoder().decode(CursorAPIErrorPayload.self, from: dataBytes)
                let code = err?.error.code ?? RunStreamEvent.stringVal(json["code"])
                let msg = err?.error.message ?? RunStreamEvent.stringVal(json["message"]) ?? trimmedData
                self.payload = .error(code: code, message: msg)
                return
            }
            if json["summary"] != nil {
                let summary = RunStreamEvent.stringVal(json["summary"] ?? json["result"])
                let duration = RunStreamEvent.intVal(json["durationMs"] ?? json["duration_ms"])
                let git = try? JSONDecoder().decode(RunGitMetadata.self, from: dataBytes)
                let usage = try? JSONDecoder().decode(RunTokenUsage.self, from: dataBytes)
                self.payload = .result(summary: summary, durationMs: duration, git: git, usage: usage)
                return
            }
            if json["thinking"] != nil && json["delta"] == nil {
                let delta = RunStreamEvent.stringVal(json["thinking"] ?? json["text"]) ?? ""
                let dur = RunStreamEvent.intVal(json["durationMs"] ?? json["duration_ms"])
                self.payload = .thinking(delta: delta, durationMs: dur)
                return
            }
            if json["status"] != nil && json["delta"] == nil && json["name"] == nil {
                let runId = RunStreamEvent.stringVal(json["runId"] ?? json["run_id"])
                if let st = RunStreamEvent.stringVal(json["status"]) {
                    let status = RunStatus(rawValue: st.uppercased()) ?? .unknown
                    self.payload = .status(runId: runId, status: status)
                    return
                }
            }
            if json["delta"] != nil || json["message"] != nil {
                let turnId = RunStreamEvent.stringVal(json["turnId"] ?? json["turn_id"])
                let delta = RunStreamEvent.extractDelta(from: json)
                self.payload = .assistant(delta: delta, turnId: turnId)
                return
            }
        }

        self.payload = .unknown(event: rawFrame.event, data: rawFrame.data)
    }

    private static func stringVal(_ value: JSONValue?) -> String? {
        guard case .string(let s) = value else { return nil }
        return s
    }

    private static func intVal(_ value: JSONValue?) -> Int? {
        if case .int(let i) = value { return i }
        if case .double(let d) = value { return Int(d) }
        return nil
    }

    private static func extractTimestamp(from dataString: String) -> Int? {
        guard let dataBytes = dataString.data(using: .utf8),
              let dict = try? JSONDecoder().decode([String: JSONValue].self, from: dataBytes) else {
            return nil
        }
        return intVal(dict["timestamp"] ?? dict["ts"])
    }

    private static func extractDelta(from dict: [String: JSONValue]) -> String {
        if let direct = stringVal(dict["delta"]) { return direct }
        if let text = stringVal(dict["text"]) { return text }
        if case .object(let deltaObj) = dict["delta"], let text = stringVal(deltaObj["text"]) {
            return text
        }
        if case .object(let msgObj) = dict["message"] {
            if let text = stringVal(msgObj["content"]) { return text }
            if case .array(let contents) = msgObj["content"] {
                for item in contents {
                    if case .object(let contentItem) = item, let text = stringVal(contentItem["text"]) {
                        return text
                    }
                }
            }
        }
        return ""
    }

    private static func extractToolCall(from value: JSONValue, fallback: [String: JSONValue]) -> RunStreamEventPayload {
        let dict: [String: JSONValue]
        if case .object(let o) = value {
            dict = o
        } else {
            dict = fallback
        }
        let id = stringVal(dict["id"] ?? dict["toolCallId"] ?? dict["tool_call_id"])
        let name = stringVal(dict["name"] ?? dict["tool"] ?? dict["toolName"]) ?? "unknown"
        let status = stringVal(dict["status"] ?? dict["state"])
        let args = dict["arguments"] ?? dict["args"] ?? dict["parameters"]
        let result = dict["result"] ?? dict["output"]
        return .toolCall(id: id, name: name, status: status, arguments: args, result: result)
    }
}
