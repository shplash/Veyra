import Foundation

/// Provider calls that are not chat: connection test and model listing.
@MainActor
protocol ProviderModelDiscovering: AnyObject {
    func discoverModels(accountID: UUID) async throws -> [String]
    func testConnection(accountID: UUID) async throws -> ConnectionTestResult
}
