import Foundation

@main
struct FeatureGuideTests {
    static func main() {
        firstRun()
        usageLoad()
        coverage()
        projectHints()
        todos()
        menuBar()
        cleanup()
        idleAndModels()
        jumps()
        uninstall()
        limits()
        language()
        accounts()
        print("Feature guide passed")
    }

    static func firstRun() {
        let suite = "FeatureGuideTests.firstRun." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        precondition(FirstRun.shouldShow(defaults: defaults))
        FirstRun.markCompleted(defaults: defaults)
        precondition(!FirstRun.shouldShow(defaults: defaults))
        precondition(FirstRun.steps == [.disk, .usage, .accounts])
        defaults.removePersistentDomain(forName: suite)
    }

    static func usageLoad() {
        precondition(UsageLoad.shouldAutoRead(hasLedger: false, scanning: false))
        precondition(!UsageLoad.shouldAutoRead(hasLedger: true, scanning: false))
        precondition(!UsageLoad.shouldAutoRead(hasLedger: false, scanning: true))
    }

    static func coverage() {
        let unread = UsageCoverage.rows(files: [:], eventsByTool: [:], includeTools: false,
                                        quotaEnabled: ["Codex": true, "Grok Build": false])
        precondition(unread.map(\.tool) == UsageTool.allCases.map(\.rawValue))
        precondition(unread.allSatisfy { $0.status == .unread })

        let rows = UsageCoverage.rows(
            files: ["Codex": 3, "Claude Code": 0, "DeepSeek Harness": 1, "Antigravity": 2, "Grok Build": 0],
            eventsByTool: ["Codex": 12, "DeepSeek Harness": 4, "Antigravity": 8],
            includeTools: true,
            quotaEnabled: ["Codex": true, "Claude Code": true, "Grok Build": true, "Antigravity": false, "DeepSeek Harness": false]
        )
        precondition(rows.first { $0.tool == "Codex" }?.status == .counted)
        precondition(rows.first { $0.tool == "Claude Code" }?.status == .quotaOnly)
        precondition(rows.first { $0.tool == "Antigravity" }?.status == .noProject)
        precondition(rows.first { $0.tool == "Grok Build" }?.status == .quotaOnly)
        precondition(rows.first { $0.tool == "DeepSeek Harness" }?.status == .counted)
        precondition(rows.first { $0.tool == "Grok Build" }?.detail.contains("桌面") == true)
        precondition(rows.first { $0.tool == "Antigravity" }?.detail.contains("项目") == true)
    }

    static func projectHints() {
        precondition(ProjectUsageHint.listSubtitle(hasLedger: false, scanning: true, monthly: nil, fallback: "Python")
                     == "正在读取本机用量…")
        precondition(ProjectUsageHint.listSubtitle(hasLedger: false, scanning: false, monthly: nil, fallback: "Python")
                     == "尚未读取本机用量")
        precondition(ProjectUsageHint.listSubtitle(hasLedger: true, scanning: false, monthly: "本月 1.2M Token", fallback: "Python")
                     == "本月 1.2M Token")
        precondition(ProjectUsageHint.listSubtitle(hasLedger: true, scanning: false, monthly: nil, fallback: "Python")
                     == "Python")
        let missing = ProjectUsageHint.missingLogs(files: ["Codex": 0, "Claude Code": 2, "Grok Build": 0])
        precondition(missing.contains("Codex"))
        precondition(missing.contains("Grok Build"))
        precondition(!missing.contains("Claude Code"))
    }

    static func todos() {
        let items = TodayTodos.items(
            fullDiskAccess: false,
            usageLoaded: false,
            diskAvailable: 8_000_000_000,
            diskTotal: 100_000_000_000,
            swapUsed: 5 * 1024 * 1024 * 1024,
            reclaimBytes: 2_000_000_000,
            quotaLow: true
        )
        precondition(items.map(\.id) == ["fda", "usage", "disk", "swap", "quota", "space"])
        precondition(items.first { $0.id == "disk" }?.page == .overview)
        precondition(items.first { $0.id == "swap" }?.page == .processes)
        precondition(items.first { $0.id == "quota" }?.page == .accounts)
        precondition(items.first { $0.id == "space" }?.page == .smartClean)
        let quiet = TodayTodos.items(fullDiskAccess: true, usageLoaded: true, diskAvailable: 40_000_000_000,
                                     diskTotal: 100_000_000_000, swapUsed: 0, reclaimBytes: 0, quotaLow: false)
        precondition(quiet.isEmpty)
    }

    static func menuBar() {
        precondition(MenuBarAction.tokenLabel(hasLedger: false, today: 0) == "点此读取")
        precondition(MenuBarAction.tokenLabel(hasLedger: true, today: 1200) == TokenNotation.compact.display(1200))
        precondition(MenuBarAction.alertPage(diskLow: true, quotaLow: false, usageLoaded: true) == .overview)
        precondition(MenuBarAction.alertPage(diskLow: false, quotaLow: true, usageLoaded: true) == .accounts)
        precondition(MenuBarAction.alertPage(diskLow: false, quotaLow: false, usageLoaded: false) == .usage)
        precondition(MenuBarAction.alertPage(diskLow: false, quotaLow: false, usageLoaded: true) == nil)
    }

    static func cleanup() {
        precondition(CleanupRoute.executionPage == .smartClean)
        precondition(CleanupRoute.batchTitle == "送到智能清理")
        precondition(CleanupRoute.shouldExecute(on: .smartClean))
        precondition(!CleanupRoute.shouldExecute(on: .orphans))
        precondition(!CleanupRoute.shouldExecute(on: .large))
        precondition(!CleanupRoute.shouldExecute(on: .cleanup))
        precondition(!CleanupRoute.shouldExecute(on: .overview))
    }

    static func idleAndModels() {
        let now = Date()
        let old = now.addingTimeInterval(-40 * 24 * 3600)
        let recent = now.addingTimeInterval(-2 * 24 * 3600)
        precondition(IdleEnvironment.isIdle(pids: [], modified: old, now: now, days: 30))
        precondition(!IdleEnvironment.isIdle(pids: [12], modified: old, now: now, days: 30))
        precondition(!IdleEnvironment.isIdle(pids: [], modified: recent, now: now, days: 30))
        precondition(IdleEnvironment.hint(idle: true) == "闲置环境 · 最近未匹配到进程")

        precondition(ModelRemovalHint.suggest(modified: old, lastLoaded: nil, referenced: false, loaded: false, now: now, days: 30))
        precondition(!ModelRemovalHint.suggest(modified: old, lastLoaded: recent, referenced: false, loaded: false, now: now, days: 30))
        precondition(!ModelRemovalHint.suggest(modified: old, lastLoaded: nil, referenced: true, loaded: false, now: now, days: 30))
        precondition(!ModelRemovalHint.suggest(modified: old, lastLoaded: nil, referenced: false, loaded: true, now: now, days: 30))
        precondition(ModelRemovalHint.hint == "可考虑移除 · 近期未加载且无项目引用")
    }

    static func jumps() {
        let project = LiveJump.destination(
            path: "/opt/fixtures/src/demo/.venv/bin/python",
            cwd: "/opt/fixtures/src/demo/app",
            projects: ["/opt/fixtures/src/demo"],
            ports: [(pid: 9, process: "python")],
            pid: 9,
            launchPrograms: []
        )
        precondition(project?.page == .projects)
        precondition(project?.query == "/opt/fixtures/src/demo")

        let service = LiveJump.destination(
            path: "/usr/local/bin/ollama",
            cwd: nil,
            projects: [],
            ports: [(pid: 44, process: "ollama")],
            pid: 44,
            launchPrograms: []
        )
        precondition(service?.page == .services)

        let launch = LiveJump.destination(
            path: "/opt/homebrew/bin/redis-server",
            cwd: nil,
            projects: [],
            ports: [],
            pid: 7,
            launchPrograms: ["/opt/homebrew/bin/redis-server"]
        )
        precondition(launch?.page == .launch)
        precondition(LiveJump.destination(path: "/bin/zsh", cwd: nil, projects: [], ports: [], pid: 1, launchPrograms: []) == nil)
    }

    static func uninstall() {
        precondition(UninstallRecheck.message(leftoverCount: 0, leftoverBytes: 0) == "卸载完成，未发现新的残留目录")
        precondition(UninstallRecheck.message(leftoverCount: 2, leftoverBytes: 40_000_000).contains("2"))
        precondition(UninstallRecheck.message(leftoverCount: 2, leftoverBytes: 40_000_000).contains("残留"))
    }

    static func limits() {
        precondition(ProductLimits.estimateNotBill.contains("账单"))
        precondition(ProductLimits.quotaVsTokens.contains("额度"))
        precondition(ProductLimits.trashNotFreed.contains("废纸篓"))
        precondition(ProductLimits.fdaIncomplete.contains("完全磁盘访问"))
    }

    static func language() {
        precondition(AppLanguage.zh.title(.mac) == "本机透视")
        precondition(AppLanguage.en.title(.mac) == "This Mac")
        precondition(AppLanguage.en.title(.usage) == "Token usage")
        precondition(AppLanguage.zh.page(.smartClean) == "智能清理")
        precondition(AppLanguage.en.page(.smartClean) == "Smart clean")
        precondition(AppLanguage.en.text("firstRun.title") == "Get MacLens ready")
        precondition(AppLanguage.zh.text("firstRun.title") == "完成首次设置")
    }

    static func accounts() {
        precondition(LocalAccountConnect.tools == ["Codex", "Claude Code", "Grok Build", "Antigravity", "DeepSeek Harness"])
        let suite = "FeatureGuideTests.accounts." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        LocalAccountConnect.markRequested(defaults: defaults)
        precondition(defaults.bool(forKey: "codexQuotaEnabled"))
        precondition(defaults.bool(forKey: "agyEnabled"))
        precondition(defaults.bool(forKey: "grokQuotaEnabled"))
        precondition(defaults.bool(forKey: "harnessAccountEnabled"))
        precondition(defaults.bool(forKey: "claudeStatusEnabled"))
        defaults.removePersistentDomain(forName: suite)
    }
}
