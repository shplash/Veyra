import Foundation

enum AgentTaskStatus: String, CaseIterable, Codable, Sendable {
    case queued
    case running
    case waitingForApproval
    case succeeded
    case failed
    case cancelled

    var label: String {
        switch self {
        case .queued: "Queued"
        case .running: "Running"
        case .waitingForApproval: "Needs approval"
        case .succeeded: "Completed"
        case .failed: "Failed"
        case .cancelled: "Cancelled"
        }
    }
}

typealias AgentTask = VeyraSchemaV3.AgentTask
typealias Message = VeyraSchemaV3.Message
typealias Attachment = VeyraSchemaV3.Attachment
typealias ProviderAccount = VeyraSchemaV3.ProviderAccount
typealias ModelSelection = VeyraSchemaV3.ModelSelection
typealias AgentRun = VeyraSchemaV3.AgentRun
typealias AgentEvent = VeyraSchemaV3.AgentEvent
typealias ToolInvocation = VeyraSchemaV3.ToolInvocation
typealias ApprovalRecord = VeyraSchemaV3.ApprovalRecord
typealias CredentialCleanup = VeyraSchemaV3.CredentialCleanup
