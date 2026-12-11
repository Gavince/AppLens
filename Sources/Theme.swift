import SwiftUI
import AppKit

/// Semantic system colors — they follow the user's appearance, contrast and accent settings.
enum T {
    static let bgBase  = Color(nsColor: .windowBackgroundColor)
    static let layer1  = Color(nsColor: .underPageBackgroundColor)
    static let layer2  = Color(nsColor: .controlBackgroundColor)
    static let layer3  = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)

    static let border1 = Color(nsColor: .separatorColor).opacity(0.65)
    static let border2 = Color(nsColor: .separatorColor)
    static let border3 = Color(nsColor: .separatorColor)

    static let text1   = Color.primary
    static let text2   = Color.secondary
    static let text3   = Color(nsColor: .tertiaryLabelColor)

    static let accent  = Color.accentColor
    static let red     = Color.red
    static let amber   = Color.orange
    static let green   = Color.green
}

func nsColor(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
}

// DSH-style surfaces, now built on system materials
struct Card<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(T.border1, lineWidth: 1)
            )
    }
}

struct GhostButtonStyle: ButtonStyle {
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(destructive ? T.red : T.text1)
            .background(
                (destructive ? T.red.opacity(0.10) : T.layer2),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(destructive ? T.red.opacity(0.30) : T.border2, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(Color(nsColor: .windowBackgroundColor))
            .background(T.text1, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}
