import AppKit
import SwiftUI

/// Kuralmark's colours: orange into rose into violet, like the icon.
enum Theme {
    static let orange = Color(red: 234 / 255, green: 88 / 255, blue: 12 / 255)
    static let rose = Color(red: 225 / 255, green: 29 / 255, blue: 72 / 255)
    static let violet = Color(red: 109 / 255, green: 40 / 255, blue: 217 / 255)
    static let brand = Color(red: 225 / 255, green: 29 / 255, blue: 72 / 255)

    static let gradient = LinearGradient(colors: [orange, rose, violet], startPoint: .leading, endPoint: .trailing)
}

/// A rounded panel used for the setup card and the editor.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08)))
    }
}
