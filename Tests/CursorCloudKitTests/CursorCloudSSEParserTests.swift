import Foundation
import Testing
@testable import CursorCloudKit

@Suite("CursorCloudSSEParser Tests")
struct CursorCloudSSEParserTests {
    @Test("Parses standard SSE frames and ignores comments")
    func testSSEAccumulator() {
        var acc = SSEFrameAccumulator()
        #expect(acc.feed(line: ": this is a comment") == nil)
        #expect(acc.feed(line: "id: evt_1") == nil)
        #expect(acc.feed(line: "event: assistant") == nil)
        #expect(acc.feed(line: "data: line 1") == nil)
        #expect(acc.feed(line: "data: line 2") == nil)
        let frame = acc.feed(line: "")
        #expect(frame != nil)
        #expect(frame?.id == "evt_1")
        #expect(frame?.event == "assistant")
        #expect(frame?.data == "line 1\nline 2")
    }

    @Test("Parses status, thinking, and assistant payloads")
    func testSSEPayloads() {
        let statusFrame = RawSSEFrame(id: "1", event: "status", data: "{\"status\": \"RUNNING\", \"runId\": \"r1\"}")
        let statusEvent = RunStreamEvent(rawFrame: statusFrame)
        if case .status(let runId, let st) = statusEvent.payload {
            #expect(runId == "r1")
            #expect(st == .running)
        } else {
            Issue.record("Expected status payload")
        }

        let thinkingFrame = RawSSEFrame(id: "2", event: "thinking", data: "{\"delta\": \"Analyzing Swift code...\", \"durationMs\": 1200}")
        let thinkingEvent = RunStreamEvent(rawFrame: thinkingFrame)
        if case .thinking(let delta, let dur) = thinkingEvent.payload {
            #expect(delta == "Analyzing Swift code...")
            #expect(dur == 1200)
        } else {
            Issue.record("Expected thinking payload")
        }

        let assistantFrame = RawSSEFrame(id: "3", event: "assistant", data: "{\"delta\": \"Fixed the build issue.\"}")
        let assistantEvent = RunStreamEvent(rawFrame: assistantFrame)
        if case .assistant(let delta, _) = assistantEvent.payload {
            #expect(delta == "Fixed the build issue.")
        } else {
            Issue.record("Expected assistant payload")
        }
    }

    @Test("Parses toolCall and interactionUpdate payloads")
    func testSSEToolCallAndInteraction() {
        let toolData = "{\"id\": \"tc_1\", \"name\": \"shell_cmd\", \"status\": \"success\", \"arguments\": {\"cmd\": \"swift test\"}}"
        let toolFrame = RawSSEFrame(id: "4", event: "tool_call", data: toolData)
        let toolEvent = RunStreamEvent(rawFrame: toolFrame)
        if case .toolCall(let id, let name, let status, let args, _) = toolEvent.payload {
            #expect(id == "tc_1")
            #expect(name == "shell_cmd")
            #expect(status == "success")
            #expect(args == ["cmd": "swift test"])
        } else {
            Issue.record("Expected toolCall payload")
        }

        let intData = "{\"kind\": \"diff\", \"delta\": \"+ added file\"}"
        let intFrame = RawSSEFrame(id: "5", event: "interaction_update", data: intData)
        let intEvent = RunStreamEvent(rawFrame: intFrame)
        if case .interactionUpdate(let kind, let delta, _) = intEvent.payload {
            #expect(kind == "diff")
            #expect(delta == "+ added file")
        } else {
            Issue.record("Expected interactionUpdate payload")
        }
    }

    @Test("Parses result, heartbeat, and done payloads")
    func testSSEResultAndDone() {
        let resultData = "{\"summary\": \"All done\", \"durationMs\": 4500}"
        let resultFrame = RawSSEFrame(id: "6", event: "result", data: resultData)
        let resultEvent = RunStreamEvent(rawFrame: resultFrame)
        if case .result(let summary, let dur, _, _) = resultEvent.payload {
            #expect(summary == "All done")
            #expect(dur == 4500)
        } else {
            Issue.record("Expected result payload")
        }

        let doneFrame = RawSSEFrame(id: "7", event: nil, data: "[DONE]")
        let doneEvent = RunStreamEvent(rawFrame: doneFrame)
        #expect(doneEvent.payload == .done)
    }

    @Test("Explicit error and result events are not misclassified and CRLF frames parse")
    func testExplicitEventPrecedenceAndCRLF() {
        var acc = SSEFrameAccumulator()
        #expect(acc.feed(line: "id: 10\r") == nil)
        #expect(acc.feed(line: "event: error\r") == nil)
        #expect(acc.feed(line: "data: {\"code\": \"boom\", \"message\": \"Run crashed\"}\r") == nil)
        let frame = acc.feed(line: "\r")
        #expect(frame != nil)

        let errorEvent = RunStreamEvent(rawFrame: frame!)
        if case .error(let code, let message) = errorEvent.payload {
            #expect(code == "boom")
            #expect(message == "Run crashed")
        } else {
            Issue.record("Expected error payload, got \(errorEvent.payload)")
        }

        let resultFrame = RawSSEFrame(id: "11", event: "result", data: "{\"message\": \"Finished cleanly\", \"durationMs\": 1200}")
        let resultEvent = RunStreamEvent(rawFrame: resultFrame)
        if case .result(let summary, let dur, _, _) = resultEvent.payload {
            #expect(summary == "Finished cleanly")
            #expect(dur == 1200)
        } else {
            Issue.record("Expected result payload, got \(resultEvent.payload)")
        }
    }
}
