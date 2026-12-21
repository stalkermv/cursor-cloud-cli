#if canImport(FoundationNetworking)
import Foundation
import FoundationNetworking
import Testing
@testable import CursorCloudKit

@Suite("Linux byte stream")
struct LinuxByteStreamTests {
    private func stream(_ chunks: [String]) -> LinuxByteStream {
        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        for chunk in chunks {
            continuation.yield(Data(chunk.utf8))
        }
        continuation.finish()
        return LinuxByteStream(chunks: stream)
    }

    @Test("Splits lines across chunks and keeps empty lines")
    func splitsLines() async throws {
        let bytes = stream(["event: a\r\nda", "ta: 1\r\n\r\nevent: b\n", "data: 2\n\nid: 3"])
        var lines: [String] = []
        for try await line in bytes.lines {
            lines.append(line)
        }
        #expect(lines == ["event: a", "data: 1", "", "event: b", "data: 2", "", "id: 3"])
    }

    @Test("Yields every byte in order")
    func yieldsBytes() async throws {
        let bytes = stream(["ab", "", "c"])
        var collected: [UInt8] = []
        for try await byte in bytes {
            collected.append(byte)
        }
        #expect(collected == Array("abc".utf8))
    }
}
#endif
