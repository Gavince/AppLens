import SwiftUI

extension Notification.Name {
    static let macLensNavigate = Notification.Name("MacLensNavigateToPage")
}

struct PaletteItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let tint: Color
    let badge: String
    let action: () -> Void
}

private final class PaletteModel: ObservableObject {
    @Published var query = ""
    @Published var selectedIndex = 0
}

struct CommandPaletteSheet: View {
    let items: [PaletteItem]
    let dismiss: () -> Void
    @StateObject private var model = PaletteModel()
    @FocusState private var focused: Bool

    private var matches: [PaletteItem] {
        let q = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return Array(items.prefix(16)) }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(q)
                || $0.subtitle.localizedCaseInsensitiveContains(q)
                || $0.badge.localizedCaseInsensitiveContains(q)
        }
        .prefix(20)
        .map { $0 }
    }

    var body: some View {
        let list = matches
        let safeIndex = list.indices.contains(model.selectedIndex) ? model.selectedIndex : 0
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(T.text2)
                TextField("快速跳转页面、项目、模型或端口…", text: $model.query)
                    .textFieldStyle(.plain)
                    .font(T.Font.body)
                    .focused($focused)
                    .onSubmit { run(list, at: safeIndex) }
                if !model.query.isEmpty {
                    Button { model.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(T.text3)
                    }
                    .buttonStyle(.plain)
                }
                Text("ESC")
                    .font(T.Font.micro)
                    .foregroundStyle(T.text3)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(T.layer3.opacity(0.6), in: RoundedRectangle(cornerRadius: 4))
            }
            .padding(.horizontal, 16).padding(.vertical, 13)

            Divider()

            if list.isEmpty {
                ContentUnavailableView("无匹配项", systemImage: "magnifyingglass", description: Text("试试输入页面名、项目名、模型或端口号"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(list.enumerated()), id: \.element.id) { idx, item in
                                let active = idx == safeIndex
                                Button {
                                    run(list, at: idx)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: item.icon)
                                            .font(.system(size: 13, weight: .medium))
                                            .foregroundStyle(active ? .white : item.tint)
                                            .frame(width: 22)
                                        VStack(alignment: .leading, spacing: 1.5) {
                                            Text(item.title)
                                                .font(T.Font.bodyMedium)
                                                .foregroundStyle(active ? .white : T.text1)
                                                .lineLimit(1)
                                            if !item.subtitle.isEmpty {
                                                Text(item.subtitle)
                                                    .font(T.Font.caption)
                                                    .foregroundStyle(active ? .white.opacity(0.82) : T.text2)
                                                    .lineLimit(1).truncationMode(.middle)
                                            }
                                        }
                                        Spacer()
                                        if !item.badge.isEmpty {
                                            Text(item.badge)
                                                .font(T.Font.micro)
                                                .foregroundStyle(active ? .white.opacity(0.9) : T.text3)
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background((active ? Color.white.opacity(0.18) : T.layer3.opacity(0.6)), in: RoundedRectangle(cornerRadius: 4))
                                        }
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(active ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: T.Radius.control, style: .continuous))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(item.id)
                            }
                        }
                        .padding(8)
                    }
                    .onChange(of: safeIndex) { _, next in
                        if list.indices.contains(next) {
                            withAnimation(.easeOut(duration: 0.1)) { proxy.scrollTo(list[next].id, anchor: .center) }
                        }
                    }
                }
            }

            Divider()
            HStack(spacing: 14) {
                Text("↑↓ 选择")
                Text("↩ 跳转")
                Text("Esc 关闭")
                Spacer()
                Text("共 \(list.count) 项")
            }
            .font(T.Font.micro)
            .foregroundStyle(T.text3)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(T.layer1)
        }
        .frame(width: 560, height: 420)
        .background(T.layer2)
        .onAppear { focused = true }
        .onChange(of: model.query) { _, _ in model.selectedIndex = 0 }
        .onKeyPress(.downArrow) {
            guard !list.isEmpty else { return .ignored }
            model.selectedIndex = min(list.count - 1, safeIndex + 1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard !list.isEmpty else { return .ignored }
            model.selectedIndex = max(0, safeIndex - 1)
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }

    private func run(_ list: [PaletteItem], at index: Int) {
        guard list.indices.contains(index) else { return }
        let action = list[index].action
        dismiss()
        action()
    }
}

extension ContentView {
    var paletteItems: [PaletteItem] {
        var out: [PaletteItem] = []

        // 0. High-frequency quick actions
        if !ui.overviewPrivacy {
        out.append(PaletteItem(
            id: "action:developer-recap",
            title: "生成 AI 开发者周报 / 月报卡片",
            subtitle: "汇总 5 大 AI 工具 Token、缓存省费与活跃项目，导出 2x 高清 PNG",
            icon: "sparkles.rectangle.stack",
            tint: T.indigo,
            badge: "分享卡",
            action: { ui.showRecap = true }
        ))
        }
        out.append(PaletteItem(
            id: "action:copy-profile",
            title: "复制本机硬件与环境配置报告",
            subtitle: "生成 Markdown 报告复制到剪贴板，便于粘贴给 AI 调优",
            icon: "doc.on.doc",
            tint: T.blue,
            badge: "操作",
            action: {
                let md = inv.macProfile.markdownReport(
                    hardware: inv.hardware,
                    disk: inv.disk,
                    monitor: monitor,
                    appCount: inv.apps.count,
                    intelCount: inv.intelApps.count
                )
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(md, forType: .string)
                showToast("已复制 Markdown 本机配置报告")
            }
        ))
        out.append(PaletteItem(
            id: "action:toggle-appearance",
            title: "切换浅色 / 深色外观模式",
            subtitle: "在浅色、深色与跟随系统之间快速切换",
            icon: "circle.lefthalf.filled",
            tint: T.indigo,
            badge: "外观",
            action: {
                let current = UserDefaults.standard.string(forKey: "appAppearanceMode") ?? AppAppearanceMode.system.rawValue
                let next: AppAppearanceMode = current == AppAppearanceMode.dark.rawValue ? .light : (current == AppAppearanceMode.light.rawValue ? .system : .dark)
                UserDefaults.standard.set(next.rawValue, forKey: "appAppearanceMode")
                showToast("已切换外观模式：\(next.title)")
            }
        ))
        out.append(PaletteItem(
            id: "action:check-updates",
            title: "检查 MacLens 与本机软件更新",
            subtitle: "检查 GitHub Releases 新版本及 Homebrew Cask 可更新应用",
            icon: "arrow.down.circle",
            tint: T.green,
            badge: "更新",
            action: {
                AppUpdater.shared.check(userInitiated: true)
                SoftwareUpdateChecker.shared.check()
            }
        ))
        out.append(PaletteItem(
            id: "action:smart-clean",
            title: "打开智能清理中心",
            subtitle: "集中核对开发缓存、项目构建产物与卸载残留并安全预览",
            icon: "sparkles",
            tint: T.green,
            badge: "清理",
            action: { navigate(.smartClean) }
        ))
        out.append(PaletteItem(
            id: "action:ai-tools-mcp",
            title: "盘点 AI 工具、MCP Server 与 Skills",
            subtitle: "只读检查 Codex / Claude Code / Antigravity / Cursor 配置与同名扩展",
            icon: "puzzlepiece.extension",
            tint: T.purple,
            badge: "扩展",
            action: { navigate(.aiTools) }
        ))
        out.append(PaletteItem(
            id: "action:open-trash",
            title: "打开废纸篓",
            subtitle: "查看或还原已移入废纸篓的文件",
            icon: "trash",
            tint: T.red,
            badge: "操作",
            action: { NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash")) }
        ))

        // 1. All navigation pages
        for section in LensSection.allCases {
            for page in section.pages {
                let title = page == .usage ? "用量概览" : page.rawValue
                let subtitle = section.rawValue == title ? "一级模块" : "\(section.rawValue) → \(title)"
                let shortcutIndex = LensPage.shortcuts.firstIndex(of: page)
                let badge = shortcutIndex.map { "⌘\($0)" } ?? section.rawValue
                out.append(PaletteItem(
                    id: "page:\(page.rawValue)",
                    title: title,
                    subtitle: subtitle,
                    icon: section.icon,
                    tint: T.blue,
                    badge: badge,
                    action: { navigate(page) }
                ))
            }
        }

        // 2. Detected projects
        for project in development.snapshot.index.projects.values.sorted(by: { $0.bytes > $1.bytes }).prefix(25) {
            out.append(PaletteItem(
                id: "project:\(project.id)",
                title: project.url.lastPathComponent,
                subtitle: (project.id as NSString).abbreviatingWithTildeInPath + " · " + humanSize(project.bytes),
                icon: "folder",
                tint: T.teal,
                badge: "项目",
                action: {
                    navigate(.projects)
                    workspace.selection = project.id
                    ui.query = ""
                }
            ))
        }

        // 3. Local AI models
        for m in inv.localModels.prefix(25) {
            out.append(PaletteItem(
                id: "model:\(m.id)",
                title: m.displayName,
                subtitle: "\(m.provider.rawValue) · \(humanSize(m.size))",
                icon: "brain.head.profile",
                tint: T.purple,
                badge: "模型",
                action: {
                    navigate(.models)
                    ui.modelScope = "全部"
                    ui.modelProviderFilter = nil
                    ui.selectedModelID = m.id
                    ui.query = ""
                }
            ))
        }

        // 4. Listening ports & services
        for port in inv.ports.prefix(25) {
            out.append(PaletteItem(
                id: "port:\(port.id)",
                title: ":\(port.port) · \(port.displayName)",
                subtitle: "\(port.kind.rawValue) · PID \(port.pid)",
                icon: port.kind.icon,
                tint: T.amber,
                badge: "端口",
                action: { focusPort(port) }
            ))
        }

        // 5. Installed apps
        for app in inv.apps.sorted(by: { $0.size > $1.size }).prefix(40) {
            out.append(PaletteItem(
                id: "app:\(app.id)",
                title: app.name,
                subtitle: "\(humanSize(app.size)) · \(app.bundleID)",
                icon: "app.dashed",
                tint: T.green,
                badge: "应用",
                action: {
                    navigate(.apps)
                    ui.selection = app.id
                    ui.inspectorHidden = false
                    ui.query = ""
                }
            ))
        }

        return out
    }
}
