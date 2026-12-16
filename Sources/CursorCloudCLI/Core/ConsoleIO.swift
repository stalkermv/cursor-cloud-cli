import Foundation

/// Handles strictly separated stdout / stderr emission, JSON encoding, and formatting.
public final class ConsoleIO: Sendable {
    public let stdoutWriter: @Sendable (String) -> Void
    public let stderrWriter: @Sendable (String) -> Void
    public let stdinReader: @Sendable () -> String?
    public let isJSONMode: Bool
    public let colorsEnabled: Bool

    public init(
        stdoutWriter: @escaping @Sendable (String) -> Void = { print($0) },
        stderrWriter: @escaping @Sendable (String) -> Void = {
            FileHandle.standardError.write(Data(($0 + "\n").utf8))
        },
        stdinReader: @escaping @Sendable () -> String? = { readLine() },
        isJSONMode: Bool = false,
        colorsEnabled: Bool = false
    ) {
        self.stdoutWriter = stdoutWriter
        self.stderrWriter = stderrWriter
        self.stdinReader = stdinReader
        self.isJSONMode = isJSONMode
        self.colorsEnabled = colorsEnabled
    }

    public func printOut(_ message: String) {
        stdoutWriter(message)
    }

    public func printErr(_ message: String) {
        stderrWriter(message)
    }

    public func printJSON<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value), let string = String(data: data, encoding: .utf8) {
            stdoutWriter(string)
        } else {
            stdoutWriter("{}")
        }
    }

    public func printJSONLine<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(value), let string = String(data: data, encoding: .utf8) {
            stdoutWriter(string)
        }
    }

    public func emitError(_ error: CLIError) {
        if isJSONMode {
            if let jsonString = String(data: error.toJSONData(), encoding: .utf8) {
                stderrWriter(jsonString)
            }
        } else {
            let prefix = ANSIColor.red.wrap("Error [\(error.code)]:", enabled: colorsEnabled)
            stderrWriter("\(prefix) \(error.message)")
        }
    }

    public func readPipedOrInteractivePrompt() -> String? {
        var lines: [String] = []
        while let line = stdinReader() {
            lines.append(line)
        }
        let joined = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }
}
