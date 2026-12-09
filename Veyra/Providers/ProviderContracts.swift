import Foundation

struct ProviderID: RawRepresentable, Hashable, Codable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static let openAI = ProviderID(rawValue: "openai")
    static let anthropic = ProviderID(rawValue: "anthropic")
    static let google = ProviderID(rawValue: "google")
    static let openRouter = ProviderID(rawValue: "openrouter")
    static let custom = ProviderID(rawValue: "custom")
}

struct ProviderAccountConfiguration: Equatable, Codable, Sendable {
    let provider: ProviderID
    let displayName: String
    let baseURL: URL?

    init(provider: ProviderID, displayName: String, baseURL: URL? = nil) throws {
        let trimmedName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw ProviderConfigurationError.emptyDisplayName }
        if let baseURL {
            try CustomProviderURL.validate(baseURL)
        }
        self.provider = provider
        self.displayName = trimmedName
        self.baseURL = baseURL
    }

    private enum CodingKeys: String, CodingKey {
        case provider, displayName, baseURL
    }

    init(from decoder: any Decoder) throws {
        do {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            try self.init(
                provider: values.decode(ProviderID.self, forKey: .provider),
                displayName: values.decode(String.self, forKey: .displayName),
                baseURL: values.decodeIfPresent(URL.self, forKey: .baseURL)
            )
        } catch let error as ProviderConfigurationError {
            throw error
        } catch {
            throw ProviderConfigurationError.invalidBaseURL
        }
    }
}

enum ProviderConfigurationError: Error, Equatable, LocalizedError, Sendable {
    case emptyDisplayName
    case invalidBaseURL
    case insecureBaseURL
    case baseURLContainsCredentials

    var errorDescription: String? {
        switch self {
        case .emptyDisplayName: "The provider account name cannot be empty."
        case .invalidBaseURL: "The provider URL must include a valid host."
        case .insecureBaseURL: "The provider URL must use HTTPS."
        case .baseURLContainsCredentials: "The provider URL cannot contain credentials."
        }
    }
}

enum CustomProviderURL {
    static func validate(_ url: URL) throws {
        guard url.scheme?.lowercased() == "https" else {
            throw ProviderConfigurationError.insecureBaseURL
        }
        guard let host = url.host, !host.isEmpty else {
            throw ProviderConfigurationError.invalidBaseURL
        }
        guard url.user == nil, url.password == nil else {
            throw ProviderConfigurationError.baseURLContainsCredentials
        }
        guard url.fragment == nil, url.query == nil else {
            throw ProviderConfigurationError.invalidBaseURL
        }
    }
}

extension CustomProviderURL {
    static func sameOrigin(_ lhs: URL?, _ rhs: URL?) -> Bool {
        switch (lhs, rhs) {
        case (nil, nil):
            return true
        case let (lhs?, rhs?):
            return origin(of: lhs) == origin(of: rhs)
        default:
            return false
        }
    }

    private static func origin(of url: URL) -> String {
        let scheme = url.scheme?.lowercased() ?? ""
        let host = url.host?.lowercased() ?? ""
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }
}

enum CatalogueProvenance: Equatable, Codable, Sendable {
    case providerAPI(retrievedAt: Date)
    case verifiedDocumentation(sourceURL: URL, verifiedAt: Date)
    case userDefined
}

enum CapabilityEvidence: Equatable, Codable, Sendable {
    case verified(source: CapabilitySource)
    case unsupported(source: CapabilitySource)
    case unknown
}

enum CapabilitySource: Equatable, Codable, Sendable {
    case providerAPI
    case providerDocumentation(URL)
    case userDeclaration
}

enum ModelModality: String, CaseIterable, Codable, Sendable {
    case text
    case image
    case audio
    case video
    case file
    case tool
}

struct ModelCapabilities: Equatable, Codable, Sendable {
    let textInput: CapabilityEvidence
    let textOutput: CapabilityEvidence
    let imageInput: CapabilityEvidence
    let fileInput: CapabilityEvidence
    let toolCalling: CapabilityEvidence
    let reasoningControl: CapabilityEvidence

    static let unknown = ModelCapabilities(
        textInput: .unknown,
        textOutput: .unknown,
        imageInput: .unknown,
        fileInput: .unknown,
        toolCalling: .unknown,
        reasoningControl: .unknown
    )
}

struct ModelCatalogueEntry: Identifiable, Equatable, Codable, Sendable {
    let id: String
    let provider: ProviderID
    let displayName: String
    let contextWindowTokens: Int?
    let inputModalities: Set<ModelModality>?
    let outputModalities: Set<ModelModality>?
    let capabilities: ModelCapabilities
    let provenance: CatalogueProvenance
}

struct TextContent: Equatable, Codable, Sendable {
    let text: String
}

struct ImageContent: Equatable, Codable, Sendable {
    let mediaType: String
    let data: Data
    let altText: String?
}

struct FileContent: Equatable, Codable, Sendable {
    let filename: String
    let mediaType: String
    let data: Data
}

struct ToolResultContent: Equatable, Codable, Sendable {
    let toolCallID: String
    let text: String
    let isError: Bool
}

enum ProviderContent: Equatable, Codable, Sendable {
    case text(TextContent)
    case image(ImageContent)
    case file(FileContent)
    case toolResult(ToolResultContent)
}

struct ToolCallDelta: Equatable, Codable, Sendable {
    let index: Int
    let callIDFragment: String?
    let toolNameFragment: String?
    let argumentsFragment: String?
}

struct CompletedToolCall: Equatable, Codable, Sendable {
    let id: String
    let name: String
    let argumentsJSON: String
}

struct TokenUsage: Equatable, Codable, Sendable {
    let inputTokens: Int?
    let outputTokens: Int?
    let cachedInputTokens: Int?
    let totalTokens: Int?
}

enum ProviderFinishReason: Equatable, Codable, Sendable {
    case completed
    case length
    case toolCalls
    case contentFiltered
    case cancelled
    case provider(String)
    case unknown
}

enum ProviderStreamEvent: Equatable, Codable, Sendable {
    case textDelta(String)
    case toolCallDelta(ToolCallDelta)
    case toolCallCompleted(CompletedToolCall)
    case usage(TokenUsage)
    case completed(ProviderFinishReason)
}

enum Retryability: String, Equatable, Codable, Sendable {
    case retryable
    case notRetryable
    case unknown
}

enum ProviderErrorKind: String, Equatable, Codable, Sendable {
    case credentialUnavailable
    case authentication
    case authorisation
    case invalidRequest
    case modelUnavailable
    case rateLimited
    case timeout
    case cancelled
    case transport
    case malformedResponse
    case server
    case unknown

    var safeMessage: String {
        switch self {
        case .credentialUnavailable: "The provider credential is unavailable."
        case .authentication: "The provider rejected the credential."
        case .authorisation: "The provider denied access."
        case .invalidRequest: "The provider could not accept the request."
        case .modelUnavailable: "The requested model is unavailable."
        case .rateLimited: "The provider rate limit was reached."
        case .timeout: "The provider request timed out."
        case .cancelled: "The provider request was cancelled."
        case .transport: "The provider connection failed."
        case .malformedResponse: "The provider returned an invalid response."
        case .server: "The provider is temporarily unavailable."
        case .unknown: "The provider request failed."
        }
    }
}

struct ProviderError: Error, Equatable, Codable, LocalizedError, CustomStringConvertible, Sendable {
    let kind: ProviderErrorKind
    let retryability: Retryability
    let statusCode: Int?

    init(
        kind: ProviderErrorKind,
        retryability: Retryability,
        statusCode: Int? = nil
    ) {
        self.kind = kind
        self.retryability = retryability
        self.statusCode = statusCode
    }

    var safeMessage: String { kind.safeMessage }
    var errorDescription: String? { safeMessage }
    var description: String { safeMessage }
}

struct ProviderRequestTimeout: Equatable, Codable, Sendable {
    let duration: Duration

    init(seconds: Int) throws {
        guard (1...600).contains(seconds) else {
            throw ProviderRequestPolicyError.invalidTimeout
        }
        duration = .seconds(seconds)
    }

    private enum CodingKeys: String, CodingKey {
        case duration
    }

    init(from decoder: any Decoder) throws {
        do {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            let duration = try values.decode(Duration.self, forKey: .duration)
            guard duration >= .seconds(1), duration <= .seconds(600) else {
                throw ProviderRequestPolicyError.invalidTimeout
            }
            self.duration = duration
        } catch {
            throw ProviderRequestPolicyError.invalidTimeout
        }
    }
}

enum ProviderRequestPolicyError: Error, Equatable, LocalizedError, Sendable {
    case invalidTimeout

    var errorDescription: String? {
        "The request timeout must be between 1 and 600 seconds."
    }
}

enum ProviderCancellationReason: String, Equatable, Codable, Sendable {
    case userRequested
    case appSuspended
    case parentTaskCancelled
}

enum ConnectionTestResult: Equatable, Codable, Sendable {
    case reachable(latencyMilliseconds: Int, authenticated: Bool)
    case rejected(kind: ProviderErrorKind)

    var safeMessage: String? {
        switch self {
        case .reachable: nil
        case let .rejected(kind): kind.safeMessage
        }
    }
}
