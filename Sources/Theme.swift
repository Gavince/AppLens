import SwiftUI
import AppKit

enum AppAppearanceMode: String, CaseIterable, Identifiable {
    case system = "system", light = "light", dark = "dark"
    var id: Self { self }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light:  return "浅色"
        case .dark:   return "深色"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

enum AppAccentTheme: String, CaseIterable, Identifiable {
    case system = "system", blue = "blue", indigo = "indigo", purple = "purple"
    case teal = "teal", green = "green", orange = "orange", pink = "pink"
    var id: Self { self }
    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .blue:   return "经典蓝"
        case .indigo: return "深空靛"
        case .purple: return "星云紫"
        case .teal:   return "湖水青"
        case .green:  return "森氧绿"
        case .orange: return "暖阳橙"
        case .pink:   return "霞光粉"
        }
    }
    var swatch: Color {
        switch self {
        case .system: return Color.accentColor
        case .blue:   return .blue
        case .indigo: return .indigo
        case .purple: return .purple
        case .teal:   return .teal
        case .green:  return .green
        case .orange: return .orange
        case .pink:   return .pink
        }
    }
    var tintColor: Color? {
        self == .system ? nil : swatch
    }
}

enum AppFontScale: String, CaseIterable, Identifiable {
    case compact = "compact", standard = "standard", large = "large", extraLarge = "extraLarge"
    var id: Self { self }
    var title: String {
        switch self {
        case .compact:    return "紧凑"
        case .standard:   return "标准"
        case .large:      return "偏大"
        case .extraLarge: return "特大"
        }
    }
    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .compact:    return .small
        case .standard:   return .medium
        case .large:      return .xLarge
        case .extraLarge: return .xxLarge
        }
    }
}

enum AppFontDesignChoice: String, CaseIterable, Identifiable {
    case standard = "default", rounded = "rounded", monospaced = "monospaced"
    var id: Self { self }
    var title: String {
        switch self {
        case .standard:   return "系统默认"
        case .rounded:    return "柔和圆体"
        case .monospaced: return "极客等宽"
        }
    }
    var design: SwiftUI.Font.Design {
        switch self {
        case .standard:   return .default
        case .rounded:    return .rounded
        case .monospaced: return .monospaced
        }
    }
}

struct AppAppearanceModifier: ViewModifier {
    @AppStorage("appAppearanceMode") private var appearanceMode = AppAppearanceMode.system.rawValue
    @AppStorage("appAccentTheme") private var accentTheme = AppAccentTheme.system.rawValue
    @AppStorage("appFontScale") private var fontScale = AppFontScale.standard.rawValue
    @AppStorage("appFontDesign") private var fontDesign = AppFontDesignChoice.standard.rawValue

    func body(content: Content) -> some View {
        let mode = AppAppearanceMode(rawValue: appearanceMode) ?? .system
        let accent = AppAccentTheme(rawValue: accentTheme) ?? .system
        let scale = AppFontScale(rawValue: fontScale) ?? .standard
        let design = AppFontDesignChoice(rawValue: fontDesign) ?? .standard
        content
            .preferredColorScheme(mode.colorScheme)
            .tint(accent.tintColor)
            .dynamicTypeSize(scale.dynamicTypeSize)
            .fontDesign(design.design)
    }
}

extension View {
    func appAppearance() -> some View {
        modifier(AppAppearanceModifier())
    }
}

/// Semantic Apple system colors — automatically adapt to Light/Dark Mode, Accent Color, and Increase Contrast.
enum T {
    static let bgBase  = Color(nsColor: .windowBackgroundColor)
    static let canvas  = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? nsColor(0x14171D)
            : nsColor(0xF4F7FB)
    })
    static let cardFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? nsColor(0x20242D)
            : nsColor(0xFFFFFF)
    })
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
    static let indigo  = Color.indigo
    static let teal    = Color.teal
    static let purple  = Color.purple
    static let red     = Color.red
    static let amber   = Color.orange
    static let green   = Color.green

    /// Unified macOS HIG typography scale (scales with Dynamic Type).
    enum Font {
        static let hero       = SwiftUI.Font.largeTitle.weight(.bold)
        static let cardTitle  = SwiftUI.Font.headline.weight(.semibold)
        static let body       = SwiftUI.Font.body
        static let bodyMedium = SwiftUI.Font.callout.weight(.medium)
        static let caption    = SwiftUI.Font.caption
        static let micro      = SwiftUI.Font.caption.weight(.medium)
    }

    /// 4pt / 8pt spacing & concentric corner radius tokens.
    enum Space {
        static let iconGap: CGFloat = 8
        static let buttonX: CGFloat = 12
        static let buttonY: CGFloat = 6
        static let page: CGFloat = 20
        static let section: CGFloat = 12
        static let card: CGFloat = 16
        static let compactCard: CGFloat = 12
    }

    enum Chart {
        static let track = Color.primary.opacity(0.08)
        static let line = StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)
        static func area(_ color: Color) -> LinearGradient {
            LinearGradient(colors: [color.opacity(0.20), color.opacity(0.01)],
                           startPoint: .top, endPoint: .bottom)
        }
    }

    enum Radius {
        static let card: CGFloat = 12
        static let control: CGFloat = 8
        static let bar: CGFloat = 4
    }
}

func nsColor(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1)
}

struct HoverContainer<Content: View>: View {
    private final class HoverState: ObservableObject {
        @Published var hovering = false
    }
    @StateObject private var state = HoverState()
    @ViewBuilder let content: (Bool) -> Content

    var body: some View {
        content(state.hovering)
            .onHover { hovering in
                if state.hovering != hovering { state.hovering = hovering }
            }
    }
}

struct LensGlass: DynamicProperty {
    @AppStorage("lensGlass") private var enabled = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var active: Bool { enabled && !reduceTransparency && contrast == .standard }
}

struct LensBackdrop: View {
    @AppStorage("appAccentTheme") private var theme = AppAccentTheme.system.rawValue
    @Environment(\.colorScheme) private var scheme
    var glass = LensGlass()
    var body: some View {
        ZStack {
            T.canvas
            if glass.active {
                let accent = (AppAccentTheme(rawValue:theme) ?? .system).swatch
                LinearGradient(colors:[accent.opacity(scheme == .dark ? 0.09 : 0.045),
                                       .clear, Color.indigo.opacity(0.035)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
            }
        }.allowsHitTesting(false)
    }
}

struct LensChrome: View {
    let fallback: Color
    var glass = LensGlass()
    var body: some View {
        if glass.active { Rectangle().fill(.regularMaterial) }
        else { fallback }
    }
}

struct SurfaceCard<Content: View>: View {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme
    var padding: CGFloat = T.Space.card
    var cornerRadius: CGFloat = T.Radius.card
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let dark = colorScheme == .dark
        let strong = contrast == .increased
        let border = strong ? Color.primary.opacity(0.48)
            : tint?.opacity(dark ? 0.36 : 0.24) ?? Color.primary.opacity(dark ? 0.14 : 0.09)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Shadow only the opaque surface, never the text or live chart.
                shape.fill(T.cardFill)
                    .shadow(color: .black.opacity(strong ? 0 : (dark ? 0.18 : 0.035)),
                            radius: 4, y: 2)
                if let tint {
                    shape.fill(tint.opacity(dark ? 0.09 : 0.04))
                }
                shape.strokeBorder(border, lineWidth: strong ? 1 : 0.75)
            }
    }
}

/// Consistent macOS card header with subtle semantic icon accent.
struct CardHeader<Trailing: View>: View {
    let icon: String
    let color: Color
    let title: String
    @ViewBuilder var trailing: Trailing

    init(_ title: String, icon: String, color: Color = T.accent, @ViewBuilder trailing: () -> Trailing) {
        self.title = title
        self.icon = icon
        self.color = color
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: T.Space.iconGap) {
            Image(systemName: icon)
                .font(T.Font.cardTitle)
                .accessibilityHidden(true)
                .foregroundStyle(color)
            Text(title)
                .font(T.Font.cardTitle)
                .foregroundStyle(T.text1)
            Spacer()
            trailing
        }
    }
}

extension CardHeader where Trailing == EmptyView {
    init(_ title: String, icon: String, color: Color = T.accent) {
        self.init(title, icon: icon, color: color) { EmptyView() }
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
    var select: ((StorageSegment) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let safeTotal = max(Double(total), 1)
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(T.Chart.track)
                HStack(spacing: 0) {
                    ForEach(segments) { seg in
                        if seg.bytes > 0 {
                            let frac = min(max(Double(seg.bytes) / safeTotal, 0), 1)
                            let segW = w * CGFloat(frac)
                            Rectangle()
                                .fill(seg.color)
                                .frame(width: segW)
                                .help(seg.label + " · " + humanSize(seg.bytes) + String(format: " · %.1f%%", frac * 100))
                                .onTapGesture { select?(seg) }
                        }
                    }
                }
                .frame(width: w, alignment: .leading)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .frame(height: 14)
    }
}

struct GhostButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    var destructive = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.Font.bodyMedium)
            .padding(.horizontal, T.Space.buttonX)
            .padding(.vertical, T.Space.buttonY)
            .foregroundStyle(destructive ? T.red : T.text1)
            .background(
                (destructive ? T.red.opacity(0.10) : T.cardFill),
                in: RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
                    .strokeBorder(destructive ? T.red.opacity(0.28) : Color.primary.opacity(contrast == .increased ? 0.55 : 0.14), lineWidth: contrast == .increased ? 1.5 : 0.75)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 1, x: 0, y: 0.5)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.colorSchemeContrast) private var contrast
    var tint: Color = T.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.Font.bodyMedium.weight(.semibold))
            .padding(.horizontal, T.Space.buttonX)
            .padding(.vertical, T.Space.buttonY)
            .foregroundStyle(.white)
            .background(tint, in: RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: contrast == .increased ? 1.5 : 0.75)
            )
            .shadow(color: tint.opacity(0.14), radius: 3, x: 0, y: 1)
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.5)
    }
}
