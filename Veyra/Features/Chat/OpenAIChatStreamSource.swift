import Foundation

@MainActor
final class OpenAIChatStreamSource: ChatStreamSource {
    private let makeRepository: @MainActor () -> any ProviderAccountRepository
    private let credentials: any ProviderCredentialReading
    private let session: URLSession
    private let timeout: ProviderRequestTimeout

    init(
        makeRepository: @escaping @MainActor () -> any ProviderAccountRepository,
        credentials: any ProviderCredentialReading,
        session: URLSession = URLSession(configuration: .ephemeral),
        timeoutSeconds: Int = 120
    ) throws {
        self.makeRepository = makeRepository
        self.credentials = credentials
        self.session = session
        self.timeout = try ProviderRequestTimeout(seconds: timeoutSeconds)
    }

    func accounts() throws -> [ChatAccountChoice] {
        try makeRepository().allProviderAccounts().map { record in
            ChatAccountChoice(id: record.id, displayName: record.displayName, problem: Self.problem(for: record))
        }
    }

    func stream(
        accountID: UUID,
        request: ChatCompletionRequest
    ) throws -> AsyncThrowingStream<ProviderStreamEvent, Error> {
        guard let record = try makeRepository().providerAccount(id: accountID) else {
            throw ChatError.accountUnavailable
        }
        if let problem = Self.problem(for: record) {
            throw problem
        }
        guard let reference = record.credentialReference, let baseURL = record.baseURL else {
            throw ChatError.accountUnavailable
        }
        let adapter = try OpenAICompatibleAdapter(
            baseURL: baseURL,
            credentialReference: CredentialReference(rawValue: reference),
            credentials: credentials,
            session: session,
            timeout: timeout
        )
        return adapter.streamChat(request)
    }

    private static func problem(for record: ProviderAccountRecord) -> ChatError? {
        guard let reference = record.credentialReference, UUID(uuidString: reference) != nil else {
            return .missingCredential
        }
        return record.baseURL == nil ? .missingBaseURL : nil
    }
}
