import Foundation
import AppKit
import CoreServices

enum LargeFileKind: String, CaseIterable, Identifiable {
    case installer = "安装包"
    case aiModel = "AI 模型"
    case video = "视频录屏"
    case archive = "压缩归档"
    case other = "其他大文件"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .installer: return "shippingbox.fill"
        case .aiModel:   return "brain.head.profile"
        case .video:     return "film.fill"
        case .archive:   return "doc.zipper"
        case .other:     return "doc.fill"
        }
    }

    var tint: UInt32 {
        switch self {
        case .installer: return 0x2563EB
        case .aiModel:   return 0x9333EA
        case .video:     return 0xEA580C
        case .archive:   return 0x0D9488
        case .other:     return 0x6B7280
        }
    }

    var tip: String {
        switch self {
        case .installer: return "应用安装完成后通常不再需要保留 .dmg / .pkg 安装包，可放心移到废纸篓。"
        case .aiModel:   return "本地 AI 模型权重文件体积通常很大，确认近期不再使用该模型后再清理。"
        case .video:     return "视频或屏幕录制文件占用较高，建议先预览确认是否需要备份。"
        case .archive:   return "压缩包若已解压使用，通常可以安全清理。"
        case .other:     return "请先在访达中确认文件用途后再决定是否移入废纸篓。"
        }
    }

    static func classify(ext: String) -> LargeFileKind {
        switch ext.lowercased() {
        case "dmg", "pkg", "iso", "xip", "mpkg":
            return .installer
        case "gguf", "safetensors", "pt", "pth", "onnx", "ckpt", "mlmodel", "mlpackage":
            return .aiModel
        case "mov", "mp4", "mkv", "avi", "webm", "m4v":
            return .video
        case "zip", "tar", "gz", "tgz", "7z", "rar", "xz", "bz2":
            return .archive
        default:
            return .other
        }
    }
}

struct LargeFileItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let modified: Date?
    let kind: LargeFileKind
    var checked: Bool = false
    var name: String { url.lastPathComponent }
    var folder: String { url.deletingLastPathComponent().lastPathComponent }
}

struct PortItem: Identifiable, Hashable {
    var id: String { "\(pid)-\(port)-\(bindAddress)" }
    let port: Int
    let pid: Int32
    let processName: String
    let user: String
    let bindAddress: String
    let isLocalOnly: Bool

    var serviceHint: String? {
        switch port {
        case 80, 8080, 8000, 8008: return "HTTP 服务"
        case 443, 8443:            return "HTTPS 服务"
        case 3000, 3001:           return "Web / Next.js"
        case 4200:                 return "Angular"
        case 5173, 5174:           return "Vite Dev"
        case 5000, 5001:           return "Flask / API"
        case 3306, 33060:          return "MySQL"
        case 5432:                 return "PostgreSQL"
        case 6379:                 return "Redis"
        case 7860:                 return "Gradio"
        case 8501:                 return "Streamlit"
        case 8888, 8889:           return "Jupyter"
        case 9000, 9090:           return "Dev / Metrics"
        case 11434:                return "Ollama"
        case 27017:                return "MongoDB"
        default:                   return nil
        }
    }

    var isWebLike: Bool {
        [80, 443, 3000, 3001, 4200, 5000, 5001, 5173, 5174, 7860, 8000, 8008, 8080, 8443, 8501, 8888, 8889, 11434].contains(port)
    }
}

struct BreakdownTile: Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let url: URL
    let size: Int64
    let kind: BreakdownKind
    let leftoverID: String?
}

enum BreakdownKind: Hashable {
    case appBundle
    case data
    case cache
    case internalDir
}

struct DirChildPreview: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let isDir: Bool
    let size: Int64
}

struct DevCacheItem: Identifiable, Hashable {
    var id: String { url.path }
    let name: String
    let url: URL
    let size: Int64
    let note: String
    let safeToTrash: Bool
}

// MARK: - Models

enum AppArch: String, Codable, Hashable {
    case appleSilicon = "Apple Silicon"
    case intel = "Intel"
    case universal = "Universal"
    case unknown = "未知"
}

enum InstallSource: String, Codable, Hashable {
    case appStore = "App Store"
    case homebrew = "Homebrew"
    case manual = "手动安装"
}

struct Leftover: Identifiable, Hashable, Codable {
    let id: String
    let url: URL
    var size: Int64
    var restricted: Bool = false
    var checked: Bool = true
    var name: String { url.lastPathComponent }
    var parent: String { url.deletingLastPathComponent().lastPathComponent }

    var isCache: Bool {
        let p = parent
        return p == "Caches" || p == "Logs" || p == "Saved Application State"
            || p == "HTTPStorages" || p == "WebKit"
    }
}

struct AppInfo: Identifiable, Hashable, Codable {
    var id: String { path.path }
    let name: String
    let path: URL
    let bundleID: String
    let version: String
    var size: Int64
    var lastUsed: Date?
    var isSystem: Bool
    var arch: AppArch = .unknown
    var source: InstallSource = .manual
    var brewCask: String? = nil
    var leftovers: [Leftover] = []

    var leftoverSize: Int64 { leftovers.reduce(0) { $0 + $1.size } }
    var cacheLeftovers: [Leftover] { leftovers.filter { $0.isCache && !$0.restricted && $0.size > 0 } }
    var cacheSize: Int64 { cacheLeftovers.reduce(0) { $0 + $1.size } }
    var dataLeftoverSize: Int64 { max(0, leftoverSize - cacheSize) }
}

enum LeftoverKind: String, CaseIterable, Identifiable {
    case app = "应用残留"
    case dev = "开发工具"
    case shared = "共享厂商"
    case unknown = "未分类"

    var id: String { rawValue }

    var explanation: String {
        switch self {
        case .app:
            return "大概率属于已卸载的第三方软件残留，通常可以放心移到废纸篓。"
        case .dev:
            return "属于开发工具或包管理器的缓存/环境目录，清理后下次使用时会自动重新下载或生成。"
        case .shared:
            return "属于大型厂商的共享目录，可能仍被该厂商的其他软件使用，清理前请先确认。"
        case .unknown:
            return "未能自动匹配到已安装应用，建议先在访达中打开确认内容后再决定是否清理。"
        }
    }

    var tint: UInt32 {
        switch self {
        case .app: return 0xD93A3A
        case .dev: return 0x2AA79A
        case .shared: return 0xE8A317
        case .unknown: return 0x8B9096
        }
    }
}

struct OrphanItem: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let size: Int64
    let kind: LeftoverKind
    var checked: Bool = false
    var name: String { url.lastPathComponent }
    var parent: String { url.deletingLastPathComponent().lastPathComponent }
}

enum LaunchScope: String {
    case userAgent = "用户代理"
    case globalAgent = "全局代理"
    case daemon = "系统守护"
}

struct LaunchItem: Identifiable, Hashable {
    var id: String { plist.path }
    let label: String
    let plist: URL
    let program: String
    let arguments: [String]
    let programExists: Bool
    let scope: LaunchScope
    let runAtLoad: Bool
    let keepAlive: Bool
    let startInterval: Int?
    var disabled: Bool
    var pid: Int32
    var cpu: Double
    var rss: Int64
    var canToggle: Bool { scope == .userAgent }
    var running: Bool { pid > 0 }
}

enum UsageBucket: Int, CaseIterable, Identifiable {
    case recent, week, month, old, never
    var id: Int { rawValue }
}

func bucket(for date: Date?) -> UsageBucket {
    guard let d = date else { return .never }
    let days = Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0
    if days <= 7 { return .recent }
    if days <= 30 { return .week }
    if days <= 60 { return .month }
    return .old
}

// MARK: - Inventory

final class Inventory: ObservableObject {
    @Published var apps: [AppInfo] = []
    @Published var scanning = false
    @Published var status: String = "准备中"
    @Published var progress: Double = 0
    @Published var fullDiskAccess = true
    @Published var orphans: [OrphanItem] = []
    @Published var scanningOrphans = false
    @Published var orphanStatus = ""
    @Published var launchItems: [LaunchItem] = []
    @Published var scanningLaunch = false
    @Published var scannedApps = 0
    @Published var totalApps = 0
    @Published var leftoverDone = 0
    @Published var elapsed: TimeInterval = 0
    @Published var ignoredOrphans: Set<String> = IgnoreStore.ignoredOrphans()
    @Published var ignoredSuggestions: Set<String> = IgnoreStore.ignoredSuggestions()
    @Published var disk: DiskSpace = DiskSpace.current()
    @Published var devCaches: [DevCacheItem] = []
    @Published var scanningDevCaches = false
    @Published var cleanupRecords: [CleanupRecord] = CleanupHistoryStore.loadRecords()
    @Published var totalReclaimedBytes: Int64 = CleanupHistoryStore.totalReclaimedBytes()
    @Published var macProfile: MacProfile = MacProfile.empty()
    @Published var loadingMacProfile = false
    @Published var largeFiles: [LargeFileItem] = []
    @Published var scanningLargeFiles = false
    @Published var ports: [PortItem] = []
    @Published var scanningPorts = false
    @Published var sizeBaseline: SizeBaseline? = SizeBaselineStore.load()

    var growingApps: [AppGrowthItem] {
        guard let base = sizeBaseline else { return [] }
        return apps.compactMap { app -> AppGrowthItem? in
            guard let prev = base.appTotals[app.id] else { return nil }
            let delta = (app.size + app.leftoverSize) - prev
            guard delta >= 50 * 1024 * 1024 else { return nil }
            return AppGrowthItem(app: app, deltaBytes: delta)
        }
        .sorted { $0.deltaBytes > $1.deltaBytes }
    }

    func resetSizeBaseline() {
        guard !apps.isEmpty else { return }
        SizeBaselineStore.save(apps: apps)
        var map: [String: Int64] = [:]
        for a in apps { map[a.id] = a.size + a.leftoverSize }
        sizeBaseline = SizeBaseline(date: Date(), appTotals: map)
    }

    func scanLargeFiles(minBytes: Int64 = 100 * 1024 * 1024) {
        guard !scanningLargeFiles else { return }
        scanningLargeFiles = true
        let home = NSHomeDirectory()
        let roots = ["Downloads", "Desktop", "Movies", "Documents"].map {
            URL(fileURLWithPath: home + "/" + $0)
        }
        let skipDirNames: Set<String> = ["node_modules", ".git", ".venv", "venv", "DerivedData", "Pods", ".Trash"]
        DispatchQueue.global(qos: .utility).async {
            var found: [LargeFileItem] = []
            let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .contentModificationDateKey]
            for root in roots where FileManager.default.fileExists(atPath: root.path) {
                guard let e = FileManager.default.enumerator(
                    at: root,
                    includingPropertiesForKeys: keys,
                    options: [.skipsHiddenFiles, .skipsPackageDescendants],
                    errorHandler: { _, _ in true }
                ) else { continue }
                for case let url as URL in e {
                    guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
                    if v.isDirectory == true {
                        if skipDirNames.contains(url.lastPathComponent) { e.skipDescendants() }
                        continue
                    }
                    guard v.isRegularFile == true else { continue }
                    let sz = Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
                    guard sz >= minBytes else { continue }
                    let kind = LargeFileKind.classify(ext: url.pathExtension)
                    found.append(LargeFileItem(url: url, size: sz, modified: v.contentModificationDate, kind: kind))
                }
            }
            found.sort { $0.size > $1.size }
            DispatchQueue.main.async {
                self.largeFiles = found
                self.scanningLargeFiles = false
            }
        }
    }

    func scanPorts() {
        guard !scanningPorts else { return }
        scanningPorts = true
        DispatchQueue.global(qos: .userInitiated).async {
            let out = Inventory.run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN"])
            var seen = Set<String>()
            var items: [PortItem] = []
            for line in out.split(separator: "\n").dropFirst() {
                let parts = line.split(separator: " ", omittingEmptySubsequences: true)
                guard parts.count >= 9, let pid = Int32(parts[1]) else { continue }
                let proc = String(parts[0]).replacingOccurrences(of: "\\x20", with: " ")
                let user = String(parts[2])
                // Find the address:port token (usually second-to-last before "(LISTEN)")
                let nameToken = parts.dropLast().last.map(String.init) ?? String(parts[8])
                guard let colonIdx = nameToken.lastIndex(of: ":") else { continue }
                let portStr = String(nameToken[nameToken.index(after: colonIdx)...])
                guard let port = Int(portStr) else { continue }
                let addr = String(nameToken[..<colonIdx])
                let localOnly = addr == "127.0.0.1" || addr == "[::1]" || addr == "localhost"
                let key = "\(pid)-\(port)-\(addr)"
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                items.append(PortItem(port: port, pid: pid, processName: proc,
                                      user: user, bindAddress: addr, isLocalOnly: localOnly))
            }
            items.sort {
                if $0.port != $1.port { return $0.port < $1.port }
                return $0.pid < $1.pid
            }
            DispatchQueue.main.async {
                self.ports = items
                self.scanningPorts = false
            }
        }
    }

    func loadMacProfile() {
        guard !loadingMacProfile else { return }
        loadingMacProfile = true
        DispatchQueue.global(qos: .userInitiated).async {
            let profile = MacProfile.collect()
            DispatchQueue.main.async {
                self.macProfile = profile
                self.loadingMacProfile = false
            }
        }
    }

    var totalCacheSize: Int64 { apps.reduce(0) { $0 + $1.cacheSize } }
    var allCacheURLs: [URL] { apps.flatMap { $0.cacheLeftovers.map { $0.url } } }
    var totalDevCacheSize: Int64 { devCaches.filter { $0.safeToTrash }.reduce(0) { $0 + $1.size } }
    var intelApps: [AppInfo] { apps.filter { $0.arch == .intel } }

    func recordCleanup(title: String, itemCount: Int, bytes: Int64) {
        CleanupHistoryStore.record(title: title, itemCount: itemCount, bytes: bytes)
        cleanupRecords = CleanupHistoryStore.loadRecords()
        totalReclaimedBytes = CleanupHistoryStore.totalReclaimedBytes()
        disk = DiskSpace.current()
    }

    func clearCleanupHistory() {
        CleanupHistoryStore.clear()
        cleanupRecords = []
    }

    func scanDevCaches() {
        guard !scanningDevCaches else { return }
        scanningDevCaches = true
        let home = NSHomeDirectory()
        let targets: [(String, String, String, Bool)] = [
            ("Xcode 构建缓存 (DerivedData)", home + "/Library/Developer/Xcode/DerivedData", "编译中间产物，删除后下次构建自动重建，可放心清理。", true),
            ("iOS 真机调试符号", home + "/Library/Developer/Xcode/iOS DeviceSupport", "旧版本 iOS 调试符号，删除后连接真机时会按需重新提取。", true),
            ("Xcode 模拟器缓存", home + "/Library/Developer/CoreSimulator/Caches", "模拟器运行镜像缓存，删除不影响已安装的模拟器数据。", true),
            ("Homebrew 下载缓存", home + "/Library/Caches/Homebrew", "已下载的安装包归档，删除不影响已安装的软件。", true),
            ("CocoaPods 缓存", home + "/Library/Caches/CocoaPods", "依赖包下载缓存，可放心清理。", true),
            ("SwiftPM 缓存", home + "/Library/Caches/org.swift.swiftpm", "Swift Package Manager 缓存，下次拉取自动恢复。", true),
            ("npm 缓存", home + "/.npm/_cacache", "Node.js npm 包下载缓存，删除后安装依赖会重新拉取。", true),
            ("pnpm 仓库缓存", home + "/Library/pnpm/store", "pnpm 全局内容寻址缓存，清理后需重新安装项目依赖。", true),
            ("pip 缓存", home + "/Library/Caches/pip", "Python pip 安装包缓存，可放心清理。", true),
            ("uv 缓存", home + "/Library/Caches/uv", "Python uv 工具包缓存，删除后按需重新下载。", true),
            ("HuggingFace 模型缓存", home + "/.cache/huggingface", "本地缓存的 AI 模型权重，体积通常较大；删除后需重新下载。", true),
            ("Docker 虚拟磁盘", home + "/Library/Containers/com.docker.docker/Data/vms", "包含容器镜像与数据卷，建议在 Docker Desktop 内使用 prune 清理。", false)
        ]
        DispatchQueue.global(qos: .utility).async {
            let existing = targets.filter { FileManager.default.fileExists(atPath: $0.1) }
            let lock = NSLock()
            var found: [DevCacheItem] = []
            let group = DispatchGroup()
            let sem = DispatchSemaphore(value: 4)
            for (name, path, note, safe) in existing {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    sem.wait()
                    let url = URL(fileURLWithPath: path)
                    let sz = Inventory.directorySize(url)
                    sem.signal()
                    if sz >= 20 * 1024 * 1024 {
                        lock.lock()
                        found.append(DevCacheItem(name: name, url: url, size: sz, note: note, safeToTrash: safe))
                        lock.unlock()
                    }
                    group.leave()
                }
            }
            group.wait()
            found.sort { $0.size > $1.size }
            DispatchQueue.main.async {
                self.devCaches = found
                self.scanningDevCaches = false
            }
        }
    }

    private var ticker: Timer?
    private static let sizeLock = NSLock()
    private static var sizeCache: [String: Int64] = [:]

    static let libraryDirs = ["Application Support", "Caches", "Containers", "Group Containers",
                              "Preferences", "Saved Application State", "Application Scripts",
                              "HTTPStorages", "WebKit", "Logs"]

    private static var snapshotURL: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches")
        return base.appendingPathComponent("com.gavince.applens/inventory.json")
    }

    init() {
        loadSnapshot()
        fullDiskAccess = Inventory.hasFullDiskAccess()
    }

    func loadSnapshot() {
        guard let data = try? Data(contentsOf: Inventory.snapshotURL),
              let cached = try? JSONDecoder().decode([AppInfo].self, from: data) else { return }
        let existing = cached.filter { FileManager.default.fileExists(atPath: $0.path.path) }
        if !existing.isEmpty {
            apps = existing.sorted { $0.size > $1.size }
            status = "已加载缓存"
        }
    }

    private func saveSnapshot(_ apps: [AppInfo]) {
        let url = Inventory.snapshotURL
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(apps) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func recheckFullDiskAccess() {
        fullDiskAccess = Inventory.hasFullDiskAccess()
        if fullDiskAccess { scan() }
    }

    func ignoreOrphan(_ item: OrphanItem) {
        IgnoreStore.addIgnoredOrphan(item.url.path)
        ignoredOrphans.insert(item.url.path)
        orphans.removeAll { $0.url.path == item.url.path }
    }

    func ignoreSuggestion(_ app: AppInfo) {
        IgnoreStore.addIgnoredSuggestion(app.id)
        ignoredSuggestions.insert(app.id)
    }

    func reloadIgnoreLists() {
        ignoredOrphans = IgnoreStore.ignoredOrphans()
        ignoredSuggestions = IgnoreStore.ignoredSuggestions()
    }

    func launchItems(for app: AppInfo) -> [LaunchItem] {
        let pathPrefix = app.path.path
        let bidNorm = Inventory.normalizeName(app.bundleID)
        return launchItems.filter { item in
            if !item.program.isEmpty && item.program.contains(pathPrefix) { return true }
            if bidNorm.count >= 6 {
                let labelNorm = Inventory.normalizeName(item.label)
                if labelNorm.contains(bidNorm) { return true }
            }
            return false
        }
    }

    func linkedApp(for item: LaunchItem) -> AppInfo? {
        if !item.program.isEmpty, let match = apps.first(where: { item.program.contains($0.path.path) }) {
            return match
        }
        let labelNorm = Inventory.normalizeName(item.label)
        return apps.first { app in
            let bidNorm = Inventory.normalizeName(app.bundleID)
            return bidNorm.count >= 6 && labelNorm.contains(bidNorm)
        }
    }

    static func roots() -> [URL] {
        let dirs = ["/Applications", NSHomeDirectory() + "/Applications"]
        return dirs.filter { FileManager.default.fileExists(atPath: $0) }
                   .map { URL(fileURLWithPath: $0) }
    }

    func scan() {
        guard !scanning else { return }
        scanning = true
        progress = 0
        scannedApps = 0
        leftoverDone = 0
        elapsed = 0
        status = "定位 App…"
        startTicker()
        Inventory.resetSizeCache()

        let fda = Inventory.hasFullDiskAccess()
        fullDiskAccess = fda
        disk = DiskSpace.current()

        DispatchQueue.global(qos: .userInitiated).async {
            let casks = Inventory.homebrewCaskIndex()
            var paths: [URL] = []
            for root in Inventory.roots() {
                let items = (try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                paths.append(contentsOf: items.filter { $0.pathExtension == "app" })
            }
            paths.sort { $0.lastPathComponent < $1.lastPathComponent }
            let total = paths.count
            DispatchQueue.main.async { self.totalApps = total }

            // Stage 1: Parallel app bundle scanning (6 workers) with throttled UI updates
            let s1Lock = NSLock()
            var found: [AppInfo] = []
            found.reserveCapacity(total)
            var doneCount = 0
            var lastPush = Date.distantPast
            let s1Group = DispatchGroup()
            let s1Sem = DispatchSemaphore(value: 6)

            for url in paths {
                s1Group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    s1Sem.wait()
                    var info = Inventory.readBundle(url, caskIndex: casks)
                    info.size = Inventory.directorySize(url)
                    s1Sem.signal()

                    s1Lock.lock()
                    found.append(info)
                    doneCount += 1
                    let now = Date()
                    let shouldPush = doneCount == total || now.timeIntervalSince(lastPush) >= 0.16
                    var snapshot: [AppInfo]? = nil
                    let curDone = doneCount
                    let name = info.name
                    if shouldPush {
                        lastPush = now
                        snapshot = found.sorted { $0.size > $1.size }
                    }
                    s1Lock.unlock()

                    if let snap = snapshot {
                        DispatchQueue.main.async {
                            self.apps = snap
                            self.scannedApps = curDone
                            self.progress = total > 0 ? 0.45 * Double(curDone) / Double(total) : 0
                            self.status = name
                        }
                    }
                    s1Group.leave()
                }
            }
            s1Group.wait()

            let sortedFound = found.sorted { $0.size > $1.size }
            DispatchQueue.main.async {
                self.apps = sortedFound
                self.scannedApps = total
                self.progress = 0.45
            }

            // Stage 2: Parallel leftover matching (8 workers) with throttled UI updates
            let index = Inventory.libraryIndex()
            let s2Lock = NSLock()
            var updatedApps = sortedFound
            var loDone = 0
            var lastS2Push = Date.distantPast
            let group = DispatchGroup()
            let sem = DispatchSemaphore(value: 8)
            for (idx, app) in sortedFound.enumerated() {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    sem.wait()
                    let leftovers = Inventory.leftovers(for: app, index: index, fda: fda)
                    sem.signal()

                    s2Lock.lock()
                    updatedApps[idx].leftovers = leftovers
                    loDone += 1
                    let now = Date()
                    let shouldPush = loDone == sortedFound.count || now.timeIntervalSince(lastS2Push) >= 0.18
                    var snap: [AppInfo]? = nil
                    let curLo = loDone
                    if shouldPush {
                        lastS2Push = now
                        snap = updatedApps
                    }
                    s2Lock.unlock()

                    if let s = snap {
                        DispatchQueue.main.async {
                            self.apps = s
                            self.leftoverDone = curLo
                            self.progress = 0.45 + 0.55 * Double(curLo) / Double(max(sortedFound.count, 1))
                            self.status = app.name
                        }
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                self.apps = updatedApps
                self.scanning = false
                self.progress = 1
                self.status = "完成"
                self.stopTicker()
                self.saveSnapshot(self.apps)
                if self.sizeBaseline == nil && !self.apps.isEmpty {
                    self.resetSizeBaseline()
                }
                // Stagger secondary scans after main scan completes to avoid SSD I/O contention
                if self.devCaches.isEmpty && !self.scanningDevCaches {
                    self.scanDevCaches()
                }
                if self.orphans.isEmpty && !self.scanningOrphans {
                    self.scanOrphans()
                }
            }
        }
    }

    static func resetSizeCache() {
        sizeLock.lock()
        sizeCache.removeAll()
        sizeLock.unlock()
    }

    private func startTicker() {
        ticker?.invalidate()
        let t0 = Date()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            self.elapsed = Date().timeIntervalSince(t0)
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }

    // MARK: - Homebrew Cask & Mach-O Arch detection

    static func homebrewCaskIndex() -> [String: String] {
        var map: [String: String] = [:]
        for root in ["/opt/homebrew/Caskroom", "/usr/local/Caskroom"] {
            guard let casks = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            for cask in casks where !cask.hasPrefix(".") {
                let norm = normalizeName(cask)
                map[norm] = cask
                let caskPath = root + "/" + cask
                if let versions = try? FileManager.default.contentsOfDirectory(atPath: caskPath) {
                    for ver in versions where !ver.hasPrefix(".") {
                        let verPath = caskPath + "/" + ver
                        if let files = try? FileManager.default.contentsOfDirectory(atPath: verPath) {
                            for f in files where f.hasSuffix(".app") {
                                let appName = String(f.dropLast(4))
                                map[normalizeName(appName)] = cask
                            }
                        }
                    }
                }
            }
        }
        return map
    }

    static func detectArch(bundleURL: URL, executableName: String?) -> AppArch {
        guard let exec = executableName, !exec.isEmpty else { return .unknown }
        let binURL = bundleURL.appendingPathComponent("Contents/MacOS").appendingPathComponent(exec)
        guard let fh = try? FileHandle(forReadingFrom: binURL) else { return .unknown }
        defer { try? fh.close() }
        guard let header = try? fh.read(upToCount: 4096), header.count >= 8 else { return .unknown }

        func readUInt32(_ offset: Int, bigEndian: Bool) -> UInt32 {
            guard offset + 4 <= header.count else { return 0 }
            let val = header.withUnsafeBytes { ptr -> UInt32 in
                ptr.loadUnaligned(fromByteOffset: offset, as: UInt32.self)
            }
            return bigEndian ? UInt32(bigEndian: val) : UInt32(littleEndian: val)
        }

        let magic = readUInt32(0, bigEndian: false)
        let cpuARM64: UInt32 = 0x0100_000C
        let cpuX86_64: UInt32 = 0x0100_0007

        // Thin Mach-O 64-bit (little endian 0xfeedfacf or big endian 0xcffaedfe)
        if magic == 0xfeedfacf {
            let cpu = readUInt32(4, bigEndian: false)
            if cpu == cpuARM64 { return .appleSilicon }
            if cpu == cpuX86_64 { return .intel }
            return .unknown
        }
        if magic == 0xcffaedfe {
            let cpu = readUInt32(4, bigEndian: true)
            if cpu == cpuARM64 { return .appleSilicon }
            if cpu == cpuX86_64 { return .intel }
            return .unknown
        }

        // Universal Fat binary (0xbebafeca in LE == 0xcafebabe in BE; 0xbfbafeca == 0xcafebabf 64-bit fat)
        let magicBE = readUInt32(0, bigEndian: true)
        if magicBE == 0xcafebabe || magicBE == 0xcafebabf {
            let count = Int(min(readUInt32(4, bigEndian: true), 16))
            let stride = magicBE == 0xcafebabf ? 32 : 20
            var hasArm = false
            var hasX86 = false
            for i in 0..<count {
                let cpu = readUInt32(8 + i * stride, bigEndian: true)
                if cpu == cpuARM64 { hasArm = true }
                if cpu == cpuX86_64 { hasX86 = true }
            }
            if hasArm && hasX86 { return .universal }
            if hasArm { return .appleSilicon }
            if hasX86 { return .intel }
        }
        return .unknown
    }

    // MARK: - launch items

    static func run(_ tool: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = Pipe()
        do {
            try p.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            return String(data: data, encoding: .utf8) ?? ""
        } catch {
            return ""
        }
    }

    static func processTable() -> [String: (Int32, Double, Int64)] {
        let out = run("/bin/ps", ["-axo", "pid=,pcpu=,rss=,comm="])
        var map: [String: (Int32, Double, Int64)] = [:]
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1]),
                  let rss = Int64(parts[2]) else { continue }
            map[String(parts[3])] = (pid, cpu, rss * 1024)
        }
        return map
    }

    static func disabledLabels() -> Set<String> {
        let out = run("/bin/launchctl", ["print-disabled", "gui/\(getuid())"])
        var set: Set<String> = []
        for line in out.split(separator: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            guard t.contains("=>"), t.hasPrefix("\"") else { continue }
            let comps = t.components(separatedBy: "=>")
            guard comps.count == 2 else { continue }
            let label = comps[0].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            if comps[1].contains("disabled") { set.insert(label) }
        }
        return set
    }

    static func readLaunchItems() -> [LaunchItem] {
        let dirs: [(String, LaunchScope)] = [
            (NSHomeDirectory() + "/Library/LaunchAgents", .userAgent),
            ("/Library/LaunchAgents", .globalAgent),
            ("/Library/LaunchDaemons", .daemon)
        ]
        let procs = processTable()
        let disabled = disabledLabels()
        var items: [LaunchItem] = []

        for (dir, scope) in dirs {
            guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            for f in files where f.hasSuffix(".plist") {
                let url = URL(fileURLWithPath: dir + "/" + f)
                guard let d = NSDictionary(contentsOf: url) as? [String: Any] else { continue }
                let label = d["Label"] as? String ?? f
                let args = d["ProgramArguments"] as? [String] ?? []
                var program = d["Program"] as? String ?? ""
                if program.isEmpty, let first = args.first {
                    program = first
                }
                let programExists = program.isEmpty ? true : FileManager.default.fileExists(atPath: program)
                let runAtLoad = (d["RunAtLoad"] as? Bool) ?? false
                let keepAlive: Bool
                if let b = d["KeepAlive"] as? Bool {
                    keepAlive = b
                } else if d["KeepAlive"] is [String: Any] {
                    keepAlive = true
                } else {
                    keepAlive = false
                }
                let startInterval = d["StartInterval"] as? Int
                let hit = procs[program] ?? procs[program.split(separator: "/").last.map(String.init) ?? ""]
                items.append(LaunchItem(label: label, plist: url, program: program,
                                        arguments: args, programExists: programExists,
                                        scope: scope, runAtLoad: runAtLoad, keepAlive: keepAlive,
                                        startInterval: startInterval,
                                        disabled: disabled.contains(label),
                                        pid: hit?.0 ?? 0, cpu: hit?.1 ?? 0, rss: hit?.2 ?? 0))
            }
        }
        return items.sorted {
            if $0.running != $1.running { return $0.running && !$1.running }
            return $0.rss > $1.rss
        }
    }

    func scanLaunchItems() {
        guard !scanningLaunch else { return }
        scanningLaunch = true
        DispatchQueue.global(qos: .userInitiated).async {
            let items = Inventory.readLaunchItems()
            DispatchQueue.main.async {
                self.launchItems = items
                self.scanningLaunch = false
            }
        }
    }

    static func setLaunchItem(_ item: LaunchItem, enabled: Bool) {
        let domain = "gui/\(getuid())"
        if enabled {
            _ = run("/bin/launchctl", ["enable", "\(domain)/\(item.label)"])
            _ = run("/bin/launchctl", ["bootstrap", domain, item.plist.path])
        } else {
            _ = run("/bin/launchctl", ["bootout", domain, item.plist.path])
            _ = run("/bin/launchctl", ["disable", "\(domain)/\(item.label)"])
        }
    }

    // MARK: - orphan data scan

    static let devNames: [String] = [
        "pip", "ms-playwright", "playwright", "puppeteer", "node-gyp", "npm", "yarn", "pnpm",
        "homebrew", "cargo", "go-build", "gradle", "maven", "cocoapods", "swiftpm", "org.swift",
        "electron", "typescript", "esbuild", "deno", "bun", "poetry", "conda", "anaconda",
        "jupyter", "huggingface", "torch", "transformers", "uv", "pyenv", "nvm", "rbenv",
        "sdkman", "android", "xctest", "deriveddata", "jetbrains", "vscode", "cursor",
        "docker", "com.apple.dt", "org.python", "pip-tools", "corepack", "typescript-lang",
        "pyinstaller", "electron-builder", "node", "python"
    ]

    static let sharedVendors: [String] = [
        "google", "microsoft", "adobe", "tencent", "mozilla", "steam", "valve", "parallels",
        "vmware", "oracle", "alibaba", "baidu", "bytedance", "netease", "sina", "weibo",
        "zoom", "slack", "spotify", "dropbox", "onedrive", "icloud", "line", "kakao"
    ]

    func scanOrphans() {
        guard !scanningOrphans else { return }
        scanningOrphans = true
        if orphans.isEmpty { orphanStatus = "扫描残留目录…" }
        let apps = self.apps
        let ignored = IgnoreStore.ignoredOrphans()
        let configuredMB = UserDefaults.standard.integer(forKey: "orphanMinMB")
        let minBytes = Int64(configuredMB > 0 ? configuredMB : 20) * 1024 * 1024
        DispatchQueue.global(qos: .userInitiated).async {
            let items = Inventory.findOrphans(apps: apps, minBytes: minBytes, ignored: ignored) { name in
                DispatchQueue.main.async { self.orphanStatus = "检查 " + name }
            }
            DispatchQueue.main.async {
                self.orphans = items
                self.ignoredOrphans = ignored
                self.scanningOrphans = false
                self.orphanStatus = "完成 · \(items.count) 项"
            }
        }
    }

    static func findOrphans(apps: [AppInfo],
                            minBytes: Int64 = 20 * 1024 * 1024,
                            ignored: Set<String> = [],
                            progress: @escaping (String) -> Void) -> [OrphanItem] {
        let tokens = ownerTokens(apps)
        let lib = NSHomeDirectory() + "/Library"
        var candidates: [(URL, String)] = []
        for d in libraryDirs {
            let base = URL(fileURLWithPath: lib + "/" + d)
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for e in entries {
                if ignored.contains(e.path) { continue }
                let low = e.lastPathComponent.lowercased()
                if low.hasPrefix("com.apple.") { continue }
                let norm = normalizeName(low)
                if tokens.contains(where: { norm.contains($0) }) { continue }
                candidates.append((e, low))
            }
        }
        let lock = NSLock()
        var out: [OrphanItem] = []
        let group = DispatchGroup()
        let sem = DispatchSemaphore(value: 4)
        for (e, low) in candidates {
            group.enter()
            DispatchQueue.global(qos: .utility).async {
                sem.wait()
                let size = directorySize(e)
                sem.signal()
                if size > minBytes {
                    progress(e.lastPathComponent)
                    let item = OrphanItem(url: e, size: size, kind: classify(low))
                    lock.lock()
                    out.append(item)
                    lock.unlock()
                }
                group.leave()
            }
        }
        group.wait()
        return out.sorted { $0.size > $1.size }
    }

    static func normalizeName(_ s: String) -> String {
        s.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "_", with: "")
    }

    static func classify(_ name: String) -> LeftoverKind {
        if devNames.contains(where: { name.contains($0) }) { return .dev }
        if sharedVendors.contains(where: { name.contains($0) }) { return .shared }
        if name.hasPrefix("com.") || name.hasPrefix("org.") || name.hasPrefix("io.")
            || name.contains(".mac.") || name.contains(".desktop") { return .app }
        return .unknown
    }

    static func minTokenLength(_ s: String) -> Int {
        s.allSatisfy { $0.isASCII } ? 5 : 3
    }

    static func ownerTokens(_ apps: [AppInfo]) -> Set<String> {
        var t: Set<String> = []
        let generic: Set<String> = ["macos", "desktop", "client", "helper", "preview", "stable"]
        for app in apps {
            let bid = app.bundleID.lowercased()
            if bid.count >= 6 { t.insert(normalizeName(bid)) }
            for seg in bid.split(separator: ".") {
                let s = normalizeName(String(seg))
                if s.count >= 5 && !generic.contains(s) { t.insert(s) }
            }
            let stripped = normalizeName(app.name)
            if stripped.count >= minTokenLength(stripped) { t.insert(stripped) }
            for w in app.name.lowercased().split(whereSeparator: { " .-_()（）".contains($0) }) {
                let s = normalizeName(String(w))
                if s.count >= minTokenLength(s) && !generic.contains(s) { t.insert(s) }
            }
        }
        return t
    }

    /// Blocking scan used by the offscreen snapshot tool.
    func scanSync() {
        let casks = Inventory.homebrewCaskIndex()
        var paths: [URL] = []
        for root in Inventory.roots() {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            paths.append(contentsOf: items.filter { $0.pathExtension == "app" })
        }
        paths.sort { $0.lastPathComponent < $1.lastPathComponent }
        var found: [AppInfo] = []
        for url in paths {
            var info = Inventory.readBundle(url, caskIndex: casks)
            info.size = Inventory.directorySize(url)
            found.append(info)
        }
        found.sort { $0.size > $1.size }
        let fda = Inventory.hasFullDiskAccess()
        for i in found.indices {
            found[i].leftovers = Inventory.leftovers(for: found[i], fda: fda)
        }
        apps = found
        fullDiskAccess = fda
        status = "完成 · \(found.count) 个 App"
    }

    static func hasFullDiskAccess() -> Bool {
        let base = NSHomeDirectory() + "/Library/Containers"
        guard let entries = try? FileManager.default.contentsOfDirectory(atPath: base) else { return false }
        for e in entries.prefix(10) {
            let p = base + "/" + e + "/Data"
            if let it = FileManager.default.enumerator(atPath: p), it.nextObject() != nil { return true }
        }
        return false
    }

    static func readBundle(_ url: URL, caskIndex: [String: String] = [:]) -> AppInfo {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        let dict = NSDictionary(contentsOf: plistURL) as? [String: Any] ?? [:]
        let name = (dict["CFBundleDisplayName"] as? String)
            ?? (dict["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let bid = (dict["CFBundleIdentifier"] as? String) ?? ""
        let ver = (dict["CFBundleShortVersionString"] as? String) ?? "?"
        let exec = dict["CFBundleExecutable"] as? String
        var last: Date?
        if let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) {
            last = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        let arch = detectArch(bundleURL: url, executableName: exec)
        let receiptPath = url.appendingPathComponent("Contents/_MASReceipt/receipt").path
        let fileBaseNorm = normalizeName(url.deletingPathExtension().lastPathComponent)
        let nameNorm = normalizeName(name)
        var source: InstallSource = .manual
        var brewCask: String? = nil
        if FileManager.default.fileExists(atPath: receiptPath) {
            source = .appStore
        } else if let cask = caskIndex[fileBaseNorm] ?? caskIndex[nameNorm] {
            source = .homebrew
            brewCask = cask
        }
        return AppInfo(name: name, path: url, bundleID: bid, version: ver,
                       size: 0, lastUsed: last, isSystem: url.path.hasPrefix("/System/"),
                       arch: arch, source: source, brewCask: brewCask)
    }

    /// Fast POSIX fts_open allocated-size walker (avoids ObjC URL & resourceValues overhead).
    static func directorySize(_ url: URL) -> Int64 {
        let path = url.path
        sizeLock.lock()
        if let cached = sizeCache[path] {
            sizeLock.unlock()
            return cached
        }
        sizeLock.unlock()

        var total: Int64 = 0
        path.withCString { cstr in
            var cPaths: [UnsafeMutablePointer<CChar>?] = [strdup(cstr), nil]
            defer { free(cPaths[0]) }
            guard let fts = fts_open(&cPaths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return }
            defer { fts_close(fts) }
            while let ent = fts_read(fts) {
                if Int32(ent.pointee.fts_info) == FTS_F, let st = ent.pointee.fts_statp {
                    total += Int64(st.pointee.st_blocks) * 512
                }
            }
        }

        sizeLock.lock()
        sizeCache[path] = total
        sizeLock.unlock()
        return total
    }

    static func breakdownTiles(for app: AppInfo) -> [BreakdownTile] {
        var out: [BreakdownTile] = []
        let validLeftovers = app.leftovers.filter { $0.size > 0 }

        if !validLeftovers.isEmpty {
            out.append(BreakdownTile(
                id: app.path.path,
                name: "\(app.name) 本体",
                subtitle: "应用程序包 (.app)",
                url: app.path,
                size: app.size,
                kind: .appBundle,
                leftoverID: nil
            ))
            for lo in validLeftovers {
                out.append(BreakdownTile(
                    id: lo.id,
                    name: lo.name,
                    subtitle: "~/Library/\(lo.parent)",
                    url: lo.url,
                    size: lo.size,
                    kind: lo.isCache ? .cache : .data,
                    leftoverID: lo.id
                ))
            }
            return out.sorted { $0.size > $1.size }
        }

        // If no external data/cache, break down Contents/ subdirectories inside the .app bundle
        let contentsURL = app.path.appendingPathComponent("Contents")
        if let kids = try? FileManager.default.contentsOfDirectory(
            at: contentsURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for k in kids {
                let sz = directorySize(k)
                guard sz > 512 * 1024 else { continue }
                out.append(BreakdownTile(
                    id: k.path,
                    name: k.lastPathComponent,
                    subtitle: "\(app.name).app/Contents",
                    url: k,
                    size: sz,
                    kind: .internalDir,
                    leftoverID: nil
                ))
            }
        }
        if out.isEmpty {
            out.append(BreakdownTile(
                id: app.path.path,
                name: "\(app.name) 本体",
                subtitle: "应用程序包 (.app)",
                url: app.path,
                size: max(app.size, 1),
                kind: .appBundle,
                leftoverID: nil
            ))
        }
        return out.sorted { $0.size > $1.size }
    }

    static func previewChildren(of url: URL, limit: Int = 8) -> [DirChildPreview] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return [] }
        var out: [DirChildPreview] = []
        for e in entries.prefix(24) {
            let v = try? e.resourceValues(forKeys: Set(keys))
            let isDir = v?.isDirectory ?? false
            let sz = isDir ? 0 : Int64(v?.totalFileAllocatedSize ?? v?.fileAllocatedSize ?? 0)
            out.append(DirChildPreview(name: e.lastPathComponent, isDir: isDir, size: sz))
        }
        return Array(out.sorted {
            if $0.isDir != $1.isDir { return $0.isDir && !$1.isDir }
            return $0.size > $1.size
        }.prefix(limit))
    }

    struct LibraryEntry {
        let url: URL
        let norm: String
        let nested: Bool
    }

    /// One pass over ~/Library; matching many apps against this index is cheap.
    static func libraryIndex() -> [LibraryEntry] {
        let lib = NSHomeDirectory() + "/Library"
        var out: [LibraryEntry] = []
        let nestedDirs: Set<String> = ["Application Support", "Caches", "Containers", "Group Containers"]
        for d in libraryDirs {
            let base = URL(fileURLWithPath: lib + "/" + d)
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for e in entries {
                out.append(LibraryEntry(url: e, norm: normalizeName(e.lastPathComponent), nested: false))
                guard nestedDirs.contains(d) else { continue }
                guard let kids = try? FileManager.default.contentsOfDirectory(
                    at: e, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
                for k in kids {
                    out.append(LibraryEntry(url: k, norm: normalizeName(k.lastPathComponent), nested: true))
                }
            }
        }
        return out
    }

    static func leftovers(for app: AppInfo, index: [LibraryEntry], fda: Bool) -> [Leftover] {
        let tokens = matchTokens(app)
        guard !tokens.isEmpty else { return [] }
        var picked: [(URL, Bool)] = []
        var seen = Set<String>()
        for ent in index {
            guard tokens.contains(where: { ent.norm.contains($0) }) else { continue }
            guard !seen.contains(ent.url.path) else { continue }
            if seen.contains(ent.url.deletingLastPathComponent().path) { continue }
            seen.insert(ent.url.path)
            picked.append((ent.url, ent.nested))
        }
        var out: [Leftover] = []
        for (url, nested) in picked {
            let size = directorySize(url)
            let restricted = size == 0 && (nested || !fda && url.path.contains("/Library/Containers/"))
            guard size > 1024 * 512 || restricted else { continue }
            out.append(Leftover(id: url.path, url: url, size: size, restricted: restricted))
        }
        return out.sorted { $0.size > $1.size }
    }

    static func leftovers(for app: AppInfo, fda: Bool) -> [Leftover] {
        leftovers(for: app, index: libraryIndex(), fda: fda)
    }

    static func matchTokens(_ app: AppInfo) -> [String] {
        var t: Set<String> = []
        let bid = normalizeName(app.bundleID)
        if bid.count >= 6 { t.insert(bid) }
        let stripped = normalizeName(app.name)
        if stripped.count >= minTokenLength(stripped) { t.insert(stripped) }
        for seg in app.bundleID.split(separator: ".") {
            let s = normalizeName(String(seg))
            if s.count >= 5 && !["apple", "macos", "desktop", "public", "shared"].contains(s) { t.insert(s) }
        }
        return Array(t)
    }
}
