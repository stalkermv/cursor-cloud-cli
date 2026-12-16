import Foundation

public struct CursorAPIErrorPayload: Sendable, Equatable, Codable {
    public struct Detail: Sendable, Equatable, Codable {
        public let code: String?
        public let message: String

        public init(code: String? = nil, message: String) {
            self.code = code
            self.message = message
        }

        private enum CodingKeys: String, CodingKey {
            case code, message, detail, error
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let code = try c.decodeIfPresent(String.self, forKey: .code)
            let msg = try c.decodeIfPresent(String.self, forKey: .message)
                ?? c.decodeIfPresent(String.self, forKey: .detail)
                ?? c.decodeIfPresent(String.self, forKey: .error)
            if let msg, !msg.isEmpty {
                self.code = code
                self.message = msg
            } else if let code, !code.isEmpty {
                self.code = code
                self.message = code
            } else {
                throw DecodingError.dataCorrupted(
                    DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing error message")
                )
            }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encodeIfPresent(code, forKey: .code)
            try c.encode(message, forKey: .message)
        }
    }

    public let error: Detail

    public init(error: Detail) {
        self.error = error
    }

    public init(code: String? = nil, message: String) {
        self.error = Detail(code: code, message: message)
    }

    private enum CodingKeys: String, CodingKey {
        case error
        case code
        case message
        case detail
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let topCode = try? container.decodeIfPresent(String.self, forKey: .code)

        if let nested = try? container.decode(Detail.self, forKey: .error) {
            self.error = Detail(code: nested.code ?? topCode, message: nested.message)
            return
        }

        if let errorString = try? container.decode(String.self, forKey: .error), !errorString.isEmpty {
            self.error = Detail(code: topCode, message: errorString)
            return
        }

        if let message = try? container.decode(String.self, forKey: .message), !message.isEmpty {
            self.error = Detail(code: topCode, message: message)
            return
        }

        if let detail = try? container.decode(String.self, forKey: .detail), !detail.isEmpty {
            self.error = Detail(code: topCode, message: detail)
            return
        }

        if let topCode, !topCode.isEmpty {
            self.error = Detail(code: topCode, message: topCode)
            return
        }

        throw DecodingError.dataCorrupted(
            DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "Unable to parse error payload from JSON"
            )
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(error, forKey: .error)
    }
}

public enum CursorCloudError: Error, Sendable, Equatable, LocalizedError {
    case missingCredentials
    case invalidCredentials(String)
    case invalidRequest(String)
    case unauthorized(code: String?, message: String)
    case notFound(code: String?, message: String)
    case conflict(code: String?, message: String)
    case rateLimited(retryAfterSeconds: Int?, message: String)
    case serverError(statusCode: Int, code: String?, message: String)
    case unexpectedStatusCode(statusCode: Int, code: String?, message: String)
    case transportError(String)
    case decodingError(String)
    case streamInterrupted(lastEventID: String?, reason: String)

    public var exitCode: Int32 {
        switch self {
        case .invalidRequest:
            return 2
        case .missingCredentials, .invalidCredentials, .unauthorized:
            return 3
        case .notFound:
            return 4
        case .conflict:
            return 5
        case .rateLimited:
            return 6
        case .serverError, .transportError, .streamInterrupted:
            return 7
        case .decodingError, .unexpectedStatusCode:
            return 1
        }
    }

    public var errorDescription: String? {
        switch self {
        case .missingCredentials:
            return "No Cursor Cloud API credentials found. Set CURSOR_API_KEY or run credentials setup."
        case .invalidCredentials(let details):
            return "Invalid Cursor Cloud credentials: \(details)"
        case .invalidRequest(let details):
            return "Invalid request: \(details)"
        case .unauthorized(let code, let message):
            if let code {
                return "Unauthorized (\(code)): \(message)"
            }
            return "Unauthorized: \(message)"
        case .notFound(let code, let message):
            if let code {
                return "Resource not found (\(code)): \(message)"
            }
            return "Resource not found: \(message)"
        case .conflict(let code, let message):
            if let code {
                return "Conflict (\(code)): \(message)"
            }
            return "Conflict: \(message)"
        case .rateLimited(let retryAfter, let message):
            if let retryAfter {
                return "Rate limited (retry after \(retryAfter)s): \(message)"
            }
            return "Rate limited: \(message)"
        case .serverError(let statusCode, let code, let message):
            if let code {
                return "Server error \(statusCode) (\(code)): \(message)"
            }
            return "Server error \(statusCode): \(message)"
        case .unexpectedStatusCode(let statusCode, let code, let message):
            if let code {
                return "Unexpected HTTP status \(statusCode) (\(code)): \(message)"
            }
            return "Unexpected HTTP status \(statusCode): \(message)"
        case .transportError(let details):
            return "Transport error: \(details)"
        case .decodingError(let details):
            return "Decoding error: \(details)"
        case .streamInterrupted(let lastEventID, let reason):
            if let lastEventID {
                return "Stream interrupted at event '\(lastEventID)': \(reason)"
            }
            return "Stream interrupted: \(reason)"
        }
    }

    public init(
        statusCode: Int,
        payload: CursorAPIErrorPayload?,
        retryAfterSeconds: Int? = nil,
        defaultMessage: String? = nil
    ) {
        let code = payload?.error.code
        let message = payload?.error.message ?? defaultMessage ?? "HTTP \(statusCode)"
        switch statusCode {
        case 400:
            self = .invalidRequest(message)
        case 401, 403:
            self = .unauthorized(code: code, message: message)
        case 404:
            self = .notFound(code: code, message: message)
        case 409:
            self = .conflict(code: code, message: message)
        case 429:
            self = .rateLimited(retryAfterSeconds: retryAfterSeconds, message: message)
        case 500...599:
            self = .serverError(statusCode: statusCode, code: code, message: message)
        default:
            self = .unexpectedStatusCode(statusCode: statusCode, code: code, message: message)
        }
    }
}
