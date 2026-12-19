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
            ? nsColor(0x16171A)
            : nsColor(0xF4F5F7)
    })
    static let cardFill = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? nsColor(0x212328)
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

    /// Unified 5-level macOS HIG typography scale (scales with Dynamic Type).
    enum Font {
        static let hero       = SwiftUI.Font.largeTitle.weight(.bold)
        static let cardTitle  = SwiftUI.Font.headline
        static let body       = SwiftUI.Font.body
        static let bodyMedium = SwiftUI.Font.callout.weight(.medium)
        static let caption    = SwiftUI.Font.caption
        static let micro      = SwiftUI.Font.caption2.weight(.medium)
    }

    /// 4pt / 8pt spacing & concentric corner radius tokens.
    enum Space {
        static let page: CGFloat = 20
        static let section: CGFloat = 12
        static let card: CGFloat = 16
        static let compactCard: CGFloat = 12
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
    private var glass = LensGlass()
    var body: some View {
        ZStack {
            T.canvas
            if glass.active {
                let accent = (AppAccentTheme(rawValue:theme) ?? .system).swatch
                LinearGradient(colors:[accent.opacity(scheme == .dark ? 0.19 : 0.13),
                                       .clear, Color.indigo.opacity(0.09)],
                               startPoint:.topLeading,endPoint:.bottomTrailing)
            }
        }.allowsHitTesting(false)
    }
}

struct LensChrome: View {
    let fallback: Color
    private var glass = LensGlass()
    var body: some View {
        if glass.active { Rectangle().fill(.regularMaterial) }
        else { fallback }
    }
}

struct SurfaceCard<Content: View>: View {
    private var glass = LensGlass()
    @Environment(\.colorScheme) private var colorScheme
    var padding: CGFloat = T.Space.card
    var cornerRadius: CGFloat = T.Radius.card
    var tint: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        let strokeColor: Color = {
            if let tint { return tint.opacity(colorScheme == .dark ? 0.34 : 0.24) }
            return colorScheme == .dark ? Color.white.opacity(0.085) : Color.black.opacity(0.065)
        }()
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    let shape = RoundedRectangle(cornerRadius:cornerRadius,style:.continuous)
                    if glass.active {
                        // Cards share the window backdrop. Avoid a live blur layer per row.
                        shape.fill(T.cardFill.opacity(colorScheme == .dark ? 0.76 : 0.72))
                        shape.strokeBorder(LinearGradient(colors:[.white.opacity(colorScheme == .dark ? 0.2 : 0.85),.clear],
                                                         startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1)
                    } else {
                        shape.fill(T.cardFill)
                    }
                    if let tint {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .fill(tint.opacity(colorScheme == .dark ? 0.10 : 0.055))
                    }
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(strokeColor, lineWidth: 0.5)
            )
            .shadow(color: colorScheme == .dark ? Color.black.opacity(0.28) : Color.black.opacity(0.045),
                    radius: colorScheme == .dark ? 4 : 6, x: 0, y: colorScheme == .dark ? 2 : 2)
            .shadow(color: colorScheme == .dark ? .clear : Color.black.opacity(0.025),
                    radius: 1, x: 0, y: 0.5)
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
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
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
                    .fill(T.layer3.opacity(0.65))
                HStack(spacing: 1.5) {
                    ForEach(segments) { seg in
                        if seg.bytes > 0 {
                            let frac = min(max(Double(seg.bytes) / safeTotal, 0), 1)
                            let segW = max(4, w * CGFloat(frac))
                            Rectangle()
                                .fill(seg.color)
                                .frame(width: segW)
                                .help(seg.label + " · " + humanSize(seg.bytes) + String(format: " · %.1f%%", frac * 100))
                                .onTapGesture { select?(seg) }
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
            .font(T.Font.bodyMedium)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(destructive ? T.red : T.text1)
            .background(
                (destructive ? T.red.opacity(0.10) : T.cardFill),
                in: RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
                    .strokeBorder(destructive ? T.red.opacity(0.28) : Color.primary.opacity(0.12), lineWidth: 0.5)
            )
            .shadow(color: Color.black.opacity(0.03), radius: 1, x: 0, y: 0.5)
            .opacity(configuration.isPressed ? 0.72 : 1)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = T.accent
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(T.Font.bodyMedium.weight(.semibold))
            .padding(.horizontal, 13)
            .padding(.vertical, 6)
            .foregroundStyle(.white)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            )
            .shadow(color: tint.opacity(0.24), radius: 3, x: 0, y: 1)
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
