import Foundation
import CursorCloudKit

/// User-facing or agent-facing CLI error wrapper.
public struct CLIError: Error, Sendable {
    public let code: String
    public let message: String
    public let exitCode: ExitCode

    public init(code: String, message: String, exitCode: ExitCode) {
        self.code = code
        self.message = message
        self.exitCode = exitCode
    }

    public static func invalidArguments(_ message: String) -> CLIError {
        CLIError(code: "INVALID_ARGUMENTS", message: message, exitCode: .invalidArguments)
    }

    public static func authentication(_ message: String) -> CLIError {
        CLIError(code: "AUTH_ERROR", message: message, exitCode: .authenticationError)
    }

    public static func notFound(_ message: String) -> CLIError {
        CLIError(code: "NOT_FOUND", message: message, exitCode: .notFound)
    }

    public static func conflict(_ message: String) -> CLIError {
        CLIError(code: "CONFLICT", message: message, exitCode: .conflict)
    }

    public static func rateLimited(_ message: String) -> CLIError {
        CLIError(code: "RATE_LIMITED", message: message, exitCode: .rateLimited)
    }

    public static func networkOrServer(_ message: String) -> CLIError {
        CLIError(code: "SERVER_ERROR", message: message, exitCode: .networkOrServerError)
    }

    public static func general(_ message: String) -> CLIError {
        CLIError(code: "GENERAL_ERROR", message: message, exitCode: .generalError)
    }

    public static func from(error: any Error) -> CLIError {
        if let cliError = error as? CLIError {
            return cliError
        }
        if let cloudError = error as? CursorCloudError {
            let exitCodeEnum = ExitCode(rawValue: cloudError.exitCode) ?? .generalError
            let codeString: String
            switch cloudError {
            case .missingCredentials, .invalidCredentials, .unauthorized:
                codeString = "AUTH_ERROR"
            case .invalidRequest:
                codeString = "INVALID_REQUEST"
            case .notFound:
                codeString = "NOT_FOUND"
            case .conflict:
                codeString = "CONFLICT"
            case .rateLimited:
                codeString = "RATE_LIMITED"
            case .serverError, .transportError, .streamInterrupted:
                codeString = "SERVER_ERROR"
            case .decodingError:
                codeString = "DECODING_ERROR"
            case .unexpectedStatusCode:
                codeString = "UNEXPECTED_STATUS"
            }
            return CLIError(
                code: codeString,
                message: cloudError.errorDescription ?? cloudError.localizedDescription,
                exitCode: exitCodeEnum
            )
        }
        return CLIError(code: "UNEXPECTED_ERROR", message: error.localizedDescription, exitCode: .generalError)
    }

    public func toJSONData() -> Data {
        struct Payload: Encodable {
            struct Inner: Encodable {
                let code: String
                let message: String
                let exitCode: Int32
            }
            let error: Inner
        }
        let payload = Payload(error: .init(code: code, message: message, exitCode: exitCode.rawValue))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(payload)) ?? Data()
    }
}
