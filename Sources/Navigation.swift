import SwiftUI

enum LensSection: String, CaseIterable, Identifiable {
    case mac = "本机透视", live = "运行状态", storage = "存储空间", software = "软件管理"
    case environment = "开发环境", projects = "开发项目", models = "模型管理", usage = "Token 管理"
    var id: Self { self }
    var icon: String {
        switch self {
        case .mac: return "laptopcomputer"
        case .live: return "waveform.path.ecg"
        case .storage: return "internaldrive"
        case .software: return "square.grid.2x2"
        case .environment: return "terminal"
        case .projects: return "folder"
        case .models: return "brain.head.profile"
        case .usage: return "chart.bar"
        }
    }
    var pages: [LensPage] {
        switch self {
        case .mac: return [.mac]
        case .live: return [.processes,.services]
        case .usage: return [.usage,.tools,.modelUsage,.accounts]
        case .storage: return [.overview,.smartClean,.folders,.map,.storageDev,.large,.duplicates]
        case .software: return [.all,.apps,.downloads,.launch,.orphans]
        case .environment: return [.environment,.aiTools]
        case .projects: return [.projects,.assets,.cleanup]
        case .models: return [.models]
        }
    }
}

enum LensPage: String, CaseIterable, Identifiable {
    case mac = "本机透视", processes = "系统与进程", services = "服务与端口", usage = "Token 管理"
    case tools = "开发工具", modelUsage = "模型分析", accounts = "账户管理"
    case folders = "目录透视", storageDev = "开发与 AI", duplicates = "重复文件", smartClean = "智能清理"
    case overview = "空间概览", map = "应用体积图", large = "大文件"
    case all = "全部", apps = "已安装", downloads = "安装文件", launch = "启动项", orphans = "卸载残留"
    case environment = "开发环境", aiTools = "AI 工具与扩展", projects = "项目透视", assets = "AI 资产", cleanup = "项目瘦身", models = "模型管理"
    var id: Self { self }
    var mode: ViewMode {
        switch self {
        case .mac: return .macInfo
        case .processes: return .live
        case .services: return .ports
        case .usage,.tools,.modelUsage,.accounts: return .usage
        case .folders: return .folders
        case .storageDev: return .storageDev
        case .duplicates: return .duplicates
        case .smartClean: return .smartClean
        case .overview: return .overview
        case .map: return .map
        case .large: return .largeFiles
        case .all,.apps,.downloads: return .list
        case .launch: return .launch
        case .orphans: return .orphans
        case .environment: return .development
        case .aiTools: return .aiTools
        case .projects,.assets: return .workspace
        case .cleanup: return .projects
        case .models: return .models
        }
    }
    static let shortcuts: [LensPage] = [.processes,.mac,.overview,.map,.all,.orphans,.large,.cleanup,.models,.launch]
}

extension ContentView {
    var currentPage: LensPage {
        if ui.viewMode == .usage { return ui.usagePage }
        if ui.viewMode == .workspace { return workspace.assets ? .assets : .projects }
        if ui.viewMode == .list {
            switch ui.softwareFilter {
            case .apps: return .apps
            case .downloads: return .downloads
            case .all: return .all
            }
        }
        return LensPage.allCases.first { $0.mode == ui.viewMode } ?? .mac
    }
    var currentSection: LensSection {
        LensSection.allCases.first { $0.pages.contains(currentPage) } ?? .mac
    }

    func showInstalledApps() {
        ui.softwareFilter = .apps
        ui.viewMode = .list
    }

    func navigate(_ page: LensPage) {
        if currentSection == .storage && page != currentPage { ui.query = "" }
        if page.mode != .usage || ui.viewMode != .usage { ui.usageProject = nil }
        ui.usagePage = page.mode == .usage ? page : .usage
        if page.mode == .list {
            ui.softwareFilter = page == .apps ? .apps : page == .downloads ? .downloads : .all
        }
        if page.mode == .workspace { workspace.assets = page == .assets }
        if page == .overview || page == .mac || !currentSection.pages.contains(page) { ui.query = "" }
        ui.viewMode = page.mode
    }

    var sidebarContent: some View {
        List(selection: Binding<LensSection?>(
            get: { currentSection },
            set: { if let section = $0, section != currentSection { navigate(section.pages[0]) } }
        )) {
            Section("我的 Mac") { sidebarRows([.mac,.live,.storage,.software]) }
            Section("开发与 AI") { sidebarRows([.environment,.projects,.models,.usage]) }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                Button {
                    ui.showCommandPalette = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(T.text2)
                        Text("快速跳转")
                            .font(T.Font.bodyMedium)
                            .foregroundStyle(T.text2)
                        Spacer()
                        Text("⌘K")
                            .font(T.Font.micro)
                            .foregroundStyle(T.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut("k", modifiers: .command)
                .help("快速跳转页面、项目、模型、应用或端口 (⌘K)")

                Divider().opacity(0.5)

                SettingsLink {
                    HStack(spacing: 8) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(T.text2)
                        Text("设置")
                            .font(T.Font.body)
                            .foregroundStyle(T.text1)
                        Spacer()
                        Text("⌘,")
                            .font(T.Font.micro)
                            .foregroundStyle(T.text3)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("打开应用设置 (⌘,)")
            }
        }
    }

    var navigationShortcuts: some View {
            ZStack {
                ForEach(LensPage.shortcuts.indices, id: \.self) { i in
                    Button("") { navigate(LensPage.shortcuts[i]) }
                        .keyboardShortcut(KeyEquivalent(Character(String(i))), modifiers: .command)
                }
            }.opacity(0).frame(width: 0, height: 0).accessibilityHidden(true)
    }

    private func sidebarRows(_ sections: [LensSection]) -> some View {
        ForEach(sections) { section in
            Label(section.rawValue, systemImage: section.icon)
                .tag(section)
        }
    }

    @ViewBuilder var pageNavigation: some View {
        let section = currentSection
        if section.pages.count > 1 {
            let binding = Binding(get: { currentPage }, set: navigate)
            if section.pages.count > 4 {
                ViewThatFits(in: .horizontal) {
                    Picker(section.rawValue, selection: binding) {
                        ForEach(section.pages) { page in Text(page == .usage ? "用量概览" : page.rawValue).tag(page) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .fixedSize()
                    Picker(section.rawValue, selection: binding) {
                        ForEach(section.pages) { page in Text(page == .usage ? "用量概览" : page.rawValue).tag(page) }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .fixedSize()
                }
            } else {
                Picker(section.rawValue, selection: binding) {
                    ForEach(section.pages) { page in Text(page == .usage ? "用量概览" : page.rawValue).tag(page) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .fixedSize()
            }
        }
    }
}
