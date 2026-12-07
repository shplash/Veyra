import Foundation
import SwiftData

@Model
final class Conversation {
    @Attribute(.unique) var id: UUID
    var title: String
    var projectID: UUID?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        projectID: UUID? = nil,
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.projectID = projectID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    func rename(to newTitle: String, at date: Date = .now) {
        title = newTitle
        updatedAt = date
    }
}
