import AppKit
import SwiftUI

/// Kuralmark's colours: teal into blue into violet, like the icon.
enum Theme {
    static let teal = Color(red: 15 / 255, green: 118 / 255, blue: 110 / 255)
    static let blue = Color(red: 37 / 255, green: 99 / 255, blue: 235 / 255)
    static let violet = Color(red: 124 / 255, green: 58 / 255, blue: 237 / 255)
    static let brand = Color(red: 13 / 255, green: 148 / 255, blue: 136 / 255)

    static let gradient = LinearGradient(colors: [teal, blue, violet], startPoint: .leading, endPoint: .trailing)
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
