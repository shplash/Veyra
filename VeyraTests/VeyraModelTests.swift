import XCTest
@testable import Veyra

final class VeyraModelTests: XCTestCase {
    func testProjectTouchUpdatesTimestamp() {
        let initialDate = Date(timeIntervalSince1970: 100)
        let updatedDate = Date(timeIntervalSince1970: 200)
        let project = VeyraProject(name: "Research", createdAt: initialDate, updatedAt: initialDate)

        project.touch(at: updatedDate)

        XCTAssertEqual(project.updatedAt, updatedDate)
    }

    func testConversationRenameUpdatesTitleAndTimestamp() {
        let initialDate = Date(timeIntervalSince1970: 100)
        let updatedDate = Date(timeIntervalSince1970: 200)
        let conversation = Conversation(title: "Draft", createdAt: initialDate, updatedAt: initialDate)

        conversation.rename(to: "Planning", at: updatedDate)

        XCTAssertEqual(conversation.title, "Planning")
        XCTAssertEqual(conversation.updatedAt, updatedDate)
    }

    func testTaskStatusRoundTripsThroughPersistentRawValue() {
        let task = AgentTask(title: "Check provider", status: .queued)

        task.status = .waitingForApproval

        XCTAssertEqual(task.statusRawValue, AgentTaskStatus.waitingForApproval.rawValue)
        XCTAssertEqual(task.status, .waitingForApproval)
    }
}
