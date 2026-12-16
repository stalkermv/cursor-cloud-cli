import Foundation

public enum JSONValue: Sendable, Equatable, Codable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? container.decode(Int.self) {
            self = .int(i)
        } else if let d = try? container.decode(Double.self) {
            self = .double(d)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let a = try? container.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? container.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorrupted(
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Unsupported JSON value")
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .int(let i): try container.encode(i)
        case .double(let d): try container.encode(d)
        case .bool(let b): try container.encode(b)
        case .object(let o): try container.encode(o)
        case .array(let a): try container.encode(a)
        case .null: try container.encodeNil()
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
}
extension JSONValue: ExpressibleByIntegerLiteral {
    public init(integerLiteral value: Int) { self = .int(value) }
}
extension JSONValue: ExpressibleByFloatLiteral {
    public init(floatLiteral value: Double) { self = .double(value) }
}
extension JSONValue: ExpressibleByBooleanLiteral {
    public init(booleanLiteral value: Bool) { self = .bool(value) }
}
extension JSONValue: ExpressibleByArrayLiteral {
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
}
extension JSONValue: ExpressibleByDictionaryLiteral {
    public init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .object(Dictionary(uniqueKeysWithValues: elements))
    }
}
extension JSONValue: ExpressibleByNilLiteral {
    public init(nilLiteral: ()) { self = .null }
}

public struct CursorModelInfo: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public let name: String?
    public let isDefault: Bool?
    public let params: JSONValue?

    public init(id: String, name: String? = nil, isDefault: Bool? = nil, params: JSONValue? = nil) {
        self.id = id; self.name = name; self.isDefault = isDefault; self.params = params
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, displayName, display_name, isDefault, is_default, params, parameters
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decodeIfPresent(String.self, forKey: .name)
            ?? c.decodeIfPresent(String.self, forKey: .displayName)
            ?? c.decodeIfPresent(String.self, forKey: .display_name)
        self.isDefault = try c.decodeIfPresent(Bool.self, forKey: .isDefault)
            ?? c.decodeIfPresent(Bool.self, forKey: .is_default)
            ?? (self.id == "default" ? true : nil)
        self.params = try c.decodeIfPresent(JSONValue.self, forKey: .params)
            ?? c.decodeIfPresent(JSONValue.self, forKey: .parameters)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(isDefault, forKey: .isDefault)
        try c.encodeIfPresent(params, forKey: .params)
    }
}

public struct CursorRepositoryInfo: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public let name: String?
    public let fullName: String?
    public let url: String
    public let defaultBranch: String?

    public init(id: String, name: String? = nil, fullName: String? = nil, url: String, defaultBranch: String? = nil) {
        self.id = id; self.name = name; self.fullName = fullName; self.url = url; self.defaultBranch = defaultBranch
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, owner, repository, fullName, full_name, url, defaultBranch, default_branch
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawOwner = try c.decodeIfPresent(String.self, forKey: .owner)
        let rawName = try c.decodeIfPresent(String.self, forKey: .name)
        let rawFullName = try c.decodeIfPresent(String.self, forKey: .fullName) ?? c.decodeIfPresent(String.self, forKey: .full_name)
        let resolvedFull = rawFullName ?? ((rawOwner != nil && rawName != nil) ? "\(rawOwner!)/\(rawName!)" : nil)
        let decodedUrl = try c.decodeIfPresent(String.self, forKey: .url)
            ?? c.decodeIfPresent(String.self, forKey: .repository)
            ?? resolvedFull.map { "https://github.com/\($0)" }
        guard let decodedUrl else {
            throw DecodingError.keyNotFound(CodingKeys.url, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing repository url"))
        }
        self.url = decodedUrl
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? decodedUrl
        let parsedPath = URL(string: decodedUrl)?.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.fullName = resolvedFull ?? parsedPath
        self.name = rawName ?? self.fullName?.split(separator: "/").last.map(String.init)
        self.defaultBranch = try c.decodeIfPresent(String.self, forKey: .defaultBranch) ?? c.decodeIfPresent(String.self, forKey: .default_branch)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(fullName, forKey: .fullName)
        try c.encode(url, forKey: .url)
        try c.encodeIfPresent(defaultBranch, forKey: .defaultBranch)
    }
}

public struct CloudEnvironment: Sendable, Equatable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let owner: String?
    public let repos: [RepositorySpec]?
    public let createdAt: String?
    public let updatedAt: String?
    public var image: String? { nil }
    public var description: String? { nil }

    public init(
        id: String, name: String, owner: String? = nil,
        repos: [RepositorySpec]? = nil, createdAt: String? = nil, updatedAt: String? = nil
    ) {
        self.id = id; self.name = name; self.owner = owner
        self.repos = repos; self.createdAt = createdAt; self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case environment, id, name, owner, repos, createdAt, created_at, updatedAt, updated_at
    }

    public init(from decoder: Decoder) throws {
        let top = try decoder.container(keyedBy: CodingKeys.self)
        let c = (try? top.nestedContainer(keyedBy: CodingKeys.self, forKey: .environment)) ?? top
        let decodedId = try c.decode(String.self, forKey: .id)
        self.id = decodedId
        let decodedRepos = try c.decodeIfPresent([RepositorySpec].self, forKey: .repos)
        self.repos = decodedRepos
        let fallbackName = decodedRepos?.first.flatMap { URL(string: $0.url)?.lastPathComponent } ?? decodedId
        self.name = try c.decodeIfPresent(String.self, forKey: .name) ?? fallbackName
        self.owner = try c.decodeIfPresent(String.self, forKey: .owner)
        self.createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
            ?? c.decodeIfPresent(String.self, forKey: .created_at)
        self.updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
            ?? c.decodeIfPresent(String.self, forKey: .updated_at)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(owner, forKey: .owner); try c.encodeIfPresent(repos, forKey: .repos)
        try c.encodeIfPresent(createdAt, forKey: .createdAt); try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }
}

public struct CreateEnvironmentRequest: Sendable, Equatable, Codable {
    public let owner: String
    public let name: String
    public let repos: [RepositorySpec]?
    public let environmentJson: String?

    public init(owner: String, name: String, repos: [RepositorySpec]? = nil, environmentJson: String? = nil) {
        self.owner = owner; self.name = name; self.repos = repos; self.environmentJson = environmentJson
    }

    private enum CodingKeys: String, CodingKey {
        case owner, name, repos, environmentJson, environment_json
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.owner = try c.decode(String.self, forKey: .owner)
        self.name = try c.decode(String.self, forKey: .name)
        self.repos = try c.decodeIfPresent([RepositorySpec].self, forKey: .repos)
        self.environmentJson = try c.decodeIfPresent(String.self, forKey: .environmentJson)
            ?? c.decodeIfPresent(String.self, forKey: .environment_json)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(owner, forKey: .owner); try c.encode(name, forKey: .name)
        try c.encodeIfPresent(repos, forKey: .repos)
        try c.encodeIfPresent(environmentJson, forKey: .environmentJson)
    }
}

public struct AgentArtifact: Sendable, Equatable, Codable {
    public let path: String
    public let sizeBytes: Int?
    public let createdAt: String?

    public init(path: String, sizeBytes: Int? = nil, createdAt: String? = nil) {
        self.path = path; self.sizeBytes = sizeBytes; self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case path, sizeBytes, size_bytes, createdAt, created_at
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.path = try c.decode(String.self, forKey: .path)
        self.sizeBytes = try c.decodeIfPresent(Int.self, forKey: .sizeBytes)
            ?? c.decodeIfPresent(Int.self, forKey: .size_bytes)
        self.createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
            ?? c.decodeIfPresent(String.self, forKey: .created_at)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(path, forKey: .path)
        try c.encodeIfPresent(sizeBytes, forKey: .sizeBytes)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
    }
}

public struct ArtifactDownloadInfo: Sendable, Equatable, Codable {
    public let downloadUrl: String

    public init(downloadUrl: String) { self.downloadUrl = downloadUrl }

    private enum CodingKeys: String, CodingKey { case downloadUrl, download_url, url }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let u = try c.decodeIfPresent(String.self, forKey: .downloadUrl)
            ?? c.decodeIfPresent(String.self, forKey: .download_url)
            ?? c.decodeIfPresent(String.self, forKey: .url) {
            self.downloadUrl = u
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.downloadUrl,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Missing download URL")
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(downloadUrl, forKey: .downloadUrl)
    }
}
