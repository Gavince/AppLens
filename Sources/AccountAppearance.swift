import SwiftUI

enum AccountIdentity {
    case codex, antigravity, grok, claude, deepseek, gemini

    static func vendor(_ vendor: VendorAccount) -> Self {
        switch vendor {
        case .openAI: return .codex
        case .claude: return .claude
        case .deepseek: return .deepseek
        case .grok: return .grok
        case .gemini: return .gemini
        }
    }

    var color: Color {
        switch self {
        case .codex: return Color(nsColor: nsColor(0x2563DB))
        case .antigravity: return Color(nsColor: nsColor(0x7941C9))
        case .grok: return Color(nsColor: nsColor(0x44506A))
        case .claude: return Color(nsColor: nsColor(0xAF4B68))
        case .deepseek: return Color(nsColor: nsColor(0x007C79))
        case .gemini: return Color(nsColor: nsColor(0x096EAE))
        }
    }

    var symbol: String {
        switch self {
        case .codex: return "terminal.fill"
        case .antigravity: return "paperplane.fill"
        case .grok: return "bolt.fill"
        case .claude: return "sun.max.fill"
        case .deepseek: return "water.waves"
        case .gemini: return "sparkles"
        }
    }

    private var application: (name:String, id:String) {
        switch self {
        case .codex: return ("Codex", "com.openai.codex")
        case .antigravity: return ("Antigravity", "com.google.antigravity")
        case .claude: return ("Claude", "com.anthropic.claudefordesktop")
        case .deepseek: return ("DeepSeek Harness", "com.deepseek.dsh")
        case .gemini: return ("Gemini", "com.google.GeminiMacOS")
        case .grok: return ("Grok Build", "com.todesktop.230313mzl4w4u92")
        }
    }

    private static let icons: [AccountIdentity:NSImage] = {
        var result = [AccountIdentity:NSImage]()
        let workspace = NSWorkspace.shared
        let fm = FileManager.default
        for identity in [AccountIdentity.codex, .antigravity, .claude, .deepseek, .gemini, .grok] {
            let app = identity.application
            let filename = app.name + ".app"
            let candidates = fm.urls(for:.applicationDirectory,in:[.localDomainMask,.userDomainMask])
                .map { $0.appendingPathComponent(filename) }
            let url = candidates.first { fm.fileExists(atPath:$0.path) }
                ?? workspace.urlForApplication(withBundleIdentifier:app.id)
            guard let url, identity != .grok || url.lastPathComponent == filename else { continue }
            result[identity] = workspace.icon(forFile:url.path)
        }
        return result
    }()

    @ViewBuilder func icon(size:CGFloat = 34) -> some View {
        if let image = Self.icons[self] {
            Image(nsImage:image).renderingMode(.original).resizable().interpolation(.high)
                .scaledToFit().frame(width:size*1.16,height:size*1.16)
                .frame(width:size,height:size)
        } else {
            Image(systemName:symbol)
                .font(.system(size:size*0.47,weight:.semibold))
                .foregroundStyle(.white)
                .frame(width:size,height:size)
                .background(color.gradient,in:RoundedRectangle(cornerRadius:size*0.26))
        }
    }

    func heading(_ name: String, detail: String? = nil) -> some View {
        HStack(spacing: 10) {
            icon().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary)
                if let detail, !detail.isEmpty {
                    Text(detail).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).help(detail)
                }
            }
        }
    }
}

struct AccountPanel<Content: View>: View {
    let identity: AccountIdentity
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .controlSize(.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14).padding(.leading, 4)
            .background {
                T.layer2
                LinearGradient(colors: [identity.color.opacity(0.095), identity.color.opacity(0.018)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)

            }
            .overlay(alignment: .leading) { Rectangle().fill(identity.color).frame(width: 4) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(identity.color.opacity(0.34)) }
    }
}

struct LocalAccountLabels: PreferenceKey {
    static var defaultValue: [AccountIdentity:String] { [:] }
    static func reduce(value: inout [AccountIdentity:String], nextValue: () -> [AccountIdentity:String]) {
        value.merge(nextValue()) { _, new in new }
    }
}

struct AccountChoice: Identifiable {
    let id: String
    let identity: AccountIdentity?
    let name: String
    let detail: String
}

struct AccountBrowser<Content: View>: View {
    let choices: [AccountChoice]
    @Binding var selection: String
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.width < 830
            let layout = compact ? AnyLayout(VStackLayout(spacing:12)) : AnyLayout(HStackLayout(alignment:.top,spacing:16))
            layout {
                if compact {
                    Picker("当前账户", selection:$selection) {
                        ForEach(choices) { item in
                            HStack {
                                if let identity = item.identity { identity.icon(size:16) }
                                Text(item.name + " · " + item.detail)
                            }.tag(item.id)
                        }
                    }.frame(maxWidth:.infinity)
                } else {
                    ScrollView {
                        VStack(spacing:6) {
                            ForEach(choices) { item in
                                let selected = item.id == selection
                                let color = item.identity?.color ?? Color.accentColor
                                Button { selection = item.id } label: {
                                    HStack(spacing:4) {
                                        if let identity = item.identity {
                                            identity.heading(item.name, detail:item.detail)
                                        } else {
                                            Label(item.name,systemImage:"plus.circle.fill").foregroundStyle(Color.accentColor)
                                        }
                                        Spacer(minLength:0)
                                        if selected { Image(systemName:"checkmark.circle.fill").foregroundStyle(color) }
                                    }
                                    .padding(10).frame(maxWidth:.infinity,alignment:.leading)
                                    .background(color.opacity(selected ? 0.16 : 0.035),in:RoundedRectangle(cornerRadius:10))
                                    .overlay { RoundedRectangle(cornerRadius:10).strokeBorder(selected ? color : T.border1,lineWidth:selected ? 1.5 : 1) }
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
                            }
                        }.padding(.trailing,5)
                    }.frame(width:234)
                }
                ScrollView {
                    content.padding(.trailing,8).padding(.bottom,10)
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }
        }
    }
}
