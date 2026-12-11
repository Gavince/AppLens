import SwiftUI
import AppKit

/// Semantic Apple system colors — automatically adapt to Light/Dark Mode, Accent Color, and Increase Contrast.
enum T {
    static let bgBase  = Color(nsColor: .windowBackgroundColor)
    static let layer1  = Color(nsColor: .underPageBackgroundColor)
    static let layer2  = Color(nsColor: .controlBackgroundColor)
    static let layer3  = Color(nsColor: .unemphasizedSelectedContentBackgroundColor)

    static let border1 = Color(nsColor: .separatorColor).opacity(0.55)
    static let border2 = Color(nsColor: .separatorColor).opacity(0.85)
    static let border3 = Color(nsColor: .separatorColor)

    static let text1   = Color.primary
    static let text2   = Color.secondary
    static let text3   = Color(nsColor: .tertiaryLabelColor)

    static let accent  = Color.accentColor
    static let blue    = Color.blue
    static let teal    = Color.teal
    static let purple  = Color.purple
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

/// Clean Apple-native grouped card surface (similar to macOS System Settings / Storage cards).
struct SurfaceCard<Content: View>: View {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 12
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .fill(T.layer2)
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(0.06))
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(tint?.opacity(0.28) ?? Color.primary.opacity(0.10), lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.04), radius: 2, x: 0, y: 1)
    }
}

struct StorageSegment: Identifiable {
    let id: String
    let label: String
    let bytes: Int64
    let color: Color
}

/// macOS Storage-style horizontal segmented capacity bar.
struct SegmentedStorageBar: View {
    let total: Int64
    let segments: [StorageSegment]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let safeTotal = max(Double(total), 1)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(T.layer3.opacity(0.65))
                HStack(spacing: 1.5) {
                    ForEach(segments) { seg in
                        if seg.bytes > 0 {
                            let frac = min(max(Double(seg.bytes) / safeTotal, 0), 1)
                            let segW = max(4, w * CGFloat(frac))
                            Rectangle()
                                .fill(seg.color)
                                .frame(width: segW)
                                .help("\(seg.label)：\(humanSize(seg.bytes))")
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .frame(height: 14)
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
                    .strokeBorder(destructive ? T.red.opacity(0.28) : T.border2, lineWidth: 1)
            )
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = T.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .foregroundStyle(.white)
            .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
