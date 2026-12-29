import Foundation

enum FirstRun {
    static let completedKey = "firstRunCompleted"
    enum Step: String, CaseIterable {
        case disk, usage, accounts
    }
    static var steps: [Step] { Step.allCases }

    static func shouldShow(defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: completedKey)
    }

    static func markCompleted(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: completedKey)
    }
}

enum UsageLoad {
    static func shouldAutoRead(hasLedger: Bool, scanning: Bool) -> Bool {
        !hasLedger && !scanning
    }
}

enum UsageCoverage {
    enum Status: String {
        case unread, counted, quotaOnly, noProject, missingLogs
    }

    struct Row: Equatable {
        let tool: String
        let status: Status
        let detail: String
    }

    static func rows(files: [String: Int], eventsByTool: [String: Int], includeTools: Bool,
                     quotaEnabled: [String: Bool]) -> [Row] {
        UsageTool.allCases.map { tool in
            let name = tool.rawValue
            if !includeTools {
                return Row(tool: name, status: .unread, detail: "尚未读取本机记录")
            }
            let events = eventsByTool[name, default: 0]
            let fileCount = files[name, default: 0]
            let quota = quotaEnabled[name] == true
            if tool == .antigravity && events > 0 {
                return Row(tool: name, status: .noProject, detail: "已统计，记录缺少工作目录，无法按项目归属")
            }
            if events > 0 {
                return Row(tool: name, status: .counted, detail: "已统计 \(events) 条记录")
            }
            if tool == .grok {
                let quotaText = quota ? "仅有订阅额度" : "可在账户管理查看订阅额度"
                return Row(tool: name, status: quota ? .quotaOnly : .missingLogs,
                           detail: "未找到 Grok CLI 或桌面 Token 日志。\(quotaText)")
            }
            if quota {
                return Row(tool: name, status: .quotaOnly, detail: "仅有额度，尚未读到用量日志")
            }
            if fileCount == 0 {
                return Row(tool: name, status: .missingLogs, detail: "未找到本机日志")
            }
            return Row(tool: name, status: .missingLogs, detail: "日志已扫描，当前没有匹配记录")
        }
    }
}

enum ProjectUsageHint {
    static func listSubtitle(hasLedger: Bool, scanning: Bool, monthly: String?, fallback: String) -> String {
        if let monthly { return monthly }
        if scanning && !hasLedger { return "正在读取本机用量…" }
        if !hasLedger { return "尚未读取本机用量" }
        return fallback
    }

    static func missingLogs(files: [String: Int]) -> String {
        let missing = UsageTool.allCases.map(\.rawValue).filter { files[$0, default: 0] == 0 }
        if missing.isEmpty { return "已读取本机日志，当前项目没有匹配记录" }
        return "缺少日志：" + missing.joined(separator: "、")
    }
}

struct TodayTodo: Equatable {
    let id: String
    let title: String
    let detail: String
    let page: LensPage
}

enum TodayTodos {
    static func items(fullDiskAccess: Bool, usageLoaded: Bool, diskAvailable: Int64, diskTotal: Int64,
                      swapUsed: Int64, reclaimBytes: Int64, quotaLow: Bool) -> [TodayTodo] {
        var list: [TodayTodo] = []
        if !fullDiskAccess {
            list.append(TodayTodo(id: "fda", title: "开启完全磁盘访问",
                                  detail: ProductLimits.fdaIncomplete, page: .mac))
        }
        if !usageLoaded {
            list.append(TodayTodo(id: "usage", title: "读取本机用量",
                                  detail: "读取后可查看 Token、项目成本和菜单栏今日用量", page: .usage))
        }
        if diskTotal > 0 && Double(diskAvailable) / Double(diskTotal) < 0.18 {
            list.append(TodayTodo(id: "disk", title: "磁盘可用空间偏低",
                                  detail: "可用 " + humanSize(diskAvailable), page: .overview))
        }
        if swapUsed > 4 * 1024 * 1024 * 1024 {
            list.append(TodayTodo(id: "swap", title: "Swap 占用偏高",
                                  detail: "已占用 " + humanSize(swapUsed), page: .processes))
        }
        if quotaLow {
            list.append(TodayTodo(id: "quota", title: "订阅额度偏低",
                                  detail: ProductLimits.quotaVsTokens, page: .accounts))
        }
        if reclaimBytes >= 1_000_000_000 {
            list.append(TodayTodo(id: "space", title: "发现可审阅空间",
                                  detail: humanSize(reclaimBytes) + " · " + ProductLimits.trashNotFreed, page: .smartClean))
        }
        return list
    }
}

enum MenuBarAction {
    static func tokenLabel(hasLedger: Bool, today: Int) -> String {
        hasLedger ? TokenNotation.compact.display(today) : "点此读取"
    }

    static func alertPage(diskLow: Bool, quotaLow: Bool, usageLoaded: Bool) -> LensPage? {
        if diskLow { return .overview }
        if quotaLow { return .accounts }
        if !usageLoaded { return .usage }
        return nil
    }
}

enum CleanupRoute {
    static let executionPage = LensPage.smartClean
    static let batchTitle = "送到智能清理"

    static func shouldExecute(on page: LensPage) -> Bool {
        page == executionPage
    }
}

enum IdleEnvironment {
    static func isIdle(pids: [Int32], modified: Date?, now: Date, days: Int) -> Bool {
        guard pids.isEmpty, let modified else { return false }
        return now.timeIntervalSince(modified) >= Double(days) * 24 * 3600
    }

    static func hint(idle: Bool) -> String? {
        idle ? "闲置环境 · 最近未匹配到进程" : nil
    }
}

enum ModelRemovalHint {
    static let hint = "可考虑移除 · 近期未加载且无项目引用"

    static func suggest(modified: Date?, lastLoaded: Date?, referenced: Bool, loaded: Bool, now: Date, days: Int) -> Bool {
        guard !referenced, !loaded else { return false }
        let seen = lastLoaded ?? modified
        guard let seen else { return false }
        return now.timeIntervalSince(seen) >= Double(days) * 24 * 3600
    }
}

enum LiveJump {
    struct Destination: Equatable {
        let page: LensPage
        let query: String
    }

    static func destination(path: String, cwd: String?, projects: [String],
                            ports: [(pid: Int32, process: String)], pid: Int32,
                            launchPrograms: [String]) -> Destination? {
        if let cwd {
            if let project = projects.filter({ cwd == $0 || cwd.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) {
                return Destination(page: .projects, query: project)
            }
        }
        if let project = projects.filter({ path == $0 || path.hasPrefix($0 + "/") }).max(by: { $0.count < $1.count }) {
            return Destination(page: .projects, query: project)
        }
        if ports.contains(where: { $0.pid == pid }) {
            return Destination(page: .services, query: String(pid))
        }
        if launchPrograms.contains(where: { path == $0 || path.hasPrefix($0) || $0.hasPrefix(path) }) {
            return Destination(page: .launch, query: URL(fileURLWithPath: path).lastPathComponent)
        }
        return nil
    }
}

enum UninstallRecheck {
    static func message(leftoverCount: Int, leftoverBytes: Int64) -> String {
        if leftoverCount == 0 { return "卸载完成，未发现新的残留目录" }
        return "卸载完成，发现 \(leftoverCount) 项残留 · \(humanSize(leftoverBytes))，请到卸载残留核对"
    }
}

enum ProductLimits {
    static let estimateNotBill = "估算成本按公开单价计算，不等于实际账单或订阅费。"
    static let quotaVsTokens = "订阅额度来自账号查询，Token 统计来自本机日志，两者来源不同。"
    static let trashNotFreed = "移入废纸篓后空间不会立刻回来，清空废纸篓后才释放。"
    static let fdaIncomplete = "未开启完全磁盘访问时，部分容器体积会不完整。"
}

enum LocalAccountConnect {
    static let tools = ["Codex", "Claude Code", "Grok Build", "Antigravity", "DeepSeek Harness"]

    static func markRequested(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: "codexQuotaEnabled")
        defaults.set(true, forKey: "agyEnabled")
        defaults.set(true, forKey: "grokQuotaEnabled")
        defaults.set(true, forKey: "harnessAccountEnabled")
        defaults.set(true, forKey: "claudeStatusEnabled")
    }

    @MainActor static func connectAll() {
        markRequested()
        QuotaState.shared.enabled = true
        QuotaState.shared.refresh()
        AntigravityState.shared.enabled = true
        AntigravityState.shared.refresh()
        GrokState.shared.enabled = true
        GrokState.shared.refresh(false)
        HarnessAccountState.shared.enabled = true
        HarnessAccountState.shared.refresh()
    }
}

enum AppLanguage: String, CaseIterable, Identifiable {
    case zh, en
    var id: String { rawValue }
    var title: String { self == .zh ? "简体中文" : "English" }

    static var current: AppLanguage {
        AppLanguage(rawValue: UserDefaults.standard.string(forKey: "appLanguage") ?? "zh") ?? .zh
    }

    func title(_ section: LensSection) -> String {
        switch (self, section) {
        case (.zh, _): return section.rawValue
        case (.en, .mac): return "This Mac"
        case (.en, .live): return "Activity"
        case (.en, .storage): return "Storage"
        case (.en, .software): return "Software"
        case (.en, .environment): return "Development"
        case (.en, .projects): return "Projects"
        case (.en, .models): return "Models"
        case (.en, .usage): return "Token usage"
        }
    }

    func page(_ page: LensPage) -> String {
        if self == .zh { return page == .usage ? "用量概览" : page.rawValue }
        switch page {
        case .mac: return "This Mac"
        case .processes: return "System & processes"
        case .services: return "Services & ports"
        case .usage: return "Usage overview"
        case .tools: return "Developer tools"
        case .modelUsage: return "Model analysis"
        case .accounts: return "Accounts"
        case .folders: return "Folders"
        case .storageDev: return "Development & AI"
        case .duplicates: return "Duplicates"
        case .smartClean: return "Smart clean"
        case .overview: return "Space overview"
        case .map: return "App size map"
        case .large: return "Large files"
        case .all: return "All"
        case .apps: return "Installed"
        case .downloads: return "Installers"
        case .launch: return "Launch items"
        case .orphans: return "Leftovers"
        case .environment: return "Environments"
        case .aiTools: return "AI tools & extensions"
        case .projects: return "Projects"
        case .assets: return "AI assets"
        case .cleanup: return "Project cleanup"
        case .models: return "Models"
        }
    }

    func text(_ key: String) -> String {
        let table = self == .en ? Self.english : Self.chinese
        return table[key] ?? Self.chinese[key] ?? key
    }

    private static let chinese: [String: String] = [
        "firstRun.title": "完成首次设置",
        "firstRun.disk": "授权磁盘访问",
        "firstRun.usage": "读取本机用量",
        "firstRun.accounts": "接入常用工具账号",
        "firstRun.skip": "稍后设置",
        "firstRun.done": "开始使用",
        "settings.language": "界面语言",
        "settings.privacy": "通知、同步与隐私",
        "cleanup.banner": "发现结果可在本页核对，预览和还原请到智能清理。",
        "menu.read": "点此读取",
        "coverage.title": "用量覆盖",
        "todos.title": "今日待办",
        "accounts.connectAll": "一次接入本机已登录账号"
    ]

    private static let english: [String: String] = [
        "firstRun.title": "Get MacLens ready",
        "firstRun.disk": "Allow disk access",
        "firstRun.usage": "Read local usage",
        "firstRun.accounts": "Connect local tool accounts",
        "firstRun.skip": "Set up later",
        "firstRun.done": "Start using MacLens",
        "settings.language": "Language",
        "settings.privacy": "Notifications, sync, and privacy",
        "cleanup.banner": "Review findings here. Preview and restore from Smart clean.",
        "menu.read": "Click to read",
        "coverage.title": "Usage coverage",
        "todos.title": "Today",
        "accounts.connectAll": "Connect signed-in local accounts"
    ]
}
