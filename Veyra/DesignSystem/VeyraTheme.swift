import SwiftUI

enum VeyraTheme {
    enum Spacing {
        static let xSmall: CGFloat = 4
        static let small: CGFloat = 8
        static let medium: CGFloat = 12
        static let large: CGFloat = 16
        static let xLarge: CGFloat = 24
        static let section: CGFloat = 32
    }

    enum Radius {
        static let small: CGFloat = 10
        static let medium: CGFloat = 16
    }

    static let tint = Color.indigo
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
}

struct VeyraCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(VeyraTheme.Spacing.large)
            .background(VeyraTheme.cardBackground, in: RoundedRectangle(cornerRadius: VeyraTheme.Radius.medium))
    }
}
