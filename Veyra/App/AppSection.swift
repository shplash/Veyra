import SwiftUI

enum AppSection: Hashable {
    case home
    case chat
    case projects
    case activity
    case settings

    var title: String {
        switch self {
        case .home: "Home"
        case .chat: "Chat"
        case .projects: "Projects"
        case .activity: "Activity"
        case .settings: "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "house"
        case .chat: "bubble.left.and.bubble.right"
        case .projects: "square.stack.3d.up"
        case .activity: "waveform.path.ecg"
        case .settings: "gearshape"
        }
    }
}
