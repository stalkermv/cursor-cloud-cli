import Foundation
import Testing
@testable import CursorCloudKit

@Suite("CursorCloudKit Tests")
struct CursorCloudKitTests {
    @Test("Configures default baseURL and credentials")
    func testConfig() throws {
        let creds = try CursorCloudCredentials(apiKey: "key_abc", scheme: .bearer)
        let config = CursorCloudClientConfiguration()
        #expect(creds.apiKey == "key_abc")
        #expect(creds.scheme == .bearer)
        #expect(config.baseURL.absoluteString == "https://api.cursor.com")
    }

    @Test("SSE parser parses assistant event block")
    func testSSEParser() {
        var accumulator = SSEFrameAccumulator()
        _ = accumulator.feed(line: "event: assistant")
        _ = accumulator.feed(line: "data: Hello Cursor Cloud!")
        let frame = accumulator.finish()
        #expect(frame != nil)
        if let frame {
            let event = RunStreamEvent(rawFrame: frame)
            if case .assistant(let delta, _) = event.payload {
                #expect(delta == "Hello Cursor Cloud!")
            } else {
                Issue.record("Expected assistant payload")
            }
        }
    }
}
