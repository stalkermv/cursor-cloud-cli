import Foundation

/// Exit codes returned by the `cursor-cloud` CLI.
public enum ExitCode: Int32, Sendable {
    case success = 0
    case generalError = 1
    case invalidArguments = 2
    case authenticationError = 3
    case notFound = 4
    case conflict = 5
    case rateLimited = 6
    case networkOrServerError = 7
}
