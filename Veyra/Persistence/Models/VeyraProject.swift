import Foundation
import SwiftData

@Model
final class VeyraProject {
    @Attribute(.unique) var id: UUID
    var name: String
    var projectDescription: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        name: String,
        projectDescription: String = "",
        createdAt: Date = .now,
        updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.projectDescription = projectDescription
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    func touch(at date: Date = .now) {
        updatedAt = date
    }
}
