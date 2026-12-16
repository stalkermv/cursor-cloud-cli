import Foundation
import CursorCloudKit

/// Parsed representation of CLI input flags and positional tokens.
public struct ParsedCommandLine: Sendable {
    public var isJSON: Bool = false
    public var apiKey: String?
    public var authScheme: CursorCloudAuthScheme = .bearer
    public var baseURL: URL?
    public var noColor: Bool = false
    public var isHelp: Bool = false
    public var isVersion: Bool = false

    public var commandPath: [String] = []
    public var options: [String: [String]] = [:]
    public var positionalArgs: [String] = []

    public init() {}

    public func value(for option: String) -> String? {
        options[option]?.last
    }

    public func values(for option: String) -> [String] {
        options[option] ?? []
    }

    public func hasFlag(_ flag: String) -> Bool {
        options[flag] != nil
    }
}
