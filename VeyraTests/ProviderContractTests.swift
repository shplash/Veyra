import XCTest
@testable import Veyra

final class ProviderContractTests: XCTestCase {
    func testProviderIdentifiersNormaliseCaseAndWhitespace() {
        XCTAssertEqual(ProviderID(rawValue: "  OpenAI "), .openAI)
        XCTAssertEqual(ProviderID(rawValue: "openai").rawValue, "openai")
    }

    func testAccountConfigurationRejectsEmptyDisplayName() {
        XCTAssertThrowsError(try ProviderAccountConfiguration(provider: .openAI, displayName: "   ")) { error in
            XCTAssertEqual(error as? ProviderConfigurationError, .emptyDisplayName)
        }
    }

    func testCustomURLMustBeHTTPS() throws {
        let insecure = try XCTUnwrap(URL(string: "http://api.example.com/v1"))

        XCTAssertThrowsError(try CustomProviderURL.validate(insecure)) { error in
            XCTAssertEqual(error as? ProviderConfigurationError, .insecureBaseURL)
        }
    }

    func testCustomURLRejectsEmbeddedCredentials() throws {
        let withCredentials = try XCTUnwrap(URL(string: "https://user:pass@api.example.com/v1"))

        XCTAssertThrowsError(try CustomProviderURL.validate(withCredentials)) { error in
            XCTAssertEqual(error as? ProviderConfigurationError, .baseURLContainsCredentials)
        }
    }

    func testCustomURLRequiresHost() throws {
        let hostless = try XCTUnwrap(URL(string: "https:///v1"))

        XCTAssertThrowsError(try CustomProviderURL.validate(hostless)) { error in
            XCTAssertEqual(error as? ProviderConfigurationError, .invalidBaseURL)
        }
    }

    func testCustomURLAcceptsValidHTTPSEndpoint() throws {
        let valid = try XCTUnwrap(URL(string: "https://api.example.com/v1"))

        XCTAssertNoThrow(try CustomProviderURL.validate(valid))
    }

    func testUnknownCapabilitiesSurviveCodableRoundTrip() throws {
        let entry = ModelCatalogueEntry(
            id: "example-model",
            provider: .custom,
            displayName: "Example",
            contextWindowTokens: nil,
            inputModalities: [.text],
            outputModalities: [.text],
            capabilities: .unknown,
            provenance: .userDefined
        )

        let data = try JSONEncoder().encode(entry)
        let decoded = try JSONDecoder().decode(ModelCatalogueEntry.self, from: data)

        XCTAssertEqual(decoded, entry)
        XCTAssertEqual(decoded.capabilities.toolCalling, .unknown)
        XCTAssertNil(decoded.contextWindowTokens)
    }

    func testVerifiedCapabilityKeepsItsSource() throws {
        let source = try XCTUnwrap(URL(string: "https://docs.example.com/models"))
        let evidence = CapabilityEvidence.verified(source: .providerDocumentation(source))

        let data = try JSONEncoder().encode(evidence)
        let decoded = try JSONDecoder().decode(CapabilityEvidence.self, from: data)

        XCTAssertEqual(decoded, evidence)
    }

    func testCatalogueProvenanceRoundTrips() throws {
        let retrievedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let provenance = CatalogueProvenance.providerAPI(retrievedAt: retrievedAt)

        let data = try JSONEncoder().encode(provenance)
        let decoded = try JSONDecoder().decode(CatalogueProvenance.self, from: data)

        XCTAssertEqual(decoded, provenance)
    }

    func testStreamEventsRoundTripThroughCodable() throws {
        let events: [ProviderStreamEvent] = [
            .textDelta("Hel"),
            .toolCallDelta(ToolCallDelta(index: 0, callIDFragment: "call_1", toolNameFragment: "clock", argumentsFragment: "{")),
            .toolCallCompleted(CompletedToolCall(id: "call_1", name: "clock", argumentsJSON: "{}")),
            .usage(TokenUsage(inputTokens: 10, outputTokens: 5, cachedInputTokens: nil, totalTokens: 15)),
            .completed(.toolCalls)
        ]

        let data = try JSONEncoder().encode(events)
        let decoded = try JSONDecoder().decode([ProviderStreamEvent].self, from: data)

        XCTAssertEqual(decoded, events)
    }

    func testProviderErrorDescriptionUsesOnlySafeMessage() {
        let syntheticSecret = "sk-test-\(UUID().uuidString)"
        let error = ProviderError(
            kind: .authentication,
            retryability: .notRetryable,
            statusCode: 401,
            safeMessage: "The provider rejected the credential."
        )

        XCTAssertEqual(error.errorDescription, "The provider rejected the credential.")
        XCTAssertFalse(String(describing: error).contains(syntheticSecret))
        XCTAssertEqual(error.retryability, .notRetryable)
    }

    func testTimeoutRejectsOutOfRangeValues() {
        XCTAssertThrowsError(try ProviderRequestTimeout(seconds: 0))
        XCTAssertThrowsError(try ProviderRequestTimeout(seconds: 601))
        XCTAssertNoThrow(try ProviderRequestTimeout(seconds: 60))
    }

    func testCancellationAndTimeoutAreDistinctErrorKinds() {
        let cancelled = ProviderError(kind: .cancelled, retryability: .notRetryable, safeMessage: "Cancelled.")
        let timedOut = ProviderError(kind: .timeout, retryability: .retryable, safeMessage: "Timed out.")

        XCTAssertNotEqual(cancelled.kind, timedOut.kind)
        XCTAssertEqual(timedOut.retryability, .retryable)
    }

    func testConnectionTestResultRoundTrips() throws {
        let result = ConnectionTestResult.rejected(kind: .authorisation, safeMessage: "Forbidden.")

        let data = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(ConnectionTestResult.self, from: data)

        XCTAssertEqual(decoded, result)
    }
}
