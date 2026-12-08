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

    func testProviderErrorDiscardsUntrustedMessageDuringDecoding() throws {
        let syntheticSecret = "synthetic-provider-secret-\(UUID().uuidString)"
        let data = try JSONSerialization.data(withJSONObject: [
            "kind": "authentication", "retryability": "notRetryable", "statusCode": 401,
            "safeMessage": syntheticSecret
        ])
        let error = try JSONDecoder().decode(ProviderError.self, from: data)
        let diagnostics = [
            String(describing: error), String(reflecting: error), error.localizedDescription,
            String(decoding: try JSONEncoder().encode(error), as: UTF8.self)
        ]

        XCTAssertEqual(error.errorDescription, "The provider rejected the credential.")
        XCTAssertTrue(diagnostics.allSatisfy { !$0.contains(syntheticSecret) })
        XCTAssertEqual(error.retryability, .notRetryable)
        XCTAssertEqual(error.statusCode, 401)
    }

    func testTimeoutRejectsOutOfRangeValues() {
        XCTAssertThrowsError(try ProviderRequestTimeout(seconds: 0))
        XCTAssertThrowsError(try ProviderRequestTimeout(seconds: 601))
        XCTAssertNoThrow(try ProviderRequestTimeout(seconds: 60))
    }

    func testCancellationAndTimeoutAreDistinctErrorKinds() {
        let cancelled = ProviderError(kind: .cancelled, retryability: .notRetryable)
        let timedOut = ProviderError(kind: .timeout, retryability: .retryable)

        XCTAssertNotEqual(cancelled.kind, timedOut.kind)
        XCTAssertEqual(timedOut.retryability, .retryable)
    }

    func testImportedAccountConfigurationEnforcesValidation() throws {
        let valid = try ProviderAccountConfiguration(
            provider: .custom, displayName: " Account ", baseURL: URL(string: "https://api.example.com/v1")
        )
        XCTAssertEqual(try JSONDecoder().decode(ProviderAccountConfiguration.self, from: JSONEncoder().encode(valid)), valid)
        let syntheticSecret = "synthetic-url-secret-\(UUID().uuidString)"
        let cases: [(String, String, ProviderConfigurationError)] = [
            (" ", "https://api.example.com", .emptyDisplayName),
            ("Account", "http://api.example.com", .insecureBaseURL),
            ("Account", "https://user:password@api.example.com", .baseURLContainsCredentials),
            ("Account", "https://api.example.com?api_key=\(syntheticSecret)", .invalidBaseURL)
        ]
        for (name, url, expected) in cases {
            let data = try JSONSerialization.data(withJSONObject: ["provider": "custom", "displayName": name, "baseURL": url])
            XCTAssertThrowsError(try JSONDecoder().decode(ProviderAccountConfiguration.self, from: data)) { error in
                XCTAssertEqual(error as? ProviderConfigurationError, expected)
                XCTAssertFalse(String(reflecting: error).contains(syntheticSecret))
                XCTAssertFalse(error.localizedDescription.contains(syntheticSecret))
            }
        }
    }

    func testCustomURLRejectsQueryAndFragmentWithoutEchoingInput() throws {
        let sentinel = "synthetic-url-secret-\(UUID().uuidString)"
        for suffix in ["?api_key=\(sentinel)", "?", "#\(sentinel)"] {
            let url = try XCTUnwrap(URL(string: "https://api.example.com/v1\(suffix)"))
            XCTAssertThrowsError(try ProviderAccountConfiguration(provider: .custom, displayName: "Account", baseURL: url)) { error in
                XCTAssertEqual(error as? ProviderConfigurationError, .invalidBaseURL)
                XCTAssertFalse(error.localizedDescription.contains(sentinel))
            }
        }
    }

    func testDecodedTimeoutCannotBypassDurationBounds() throws {
        struct TimeoutPayload: Encodable { let duration: Duration }
        for seconds in [-1, 0, 601] {
            let data = try JSONEncoder().encode(TimeoutPayload(duration: .seconds(seconds)))
            XCTAssertThrowsError(try JSONDecoder().decode(ProviderRequestTimeout.self, from: data)) { error in
                XCTAssertEqual(error as? ProviderRequestPolicyError, .invalidTimeout)
            }
        }
        for seconds in [1, 60, 600] {
            let timeout = try ProviderRequestTimeout(seconds: seconds)
            XCTAssertEqual(try JSONDecoder().decode(ProviderRequestTimeout.self, from: JSONEncoder().encode(timeout)), timeout)
        }
    }

    func testUnknownModalitiesAreNotKnownEmptyModalities() throws {
        let unknown = ModelCatalogueEntry(
            id: "unknown", provider: .custom, displayName: "Unknown", contextWindowTokens: nil,
            inputModalities: nil, outputModalities: nil, capabilities: .unknown, provenance: .userDefined
        )
        let knownEmpty = ModelCatalogueEntry(
            id: "empty", provider: .custom, displayName: "Empty", contextWindowTokens: nil,
            inputModalities: [], outputModalities: [], capabilities: .unknown, provenance: .userDefined
        )
        let decoded = try JSONDecoder().decode(ModelCatalogueEntry.self, from: JSONEncoder().encode(unknown))
        XCTAssertNil(decoded.inputModalities)
        XCTAssertNil(decoded.outputModalities)
        XCTAssertEqual(knownEmpty.inputModalities, [])
        XCTAssertNotEqual(decoded.inputModalities, knownEmpty.inputModalities)
    }

    func testConnectionTestIgnoresUntrustedDiagnosticText() throws {
        let sentinel = "synthetic-connection-secret-\(UUID().uuidString)"
        let payload = try JSONSerialization.data(withJSONObject: [
            "rejected": ["kind": "authentication", "safeMessage": sentinel]
        ])
        let result = try JSONDecoder().decode(ConnectionTestResult.self, from: payload)
        let encoded = try JSONEncoder().encode(result)
        XCTAssertEqual(result.safeMessage, ProviderErrorKind.authentication.safeMessage)
        XCTAssertFalse(String(reflecting: result).contains(sentinel))
        XCTAssertFalse(String(decoding: encoded, as: UTF8.self).contains(sentinel))
    }

    func testConnectionTestResultRoundTrips() throws {
        let result = ConnectionTestResult.rejected(kind: .authorisation)

        let data = try JSONEncoder().encode(result)
        let decoded = try JSONDecoder().decode(ConnectionTestResult.self, from: data)

        XCTAssertEqual(decoded, result)
    }
}
