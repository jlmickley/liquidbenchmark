import SwiftUI

struct Theme {
    static let primary = Color(red: 0.45, green: 0.32, blue: 0.95) // Vibrant Violet
    static let primaryLight = Color(red: 0.60, green: 0.50, blue: 0.98)
    static let secondary = Color(red: 0.08, green: 0.60, blue: 0.92) // Cyber Blue
    static let secondaryLight = Color(red: 0.25, green: 0.70, blue: 0.98)
    static let background = Color(red: 0.07, green: 0.08, blue: 0.12) // Slate Dark
    static let cardBackground = Color(red: 0.13, green: 0.14, blue: 0.20) // Slate Light
    static let cardBorder = Color(red: 0.20, green: 0.21, blue: 0.30)
    static let textMain = Color(red: 0.95, green: 0.96, blue: 0.98)
    static let textSecondary = Color(red: 0.65, green: 0.68, blue: 0.75)
    
    // Status colors
    static let success = Color(red: 0.15, green: 0.68, blue: 0.38)
    static let failure = Color(red: 0.82, green: 0.20, blue: 0.20)
    static let warning = Color(red: 0.95, green: 0.60, blue: 0.10)
    
    static let primaryGradient = LinearGradient(
        gradient: Gradient(colors: [primary, secondary]),
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

struct GlassCard<Content: View>: View {
    var content: Content
    var padding: CGFloat = 16
    
    init(padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.content = content()
        self.padding = padding
    }
    
    var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Theme.cardBackground.opacity(0.7))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.cardBorder.opacity(0.5), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.15), radius: 10, x: 0, y: 5)
    }
}
