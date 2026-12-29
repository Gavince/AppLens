import SwiftUI

extension Notification.Name {
    static let ignoreListsDidChange = Notification.Name("AppLensIgnoreListsDidChange")
}

private final class IgnoreCounts: ObservableObject {
    @Published var orphans = IgnoreStore.ignoredOrphans().count
    @Published var suggestions = IgnoreStore.ignoredSuggestions().count

    func refresh() {
        orphans = IgnoreStore.ignoredOrphans().count
        suggestions = IgnoreStore.ignoredSuggestions().count
    }
}

struct SettingsView: View {
    @AppStorage("lensGlass") private var glassEnabled = true
    @AppStorage("appAppearanceMode") private var appearanceMode = AppAppearanceMode.system.rawValue
    @AppStorage("appAccentTheme") private var accentTheme = AppAccentTheme.system.rawValue
    @AppStorage("appFontScale") private var fontScale = AppFontScale.standard.rawValue
    @AppStorage("appFontDesign") private var fontDesign = AppFontDesignChoice.standard.rawValue
    @AppStorage("tokenNotation") private var tokenNotation = TokenNotation.compact
    @AppStorage("usageSpike") private var usageSpike = false

    @AppStorage("treemapLimit") private var limit = 14
    @AppStorage("monitorInterval") private var interval = 2.5
    @AppStorage("suggestionStaleDays") private var staleDays = 90
    @AppStorage("suggestionMinMB") private var suggestionMinMB = 300
    @AppStorage("orphanMinMB") private var orphanMinMB = 20
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @AppStorage("menuIndicator") private var indicator = ""
    @AppStorage("showMenuBarStats") private var showMenuBarStats = false
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.zh.rawValue
    @AppStorage("overviewPrivacyDefault") private var privacyDefault = false
    @ObservedObject private var sync = AccountSync.shared

    @StateObject private var counts = IgnoreCounts()
    @ObservedObject private var updater = AppUpdater.shared

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("通用与外观", systemImage: "paintbrush") }
            scanTab
                .tabItem { Label("扫描与清理", systemImage: "internaldrive") }
        }
        .frame(width: 520, height: 560)
        .appAppearance()
        .onAppear {
            counts.refresh()
        }
    }

    private var generalTab: some View {
        Form {
            Section("界面外观") {
                Toggle("毛玻璃效果",isOn:$glassEnabled)
                    .help("为导航区域添加半透明材质，数据卡片保持实色。开启系统的降低透明度或增强对比度时自动使用实色。")
                Picker("外观模式", selection: $appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.title).tag(mode.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("主题强调色")
                        Spacer()
                        Text((AppAccentTheme(rawValue: accentTheme) ?? .system).title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    HStack(spacing: 10) {
                        ForEach(AppAccentTheme.allCases) { theme in
                            let selected = accentTheme == theme.rawValue
                            Button {
                                accentTheme = theme.rawValue
                            } label: {
                                ZStack {
                                    Circle()
                                        .fill(theme == .system
                                              ? AnyShapeStyle(AngularGradient(colors: [.blue, .purple, .pink, .orange, .green, .teal, .blue], center: .center))
                                              : AnyShapeStyle(theme.swatch))
                                        .frame(width: 20, height: 20)
                                    if selected {
                                        Circle()
                                            .strokeBorder(Color.primary.opacity(0.65), lineWidth: 2)
                                            .frame(width: 26, height: 26)
                                    }
                                }
                                .frame(width: 28, height: 28)
                                .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .help(theme.title)
                        }
                    }
                }
            }

            Section("字体与排版") {
                Picker("字号缩放", selection: $fontScale) {
                    ForEach(AppFontScale.allCases) { scale in
                        Text(scale.title).tag(scale.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                Picker("字体风格", selection: $fontDesign) {
                    ForEach(AppFontDesignChoice.allCases) { design in
                        Text(design.title).tag(design.rawValue)
                    }
                }
                .pickerStyle(.segmented)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("排版预览 · MacLens 本机透视")
                            .font(.headline)
                        Text("128.4 GB 可用 · 42.65M tokens · 缓存命中 93.6%")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Spacer()
                    Button("恢复默认") {
                        glassEnabled = true
                        appearanceMode = AppAppearanceMode.system.rawValue
                        accentTheme = AppAccentTheme.system.rawValue
                        fontScale = AppFontScale.standard.rawValue
                        fontDesign = AppFontDesignChoice.standard.rawValue
                    }
                    .controlSize(.small)
                    .disabled(glassEnabled && appearanceMode == AppAppearanceMode.system.rawValue
                              && accentTheme == AppAccentTheme.system.rawValue
                              && fontScale == AppFontScale.standard.rawValue
                              && fontDesign == AppFontDesignChoice.standard.rawValue)
                }
            }

            Section((AppLanguage(rawValue: appLanguage) ?? .zh).text("settings.privacy")) {
                Picker((AppLanguage(rawValue: appLanguage) ?? .zh).text("settings.language"), selection: $appLanguage) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.title).tag(language.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("默认开启 Token 隐私模式", isOn: $privacyDefault)
                Toggle("账户低额提醒", isOn: $sync.alerts)
                Toggle("自动同步已绑定账户", isOn: $sync.enabled)
                Picker("账户同步间隔", selection: $sync.minutes) {
                    ForEach([5,15,30,60], id: \.self) { Text("\($0) 分钟") }
                }
                .disabled(!sync.enabled)
            }

            Section("通用与通知") {
                Toggle("在菜单栏显示 MacLens（最小化后保留）", isOn: $showMenuBarExtra)
                Picker("菜单栏显示",selection:Binding(get:{ indicator.isEmpty ? (showMenuBarStats ? "内存与 CPU" : "仅图标") : indicator },set:{ indicator = $0 })) {
                    ForEach(["仅图标","CPU","内存","内存与 CPU","今日 Token","Codex 额度"],id:\.self) { Text($0).tag($0) }
                }
                    .disabled(!showMenuBarExtra)
                Picker("Token 数字显示", selection: $tokenNotation) {
                    ForEach(TokenNotation.allCases, id: \.self) { n in
                        Text(n.rawValue).tag(n)
                    }
                }
                .pickerStyle(.segmented)
                Toggle("单日 Token 用量突增提醒（达昨日同期 2 倍且 ≥ 1M）", isOn: $usageSpike)
            }

            Section("统计与存储说明") { ProductLimitNotes() }
            Section("关于与更新") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("MacLens v\(updater.currentVersion)").font(T.Font.bodyMedium)
                        Text(updater.status.isEmpty ? "从 GitHub Releases 检查最新版本" : updater.status)
                            .font(T.Font.caption).foregroundStyle(updater.available != nil ? T.green : T.text2)
                    }
                    Spacer()
                    if updater.checking {
                        ProgressView().controlSize(.small)
                    } else if let rel = updater.available {
                        Button("下载 v\(rel.version)") {
                            NSWorkspace.shared.open(rel.downloadURL ?? rel.pageURL)
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    } else {
                        Button("检查更新") { updater.check(userInitiated: false) }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var scanTab: some View {
        Form {
            Section("体积图") {
                Stepper(value: $limit, in: 6...24) {
                    Text("只单独显示占用最大的 \(limit) 个，其余聚合为「其他」")
                }
            }

            Section("运行状态") {
                Picker("刷新间隔", selection: $interval) {
                    Text("1 秒").tag(1.0)
                    Text("2.5 秒").tag(2.5)
                    Text("5 秒").tag(5.0)
                }
                .pickerStyle(.segmented)
            }

            Section("建议清理阈值") {
                Picker("未用天数超过", selection: $staleDays) {
                    Text("30 天").tag(30)
                    Text("60 天").tag(60)
                    Text("90 天").tag(90)
                    Text("180 天").tag(180)
                }
                Picker("最小体积超过", selection: $suggestionMinMB) {
                    Text("100 MB").tag(100)
                    Text("300 MB").tag(300)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
            }

            Section("残留扫描") {
                Picker("最小显示体积", selection: $orphanMinMB) {
                    Text("10 MB").tag(10)
                    Text("20 MB").tag(20)
                    Text("50 MB").tag(50)
                    Text("100 MB").tag(100)
                }
            }

            Section("忽略白名单") {
                HStack {
                    Text("已忽略的残留目录：\(counts.orphans) 项")
                    Spacer()
                    Button("清空") {
                        IgnoreStore.clearIgnoredOrphans()
                        counts.orphans = 0
                        NotificationCenter.default.post(name: .ignoreListsDidChange, object: nil)
                    }
                    .disabled(counts.orphans == 0)
                }
                HStack {
                    Text("已忽略的清理建议：\(counts.suggestions) 项")
                    Spacer()
                    Button("清空") {
                        IgnoreStore.clearIgnoredSuggestions()
                        counts.suggestions = 0
                        NotificationCenter.default.post(name: .ignoreListsDidChange, object: nil)
                    }
                    .disabled(counts.suggestions == 0)
                }
            }
        }
        .formStyle(.grouped)
    }
}
