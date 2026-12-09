import Foundation

/// Pure helpers for the conversation list, kept separate so they can be tested without a view.
enum ConversationFilter {
    static let maxTitleLength = 120

    static func cleanTitle(_ raw: String) -> String? {
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !collapsed.isEmpty else { return nil }
        return String(collapsed.prefix(maxTitleLength))
    }

    static func apply(_ query: String, to conversations: [Conversation]) -> [Conversation] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return conversations }
        return conversations.filter { matches($0.title, needle) }
    }

    static func matches(_ title: String, _ needle: String) -> Bool {
        title.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
