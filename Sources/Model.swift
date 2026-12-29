import CryptoKit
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
    var id: String { "\(pid)-\(port)-\(birth ?? 0)" }
    let port: Int
    let pid: Int32
    let processName: String
    let user: String
    let bindAddress: String
    var isLocalOnly: Bool
    var verifiedInterface: String?
    var additionalAddresses: [String] = []
    var directory: String?
    var executable = ""
    var cpu: Double?

    var birth: UInt64?
    var rss: Int64?

    var serviceHint: String? {
        if systemService { return nil }
        if let database { return database }
        if let service { return (namedService == nil ? "可能是 " : "") + service.rawValue }
        switch port {
        case 80, 8080, 8000, 8008: return "可能是 HTTP 服务"
        case 443, 8443:            return "可能是 HTTPS 服务"
        case 3000, 3001:           return "可能是 Web / Next.js"
        case 4200:                 return "可能是 Angular"
        case 5173, 5174:           return "可能是 Vite Dev"
        case 5000, 5001:           return "可能是 Flask / API"
        case 3306, 33060:          return "可能是 MySQL"
        case 5432:                 return "可能是 PostgreSQL"
        case 6379:                 return "可能是 Redis"
        case 7860:                 return "可能是 Gradio"
        case 8501:                 return "可能是 Streamlit"
        case 8888, 8889:           return "可能是 Jupyter"
        case 9000, 9090:           return "可能是 Dev / Metrics"
        case 11434:                return "可能是 Ollama"
        case 27017:                return "可能是 MongoDB"
        default:                   return nil
        }
    }

    var isWebLike: Bool {
        !systemService && database == nil && (service != nil || [80, 443, 3000, 3001, 4200, 5000, 5001, 5173, 5174, 7860, 8000, 8008, 8080, 8443, 8501, 8888, 8889, 11434].contains(port))
    }
}

enum ProjectArtifactKind: String, CaseIterable, Identifiable {
    case nodeModules = "Node 依赖"
    case pythonVenv = "Python 环境"
    case rustTarget = "Rust / Java 构建"
    case swiftBuild = "Swift 构建"
    case webCache = "前端构建缓存"
    case pods = "CocoaPods"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .nodeModules: return "shippingbox.and.arrow.backward.fill"
        case .pythonVenv:  return "terminal.fill"
        case .rustTarget:  return "hammer.fill"
        case .swiftBuild:  return "swift"
        case .webCache:    return "globe"
        case .pods:        return "cube.box.fill"
        }
    }

    var tint: UInt32 {
        switch self {
        case .nodeModules: return 0x16A34A
        case .pythonVenv:  return 0x2563EB
        case .rustTarget:  return 0xEA580C
        case .swiftBuild:  return 0xF97316
        case .webCache:    return 0x0D9488
        case .pods:        return 0xDC2626
        }
    }

    var rebuildHint: String {
        switch self {
        case .nodeModules: return "使用项目原有的包管理器重新安装依赖。"
        case .pythonVenv:  return "清理后运行 uv sync 或 pip install -r requirements.txt 即可重建虚拟环境。"
        case .rustTarget:  return "编译中间产物，下次运行 cargo build / mvn package 会自动重新编译。"
        case .swiftBuild:  return "SwiftPM 编译缓存，下次构建时重新生成。"
        case .webCache:    return "Next.js、Nuxt 或 Turborepo 的缓存，由对应工具重新生成。"
        case .pods:        return "清理后运行 pod install 即可重新拉取依赖。"
        }
    }

    static func detect(at artifact: URL, in project: URL) -> Self? {
        func hasFile(_ name: String, in directory: URL? = nil) -> Bool {
            let url = (directory ?? project).appendingPathComponent(name)
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return values?.isRegularFile == true && values?.isSymbolicLink == false
        }

        func hasPackage(_ name: String) -> Bool {
            guard hasFile("package.json"),
                  let data = try? Data(contentsOf: project.appendingPathComponent("package.json")),
                  let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
            return ["dependencies", "devDependencies", "optionalDependencies"].contains {
                (manifest[$0] as? [String: Any])?[name] != nil
            }
        }

        switch artifact.lastPathComponent {
        case "node_modules" where hasFile("package.json"): return .nodeModules
        case ".venv", "venv":
            guard hasFile("pyvenv.cfg", in: artifact),
                  ["pyproject.toml", "requirements.txt", "Pipfile"].contains(where: { hasFile($0) }) else { return nil }
            return .pythonVenv
        case "target" where hasFile("Cargo.toml") || hasFile("pom.xml"): return .rustTarget
        case ".build" where hasFile("Package.swift"): return .swiftBuild
        case ".next" where hasPackage("next"): return .webCache
        case ".nuxt" where hasPackage("nuxt"): return .webCache
        case ".turbo" where hasFile("turbo.json") || hasPackage("turbo"): return .webCache
        case "Pods" where hasFile("Podfile"): return .pods
        default: return nil
        }
    }
}

struct ProjectDirectoryIdentity: Hashable {
    let device: dev_t
    let inode: ino_t

    init?(_ url: URL) {
        var info = stat()
        guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        device = info.st_dev
        inode = info.st_ino
    }
}

struct ProjectArtifactItem: Identifiable, Hashable {
    var id: String { artifactURL.path }
    let projectName: String
    let projectURL: URL
    let artifactName: String
    let artifactURL: URL
    let kind: ProjectArtifactKind
    let directoryIdentity: ProjectDirectoryIdentity
    let size: Int64
    let lastActive: Date?
    var checked: Bool = false

    var inactiveDays: Int {
        guard let d = lastActive else { return 999 }
        return max(0, Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0)
    }

    var isStale: Bool { lastActive != nil && inactiveDays >= 30 }
}

enum AIModelProvider: String, CaseIterable, Identifiable {
    case hfModel = "HF 模型"
    case hfDataset = "HF 数据集"
    case ollama = "Ollama"
    case lmStudio = "LM Studio"
    case custom = "自定义"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .hfModel:   return "brain.head.profile"
        case .hfDataset: return "tablecells.fill"
        case .ollama:    return "sparkles"
        case .custom: return "folder.fill"
        case .lmStudio:  return "cpu.fill"
        }
    }

    var tint: UInt32 {
        switch self {
        case .hfModel:   return 0xD97706
        case .hfDataset: return 0x0D9488
        case .ollama:    return 0x2563EB
        case .custom: return 0x34775E
        case .lmStudio:  return 0x9333EA
        }
    }
}

struct LocalModelItem: Identifiable, Hashable {
    var id: String { url.path }
    let displayName: String
    let provider: AIModelProvider
    let url: URL
    let size: Int64
    let modified: Date?
    let ollamaTag: String?
    var hasRelatedModel: Bool = false
    var checked: Bool = false
    var estimatedRemovalBytes: Int64? = nil

    var scanIssue: String?
    var sharedBytes: Int64?
    var sharedWeights = false
    var manifestDigest: String?
    var weightFiles: [URL] = []
    var sizeLabel: String {
        if size == 0 && sharedWeights { return "共享" }
        if size == 0 && (scanIssue != nil || provider == .ollama) { return "未知" }
        let value = size > 0 && size < 1_000_000 ? "<1 MB" : humanSize(size)
        return scanIssue == nil ? value : "≥" + value
    }
    var canTrashDirectly: Bool { provider != .ollama && provider != .custom }

    var ollamaRemovalCommand: String? {
        guard let ollamaTag, !ollamaTag.hasPrefix("-"),
              ollamaTag.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
                      || [45, 46, 47, 58, 95].contains($0)
              }) else { return nil }
        return "ollama rm \(ollamaTag)"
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

    var title: String { self == .manual ? "来源未知" : rawValue }
}

struct Leftover: Identifiable, Hashable, Codable {
    let id: String
    let url: URL
    var size: Int64
    var restricted: Bool = false
    var accessDenied: Bool? = nil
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
    var softwareIdentity: SoftwarePathIdentity? = nil
    var downloadOrigin: String? = nil
    var brewInstallation: BrewCaskEvidence? = nil
    var possibleBrewInstall: Bool? = nil
    var incompleteBundleScan: Bool? = nil
    var bundleAccessDenied: Bool? = nil

    var leftoverSize: Int64 { leftovers.reduce(0) { $0 + $1.size } }
    var cacheLeftovers: [Leftover] { leftovers.filter { $0.isCache && !$0.restricted && $0.size > 0 } }
    var cacheSize: Int64 { cacheLeftovers.reduce(0) { $0 + $1.size } }
    var dataLeftoverSize: Int64 { max(0, leftoverSize - cacheSize) }
    var softwareNames: [String] { [name, path.deletingPathExtension().lastPathComponent] }
    var softwareGroupID: String? { bundleID.isEmpty ? nil : bundleID.lowercased() }
    var softwareSourceTitle: String {
        source == .homebrew && brewInstallation == nil ? "来源待核对" : source.title
    }
    var isCurrentSoftwareCopy: Bool {
        guard let softwareIdentity else { return false }
        return SoftwarePathIdentity(path, directory: true) == softwareIdentity
    }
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
    private var cachedBreakdown: (apps: Int64, appData: Int64, orphans: Int64)?
    var diskBreakdown: (apps: Int64, appData: Int64, orphans: Int64) {
        if let cachedBreakdown { return cachedBreakdown }
        let result = StorageRoot.appDiskBreakdown(apps: apps, orphans: orphans)
        cachedBreakdown = result
        return result
    }
    @Published var apps: [AppInfo] = [] { didSet { cachedBreakdown = nil } }
    @Published var scanning = false
    private(set) var appScanDate: Date?
    private(set) var spaceScanDates: [SpaceSource: Date] = [:]
    @Published private(set) var spaceCancelled = false
    let scanMeter = ScanMeter()
    @Published var fullDiskAccess = true
    @Published var orphans: [OrphanItem] = [] { didSet { cachedBreakdown = nil } }
    @Published var scanningOrphans = false
    @Published var orphanStatus = ""
    @Published var launchItems: [LaunchItem] = []
    @Published private(set) var softwareDownloads: [SoftwareDownload] = []
    @Published private(set) var softwareCoverage: ScanCoverage?
    @Published private(set) var softwareExtraRoots = UserDefaults.standard.stringArray(forKey: "softwareExtraRoots") ?? []
    @Published private(set) var softwareRunningPaths: Set<String> = []
    private var softwareDiscoveryEnabled = false
    private var softwareRescanPending = false
    @Published var scanningLaunch = false
    @Published var ignoredOrphans: Set<String> = IgnoreStore.ignoredOrphans()
    @Published var ignoredSuggestions: Set<String> = IgnoreStore.ignoredSuggestions()
    @Published var disk = DiskSpace(total: 0, available: 0)
    private var initialProbePending = true
    @Published var devCaches: [DevCacheItem] = []
    @Published var scanningDevCaches = false
    @Published var cleanupRecords: [CleanupRecord] = CleanupHistoryStore.loadRecords()
    @Published var totalReclaimedBytes: Int64 = CleanupHistoryStore.totalReclaimedBytes()
    @Published var macProfile: MacProfile = MacProfile.empty()
    @Published var loadingMacProfile = false
    @Published var largeFiles: [LargeFileItem] = []
    @Published var scanningLargeFiles = false
    @Published var serviceTimeline = ServiceTimeline()
    @Published var portScanFailed = false
    @Published var ports: [PortItem] = []
    @Published var scanningPorts = false
    @Published var projectArtifacts: [ProjectArtifactItem] = []
    @Published var scanningProjects = false
    private var pendingProjectRefresh = false
    @Published private(set) var projectScanRoot: URL?
    @Published var localModels: [LocalModelItem] = []
    @Published private(set) var ollamaModelBytes: Int64 = 0
    @Published var scanningModels = false
    @Published var sizeBaseline: SizeBaseline? = SizeBaselineStore.load()
    @Published private(set) var spaceHistory = SpaceHistoryStore.load()
    @Published private(set) var spaceCoverage: [SpaceSource: ScanCoverage] = [:]
    @Published private(set) var spacePaused = false
    private var spaceControl = ScanControl()
    var scanningSpace: Bool { scanningProjects || scanningDevCaches || scanningModels }

    func toggleSpacePause() {
        guard scanningSpace else { return }
        spacePaused.toggle()
        spaceControl.setPaused(spacePaused)
    }

    func cancelSpaceScans() {
        spaceCancelled = true
        spaceControl.cancel()
        // Invalidate queued callbacks before another scan starts.
        spaceControl = ScanControl()
        pendingProjectRefresh = false
        spacePaused = false
        scanningProjects = false
        scanningModels = false
        scanningDevCaches = false
    }

    private let bundleIndex = SpaceDirectoryIndex()
    var inventoryNeedsRefresh: Bool {
        appScanDate == nil || (!scanMeter.cancelled && bundleIndex.needsRefresh)
    }
    private let projectIndex = SpaceDirectoryIndex()
    private let cacheIndex = SpaceDirectoryIndex()
    private let modelIndex = SpaceDirectoryIndex()
    private let spaceScanQueue = DispatchQueue(label: "com.gavince.applens.space-scans", qos: .utility)

    /// Navigation should neither rescan completed sources nor enqueue a project refresh.
    func loadMissingSpaceSources() {
        if !scanningDevCaches && (spaceCoverage[.caches] == nil || cacheIndex.needsRefresh) { scanDevCaches(force: false) }
        if !scanningProjects && (spaceCoverage[.projects] == nil || projectIndex.needsRefresh) { scanProjectArtifacts(force: false) }
        if !scanningModels && (spaceCoverage[.models] == nil || modelIndex.needsRefresh) { scanLocalModels(force: false) }
    }

    func scanSpaceSources() {
        spaceCancelled = false
        scanDevCaches()
        scanProjectArtifacts()
        scanLocalModels()
    }

    private func recordSpaceScan(_ source: SpaceSource, coverage: ScanCoverage, items: [SpaceScanItem]) {
        spaceScanDates[source] = Date()
        spaceCoverage[source] = coverage
        guard !coverage.scanned.isEmpty || !coverage.missing.isEmpty else { return }
        let scan = SpaceScan(source: source, date: Date(), coverage: coverage, items: items)
        SpaceHistoryStore.append(scan) { [weak self] history in
            self?.spaceHistory = history
        }
    }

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
            let scan = PortItem.listenerSnapshot()
            let out = scan ?? ""
            var seen = Set<String>()
            var items: [PortItem] = []
            var readings: [Int32: ProcessReading] = [:]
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
                let localOnly = addr.hasPrefix("127.") || addr == "[::1]" || addr == "localhost"
                let key = "\(pid)-\(port)-\(addr)"
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                let reading = readings[pid] ?? ProcessReading.read(pid: pid)
                readings[pid] = reading
                items.append(PortItem(port: port, pid: pid, processName: proc,
                                      user: user, bindAddress: addr, isLocalOnly: localOnly,
                                      birth: reading?.identity.birthKey, rss: reading?.residentBytes))
            }
            var grouped = PortItem.grouped(items)
            for i in grouped.indices { grouped[i].readLocation() }
            DispatchQueue.main.async {
                self.portScanFailed = scan == nil || (items.isEmpty && out.contains("(LISTEN)"))
                guard !self.portScanFailed else { self.scanningPorts = false; return }
                var timeline = self.serviceTimeline
                for i in grouped.indices {
                    let item = grouped[i]
                    if let prev = timeline.samples[item.id]?.last {
                        grouped[i].cpu = readings[item.pid]?.cpuPercent(since: prev)
                    }
                }
                timeline.record(old: self.ports, new: grouped, readings: readings)
                self.serviceTimeline = timeline
                let prior = Dictionary(uniqueKeysWithValues: self.ports.map { ($0.id, $0) })
                for i in grouped.indices {
                    if let last = prior[grouped[i].id], last.birth != nil, last.addresses == grouped[i].addresses {
                        grouped[i].verifiedInterface = last.verifiedInterface
                    }
                }
                self.ports = grouped
                self.scanningPorts = false
            }
        }
    }

    // MARK: - Project Artifacts Scanner (node_modules / .venv / target / .build)

    func scanProjectArtifacts(customRoot: URL? = nil, useDefaultRoots: Bool = false,
                              minBytes: Int64 = 10 * 1024 * 1024, force: Bool = true) {
        guard !scanningProjects else { pendingProjectRefresh = true; return }
        scanningProjects = true
        if useDefaultRoots { projectScanRoot = nil }
        if let customRoot { projectScanRoot = customRoot.resolvingSymlinksInPath().standardizedFileURL }
        let requestedRoots = projectScanRoot.map { [$0] } ?? ProjectIndex.roots(
            home: FileManager.default.homeDirectoryForCurrentUser,
            extra: UserDefaults.standard.stringArray(forKey: "developmentRoots") ?? [])
        let roots = requestedRoots.map(ScanCoverage.canonical)
        let hasCustomRoot = projectScanRoot != nil
        let sizes = projectIndex
        spaceCancelled = false
        let control = spaceControl
        spaceScanQueue.async {
            guard control.checkpoint() else { return }
            var candidates: [(URL, URL, ProjectArtifactKind, ProjectDirectoryIdentity)] = []
            var visited: [String:Int] = [:]
            var candidatesSeen = Set<String>()
            var coverage = ScanCoverage(roots)

            func walkProjectDir(_ dir: URL, depth: Int) {
                guard control.checkpoint(), depth <= 4, depth < visited[dir.path, default: Int.max] else { return }
                visited[dir.path] = depth
                guard let kids = coverage.contents(dir, keys: [.isDirectoryKey, .isSymbolicLinkKey],
                                                   expected: hasCustomRoot || depth > 0) else { return }
                for k in kids {
                    let name = k.lastPathComponent
                    guard name != "Library" else { continue }
                    guard let values = try? k.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
                        coverage.unreadable.insert(k.path)
                        continue
                    }
                    guard values.isDirectory == true, values.isSymbolicLink == false else { continue }

                    if let kind = ProjectArtifactKind.detect(at: k, in: dir),
                       let identity = ProjectDirectoryIdentity(k) {
                        if candidatesSeen.insert(k.path).inserted { candidates.append((dir, k, kind, identity)) }
                    } else if !["node_modules", "venv", "Pods", "target"].contains(name),
                              !name.hasPrefix("."), !name.hasSuffix(".app") {
                        walkProjectDir(k, depth: depth + 1)
                    }
                }
            }

            for root in roots { walkProjectDir(root, depth: 0) }

            let lock = NSLock()
            var found: [ProjectArtifactItem] = []
            sizes.prepare(candidates.map { $0.1 }, force: force)
            var measured: [SpaceScanItem] = []
            var unreadable: Set<String> = []
            let group = DispatchGroup()
            let sem = DispatchSemaphore(value: 4)

            for (projURL, artURL, kind, identity) in candidates {
                guard control.checkpoint() else { break }
                sem.wait()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let scan = sizes.measure(artURL, control: control)
                    let sz = scan.bytes
                    let lastActive = Inventory.projectLastActiveDate(projURL)
                    sem.signal()
                    lock.lock()
                    measured.append(SpaceScanItem(path: artURL.path,
                                                  name: projURL.lastPathComponent + "/" + artURL.lastPathComponent,
                                                  bytes: sz))
                    unreadable.formUnion(scan.unreadable)
                    if sz >= minBytes {
                        let item = ProjectArtifactItem(
                            projectName: projURL.lastPathComponent,
                            projectURL: projURL,
                            artifactName: artURL.lastPathComponent,
                            artifactURL: artURL,
                            kind: kind,
                            directoryIdentity: identity,
                            size: sz,
                            lastActive: lastActive
                        )
                        found.append(item)
                    }
                    lock.unlock()
                    group.leave()
                }
            }
            group.wait()
            found.sort { $0.size > $1.size }
            coverage.unreadable.formUnion(unreadable)
            guard control.checkpoint() else { return }
            DispatchQueue.main.async {
                guard self.spaceControl === control else { return }
                self.projectArtifacts = found
                self.recordSpaceScan(.projects, coverage: coverage, items: measured)
                self.scanningProjects = false
                if !self.scanningSpace && self.spacePaused { self.spacePaused = false; control.setPaused(false) }
                if self.pendingProjectRefresh {
                    self.pendingProjectRefresh = false
                    self.scanProjectArtifacts()
                }
            }
        }
    }

    static func trashProjectArtifacts(_ items: [ProjectArtifactItem]) -> Trash.Result {
        let processes = items.contains { $0.kind == .pythonVenv } ? DevelopmentScanner.processPaths() : []
        let byPath = items.reduce(into: [String: ProjectArtifactItem]()) {
            $0[$1.artifactURL.standardizedFileURL.path] = $1
        }
        return Trash.moveToTrash(items.map { ($0.artifactURL, $0.size) }) { url in
            guard let item = byPath[url.path],
                  url.resolvingSymlinksInPath().standardizedFileURL.path == url.path,
                  ProjectDirectoryIdentity(url) == item.directoryIdentity else { return false }
            if item.kind == .pythonVenv && (processes.isEmpty || processes.contains { $0.1.hasPrefix(url.path + "/") }) {
                return false
            }
            return ProjectArtifactKind.detect(at: url, in: url.deletingLastPathComponent()) == item.kind
        }
    }

    private static func projectLastActiveDate(_ projURL: URL) -> Date? {
        let fm = FileManager.default
        var latest: Date? = nil
        let probes = [".git/index", ".git/HEAD", "package.json", "pyproject.toml",
                      "Cargo.toml", "Package.swift", "README.md", "Sources", "src"]
        for rel in probes {
            let u = projURL.appendingPathComponent(rel)
            if let d = (try? fm.attributesOfItem(atPath: u.path)[.modificationDate]) as? Date {
                if latest == nil || d > latest! { latest = d }
            }
        }
        if latest == nil, let entries = try? fm.contentsOfDirectory(
            at: projURL, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) {
            let skip: Set<String> = ["node_modules", ".venv", "venv", "target", ".build", ".next", ".turbo", "Pods"]
            for e in entries where !skip.contains(e.lastPathComponent) {
                if let d = try? e.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                    if latest == nil || d > latest! { latest = d }
                }
            }
        }
        return latest
    }

    // MARK: - Local AI Models & Datasets Hub Scanner

    static func readOllamaModels(at root: URL, control: ScanControl? = nil) -> (items: [LocalModelItem], bytes: Int64, unreadable: Set<String>) {
        let manifests = ScanCoverage.canonical(root.appendingPathComponent("manifests", isDirectory: true))
        let blobRoot = root.appendingPathComponent("blobs", isDirectory: true)
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey]
        var unreadable: Set<String> = []
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: manifests.path)
        } catch {
            return ([], 0, ScanCoverage.isMissing(error as NSError) ? [] : [manifests.path])
        }
        guard let enumerator = FileManager.default.enumerator(
            at: manifests, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles],
            errorHandler: { url, _ in unreadable.insert(url.path); return true }
        ) else { return ([], 0, [manifests.path]) }

        var manifestsByTag: [(item: LocalModelItem, digests: Set<String>)] = []
        var blobSizes: [String: Int64] = [:]
        var references: [String: Int] = [:]
        var failures: [String:String] = [:]
        var weights: Set<String> = []
        var incompleteIndex = false

        for case let url as URL in enumerator {
            guard control?.checkpoint() != false else { return ([], 0, []) }
            let components = Array(url.pathComponents.dropFirst(manifests.pathComponents.count))
            guard components.count == 4 else { continue }
            guard let values = try? url.resourceValues(forKeys: keys) else {
                unreadable.insert(url.path)
                continue
            }
            guard values.isRegularFile == true else { continue }
            guard let data = try? Data(contentsOf: url),
                  let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                unreadable.insert(url.path)
                continue
            }
            let layers = manifest["layers"] as? [[String: Any]] ?? []
            let config = manifest["config"] as? [String: Any] ?? [:]
            let valid = ([config] + layers).compactMap { $0["digest"] as? String }.filter { digest in
                let hash = digest.dropFirst("sha256:".count)
                return digest.hasPrefix("sha256:") && hash.utf8.count == 64
                    && hash.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
            }
            let digests = Set(valid)
            let invalid = valid.count != layers.count + 1 || layers.isEmpty
            if invalid { unreadable.insert(url.path); incompleteIndex = true }
            for layer in layers where layer["mediaType"] as? String == "application/vnd.ollama.image.model" {
                if let digest = layer["digest"] as? String { weights.insert(digest) }
            }
            var bytes: Int64 = 0
            for digest in digests {
                references[digest, default: 0] += 1
                if blobSizes[digest] == nil {
                    let blob = blobRoot.appendingPathComponent(digest.replacingOccurrences(of: ":", with: "-"))
                    var info = stat()
                    let status = lstat(blob.path, &info)
                    let code = errno
                    if status == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 {
                        blobSizes[digest] = Int64(info.st_blocks) * 512
                    } else {
                        if status == 0 { failures[digest] = info.st_size == 0 ? "空文件" : "文件类型异常" }
                        else if code == ENOENT {
                            failures[digest] = FileManager.default.fileExists(atPath:blob.path + "-partial") ? "下载未完成" : "缺失"
                        } else { failures[digest] = code == EACCES || code == EPERM ? "无读取权限" : "无法读取" }
                        blobSizes[digest] = 0
                        unreadable.insert(blob.path)
                    }
                }
                bytes += blobSizes[digest] ?? 0
            }

            let registry = components[0]
            let namespace = components[1]
            let model = components[2]
            let version = components[3]
            let name: String
            if registry != "registry.ollama.ai" {
                name = "\(registry)/\(namespace)/\(model)"
            } else if namespace != "library" {
                name = "\(namespace)/\(model)"
            } else {
                name = model
            }
            let tag = "\(name):\(version)"
            var item = LocalModelItem(displayName: tag, provider: .ollama, url: url, size: bytes,
                                      modified: values.contentModificationDate, ollamaTag: tag)
            item.weightFiles = digests.intersection(weights).map {
                blobRoot.appendingPathComponent($0.replacingOccurrences(of:":",with:"-"))
            }
            item.manifestDigest = SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
            if invalid { item.scanIssue = "清单不完整" }
            else if let failed = digests.sorted().first(where: { failures[$0] != nil && weights.contains($0) }) ?? digests.sorted().first(where: { failures[$0] != nil }) {
                let reason = failures[failed] ?? "未知"
                item.scanIssue = reason == "缺失" ? (weights.contains(failed) ? "权重缺失" : "分片缺失") : reason
            }
            manifestsByTag.append((item, digests))
        }

        let completeIndex = !incompleteIndex && !unreadable.contains { !$0.hasPrefix(blobRoot.path + "/") }
        let items = manifestsByTag.map { entry in
            var item = entry.item
            if completeIndex && item.scanIssue == nil {
                item.sharedWeights = entry.digests.contains { weights.contains($0) && references[$0,default:0] > 1 }
                item.estimatedRemovalBytes = entry.digests.reduce(0) { sum, digest in
                    sum + (references[digest] == 1 ? (blobSizes[digest] ?? 0) : 0)
                }
            }
            if let exclusive = item.estimatedRemovalBytes { item.sharedBytes = item.size - exclusive }
            return item
        }
        return (items, blobSizes.values.reduce(0, +), unreadable)
    }

    var localModelStorageBytes: Int64 {
        localModels.filter { $0.provider != .ollama }.reduce(ollamaModelBytes) { $0 + $1.size }
    }

    var customModelRoots: [String: String] {
        UserDefaults.standard.dictionary(forKey: "modelStorageRoots") as? [String: String] ?? [:]
    }

    var isUsingConfiguredOllamaRoot: Bool {
        guard let path = customModelRoots[ModelLibrary.ollama.rawValue] else { return true }
        let selected = ScanCoverage.canonical(URL(fileURLWithPath: path))
        return ModelLibrary.ollama.roots(override: nil, environment: ProcessInfo.processInfo.environment,
                                       home: NSHomeDirectory()).map(ScanCoverage.canonical).contains(selected)
    }

    func setModelRoot(_ root: URL?, for library: ModelLibrary) {
        guard !scanningModels else { return }
        var custom = customModelRoots
        custom[library.rawValue] = root?.standardizedFileURL.path
        UserDefaults.standard.set(custom, forKey: "modelStorageRoots")
        scanLocalModels()
    }

    func scanLocalModels(force: Bool = true) {
        guard !scanningModels else { return }
        scanningModels = true
        let overrides = customModelRoots
        let environment = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let roots = ModelLibrary.allCases.map { library in
            let configured = overrides[library.rawValue]
            return (library, library.roots(override: configured, environment: environment, home: home)
                .map(ScanCoverage.canonical), configured != nil)
        }
        let sizes = modelIndex
        spaceCancelled = false
        let control = spaceControl
        spaceScanQueue.async {
            guard control.checkpoint() else { return }
            var rawItems: [LocalModelItem] = []
            sizes.prepare(roots.flatMap { $0.1 }, force: force)
            var measured: [SpaceScanItem] = []
            var coverage = ScanCoverage(roots.flatMap { $0.1 })
            var ollamaBytes: Int64 = 0
            var seen = Set<String>()

            func addRepository(_ repo: URL, name: String, provider: AIModelProvider, minBytes: Int64) {
                guard control.checkpoint(), seen.insert(repo.path).inserted else { return }
                let scan = sizes.measure(repo, control: control)
                coverage.unreadable.formUnion(scan.unreadable)
                measured.append(SpaceScanItem(path: repo.path, name: name, bytes: scan.bytes))
                guard scan.bytes >= minBytes else { return }
                let mod = try? repo.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                rawItems.append(LocalModelItem(displayName: name, provider: provider, url: repo,
                                              size: scan.bytes, modified: mod, ollamaTag: nil, scanIssue: scan.unreadable.isEmpty ? nil : "部分不可读"))
            }

            for (library, folders, custom) in roots {
                for root in Set(folders) {
                    guard control.checkpoint() else { return }
                    let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey]
                    guard let children = coverage.contents(root, keys: keys, options: [.skipsHiddenFiles],
                                                           expected: custom) else { continue }
                    switch library {
                    case .custom:
                        let excluded = roots.filter { $0.0 != .custom }.flatMap { $0.1 }
                        for (dir,bytes) in ModelLibrary.weightFolders(root:root,excluding:excluded,coverage:&coverage,control:control) {
                            guard seen.insert(dir.path).inserted else { continue }
                            let name = dir == root ? dir.lastPathComponent : String(dir.path.dropFirst(root.path.count + 1))
                            let mod = try? dir.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
                            rawItems.append(LocalModelItem(displayName:name,provider:.custom,url:dir,size:bytes,modified:mod,ollamaTag:nil))
                            measured.append(SpaceScanItem(path:dir.path,name:name,bytes:bytes))
                        }
                    case .huggingFace:
                        for repo in children where ModelLibrary.isDirectory(repo) {
                            let components = repo.lastPathComponent.components(separatedBy: "--")
                            guard let prefix = components.first, components.count > 1,
                                  ["models", "datasets"].contains(prefix) else { continue }
                            addRepository(repo, name: components.dropFirst().joined(separator: "/"),
                                          provider: prefix == "models" ? .hfModel : .hfDataset, minBytes: 1024 * 1024)
                        }
                    case .ollama:
                        let ollama = Inventory.readOllamaModels(at: root, control: control)
                        coverage.unreadable.formUnion(ollama.unreadable)
                        ollamaBytes += ollama.bytes
                        rawItems.append(contentsOf: ollama.items)
                        measured.append(SpaceScanItem(path: root.path, name: "Ollama · 共享权重", bytes: ollama.bytes))
                    case .lmStudio:
                        for publisher in children where ModelLibrary.isDirectory(publisher) {
                            guard let repos = coverage.contents(publisher, keys: keys,
                                                               options: [.skipsHiddenFiles], expected: true) else { continue }
                            for repo in repos where ModelLibrary.isDirectory(repo) {
                                guard ModelLibrary.containsWeights(at: repo, coverage: &coverage, control: control) else { continue }
                                addRepository(repo, name: "\(publisher.lastPathComponent)/\(repo.lastPathComponent)",
                                              provider: .lmStudio, minBytes: 5 * 1024 * 1024)
                            }
                        }
                    }
                }
            }

            // Group related models by name for review.
            func familyStem(_ s: String) -> String {
                let base = s.split(separator: "/").last.map(String.init) ?? s
                let noTag = base.split(separator: ":").first.map(String.init) ?? base
                return Inventory.normalizeName(noTag)
                    .replacingOccurrences(of: "gguf", with: "")
                    .replacingOccurrences(of: "instruct", with: "")
                    .replacingOccurrences(of: "4bit", with: "")
                    .replacingOccurrences(of: "8bit", with: "")
            }
            var stemCounts: [String: Int] = [:]
            for item in rawItems where item.provider != .hfDataset {
                let stem = familyStem(item.displayName)
                if stem.count >= 4 { stemCounts[stem, default: 0] += 1 }
            }
            for i in rawItems.indices where rawItems[i].provider != .hfDataset {
                let stem = familyStem(rawItems[i].displayName)
                if (stemCounts[stem] ?? 0) >= 2 {
                    rawItems[i].hasRelatedModel = true
                }
            }

            rawItems.sort { $0.size > $1.size }
            guard control.checkpoint() else { return }
            DispatchQueue.main.async {
                guard self.spaceControl === control else { return }
                self.ollamaModelBytes = ollamaBytes
                self.localModels = rawItems
                self.recordSpaceScan(.models, coverage: coverage, items: measured)
                self.scanningModels = false
                if !self.scanningSpace && self.spacePaused { self.spacePaused = false; control.setPaused(false) }
            }
        }
    }

    @Published var hardware = MacHardware()
    @Published var scanningHardware = false

    func loadMacProfile() {
        if !scanningHardware {
            scanningHardware = true
            DispatchQueue.global(qos:.utility).async {
                let result = MacHardware.read()
                DispatchQueue.main.async {
                    self.hardware = result
                    self.scanningHardware = false
                }
            }
        }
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

    func refreshAfterCacheCleanup(_ result: Trash.Result) {
        guard result.ok > 0 else { return }
        if scanning { softwareRescanPending = true; return }
        guard result.entries.count == result.ok else { scan(); return }
        let removed = Set(result.entries.map { $0.originalPath })
        guard let updated = Self.afterRemovingCaches(removed, from: apps) else { scan(); return }
        apps = updated
        saveSnapshot(updated)
    }

    static func afterRemovingCaches(_ removed: Set<String>, from apps: [AppInfo]) -> [AppInfo]? {
        var updated = apps
        for index in updated.indices {
            updated[index].leftovers.removeAll { item in
                removed.contains(item.url.path) || removed.contains { item.url.path.hasPrefix($0 + "/") }
            }
            // A retained parent needs remeasurement, not a subtraction of potentially shared bytes.
            if updated[index].leftovers.contains(where: { item in
                removed.contains { $0.hasPrefix(item.url.path + "/") }
            }) { return nil }
        }
        return updated
    }

    @discardableResult
    func recordCleanup(title: String, result: Trash.Result) -> UUID? {
        guard result.ok > 0 else { return nil }
        let id = CleanupHistoryStore.record(title: title, itemCount: result.ok, bytes: result.bytes,
                                            entries: result.entries, volumeSpace: result.volumeSpace)
        cleanupRecords = CleanupHistoryStore.loadRecords()
        totalReclaimedBytes = CleanupHistoryStore.totalReclaimedBytes()
        disk = DiskSpace.current()
        return result.entries.isEmpty ? nil : id
    }

    func restoreCleanup(recordID: UUID) -> (ok: Int, failed: Int) {
        guard let rec = CleanupHistoryStore.loadRecords().first(where: { $0.id == recordID && $0.restored != true }),
              let entries = rec.entries, !entries.isEmpty else { return (0, 0) }
        let res = Trash.restore(entries)
        if !res.restored.isEmpty {
            CleanupHistoryStore.recordRestore(id: recordID, result: res)
            cleanupRecords = CleanupHistoryStore.loadRecords()
            totalReclaimedBytes = CleanupHistoryStore.totalReclaimedBytes()
            disk = DiskSpace.current()
        }
        return (res.restored.count, res.failed)
    }

    func clearCleanupHistory() {
        CleanupHistoryStore.clear()
        cleanupRecords = []
    }

    func scanDevCaches(force: Bool = true) {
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
            ("HuggingFace 模型缓存", home + "/.cache/huggingface", "包含模型和数据集，请在模型管理中逐项核对。", false),
            ("Yarn 缓存", home + "/Library/Caches/Yarn", "可能需要重新下载。", false),
            ("Cargo 仓库", home + "/.cargo/registry", "Rust 依赖和索引。", false),
            ("Gradle 缓存", home + "/.gradle/caches", "构建依赖。", false),
            ("Maven 仓库", home + "/.m2/repository", "可能包含本地发布的软件包。", false),
            ("Conda 环境", home + "/.conda/envs", "通过环境管理器处理。", false),
            ("Poetry 环境", home + "/Library/Caches/pypoetry/virtualenvs", "通过环境管理器处理。", false),
            ("Docker 虚拟磁盘", home + "/Library/Containers/com.docker.docker/Data/vms", "包含容器镜像与数据卷，建议在 Docker Desktop 内使用 prune 清理。", false)
        ]
        let sizes = cacheIndex
        spaceCancelled = false
        let control = spaceControl
        spaceScanQueue.async {
            guard control.checkpoint() else { return }
            let identified = targets.map {
                ($0.0, URL(fileURLWithPath: $0.1).standardizedFileURL, $0.2, $0.3)
            }
            var coverage = ScanCoverage(identified.map { $0.1 })
            let existing = identified.filter { target in
                guard control.checkpoint() else { return false }
                if (try? target.1.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                    coverage.unreadable.insert(target.1.path)
                    return false
                }
                return coverage.contents(target.1) != nil
            }
            let lock = NSLock()
            var found: [DevCacheItem] = []
            sizes.prepare(existing.map { $0.1 }, force: force)
            var measured: [SpaceScanItem] = []
            var unreadable: Set<String> = []
            let group = DispatchGroup()
            let sem = DispatchSemaphore(value: 4)
            for (name, url, note, safe) in existing {
                guard control.checkpoint() else { break }
                sem.wait()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let scan = sizes.measure(url, control: control)
                    let sz = scan.bytes
                    sem.signal()
                    lock.lock()
                    measured.append(SpaceScanItem(path: url.path, name: name, bytes: sz))
                    unreadable.formUnion(scan.unreadable)
                    if sz >= 20 * 1024 * 1024 {
                        found.append(DevCacheItem(name: name, url: url, size: sz, note: note, safeToTrash: safe))
                    }
                    lock.unlock()
                    group.leave()
                }
            }
            group.wait()
            found.sort { $0.size > $1.size }
            coverage.unreadable.formUnion(unreadable)
            guard control.checkpoint() else { return }
            DispatchQueue.main.async {
                guard self.spaceControl === control else { return }
                self.devCaches = found
                self.recordSpaceScan(.caches, coverage: coverage, items: measured)
                self.scanningDevCaches = false
                if !self.scanningSpace && self.spacePaused { self.spacePaused = false; control.setPaused(false) }
            }
        }
    }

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
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let capacity = DiskSpace.current()
            let access = Inventory.hasFullDiskAccess()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.initialProbePending else { return }
                self.disk = capacity
                self.fullDiskAccess = access
                self.initialProbePending = false
            }
        }
    }

    // A cached inventory is sufficient for the home summary. Storage and
    // software pages request fresh measurements when opened.
    func scheduleInitialInventory() {
        snapshotQueue.async { [weak self] in
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self, self.apps.isEmpty, self.appScanDate == nil,
                      !self.scanning, !self.scanMeter.cancelled else { return }
                self.scan()
            }
        }
    }

    func loadSnapshot() {
        let url = Inventory.snapshotURL
        snapshotQueue.async { [weak self] in
            guard let data = try? Data(contentsOf: url),
                  let cached = try? JSONDecoder().decode([AppInfo].self, from: data) else { return }
            let existing = cached
                .filter { FileManager.default.fileExists(atPath: $0.path.path) }
                .sorted { $0.size > $1.size }
            guard !existing.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, self.apps.isEmpty else { return }
                self.apps = existing
                self.scanMeter.noteCached()
            }
        }
    }

    private let snapshotQueue = DispatchQueue(label: "MacLens.inventory.snapshots", qos: .utility)

    private func saveSnapshot(_ apps: [AppInfo]) {
        let url = Inventory.snapshotURL
        snapshotQueue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(apps) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    func recheckFullDiskAccess() {
        initialProbePending = false
        disk = DiskSpace.current()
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
        launchItems.filter { Self.launchMatches($0, app: app) }
    }

    static func launchMatches(_ item: LaunchItem, app: AppInfo) -> Bool {
        if launchPathMatches(item, app: app) { return true }
        guard let id = app.softwareGroupID, id.count >= 6 else { return false }
        let label = item.label.lowercased()
        return label == id || label.hasPrefix(id + ".")
    }

    private static func launchPathMatches(_ item: LaunchItem, app: AppInfo) -> Bool {
        ([item.program] + item.arguments).contains {
            guard $0.hasPrefix("/") else { return false }
            let path = URL(fileURLWithPath: $0).standardizedFileURL.path
            return path == app.path.path || path.hasPrefix(app.path.path + "/")
        }
    }

    func linkedApp(for item: LaunchItem) -> AppInfo? {
        if let match = apps.first(where: { Self.launchPathMatches(item, app: $0) }) { return match }
        let matches = apps.filter { Self.launchMatches(item, app: $0) }
        return matches.count == 1 ? matches.first : nil
    }

    func softwareCopies(of app: AppInfo) -> [AppInfo] {
        guard let id = app.softwareGroupID else { return [] }
        return apps.filter { $0.id != app.id && $0.softwareGroupID == id }
    }

    func refreshSoftwareRunningPaths() {
        let paths = NSWorkspace.shared.runningApplications.compactMap(\.bundleURL)
            .map { ScanCoverage.canonical($0).path }
        softwareRunningPaths = Set(paths)
    }

    func enableSoftwareDiscovery() {
        refreshSoftwareRunningPaths()
        guard !softwareDiscoveryEnabled else { return }
        softwareDiscoveryEnabled = true
        refreshSoftwareDiscovery()
    }

    func setSoftwareRoot(_ url: URL, included: Bool) {
        let path = ScanCoverage.canonical(url).path
        var chosen = Set(softwareExtraRoots)
        if included { chosen.insert(path) } else { chosen.remove(path) }
        softwareExtraRoots = chosen.sorted()
        UserDefaults.standard.set(softwareExtraRoots, forKey: "softwareExtraRoots")
        refreshSoftwareDiscovery()
    }

    private func refreshSoftwareDiscovery() {
        if scanning {
            softwareRescanPending = true
        } else {
            scan(incremental: true)
        }
    }

    static func roots() -> [URL] {
        [URL(fileURLWithPath: "/Applications"), URL(fileURLWithPath: NSHomeDirectory() + "/Applications")]
    }

    private static func dataOwnerPaths(in apps: [AppInfo]) -> Set<String> {
        var owners: [String: AppInfo] = [:]
        var paths: Set<String> = []
        for app in apps {
            guard let groupID = app.softwareGroupID else {
                paths.insert(app.id)
                continue
            }
            let current = owners[groupID]
            let standard = SoftwareRegistry.isStandardAppLocation(app.path)
            let currentStandard = current.map { SoftwareRegistry.isStandardAppLocation($0.path) } ?? false
            if current == nil || (standard && !currentStandard)
                || (standard == currentStandard && app.id < (current?.id ?? "")) {
                owners[groupID] = app
            }
        }
        paths.formUnion(owners.values.map(\.id))
        return paths
    }

    func scan(includeSpaceSources: Bool = false, incremental: Bool = false) {
        guard !scanning else { return }
        initialProbePending = false
        let bundles = bundleIndex
        scanning = true
        scanMeter.begin()
        let control = scanMeter.control

        let expanded = softwareDiscoveryEnabled
        let extraRoots = softwareExtraRoots.map { URL(fileURLWithPath: $0) }
        let downloads = URL(fileURLWithPath: NSHomeDirectory() + "/Downloads")
        let roots = Inventory.roots() + extraRoots + (expanded ? [downloads] : [])
        let running = expanded ? NSWorkspace.shared.runningApplications.compactMap(\.bundleURL) : []
        DispatchQueue.global(qos: .userInitiated).async {
            let fda = Inventory.hasFullDiskAccess()
            let capacity = DiskSpace.current()
            DispatchQueue.main.async {
                if self.fullDiskAccess != fda { self.fullDiskAccess = fda }
                self.disk = capacity
            }
            let casks = Inventory.homebrewCaskIndex()
            let discovery = SoftwareRegistry.discover(roots: roots, requiredRoots: extraRoots, running: running)
            let paths = discovery.apps
            // Watch installation roots for new apps too. Avoid monitoring all of Downloads.
            let installationRoots = Inventory.roots().filter { FileManager.default.fileExists(atPath: $0.path) }
            let outside = paths.filter { app in
                !installationRoots.contains { app.path.hasPrefix($0.path + "/") }
            }
            bundles.prepare(installationRoots + outside, force: !incremental)
            let total = paths.count
            DispatchQueue.main.async {
                self.scanMeter.noteDiscovery(total: total)
            }

            // Stage 1: Parallel app bundle scanning. Progress stays on ScanMeter so
            // the app list is published once, after sizes are known.
            let s1Lock = NSLock()
            var found: [AppInfo] = []
            found.reserveCapacity(total)
            var doneCount = 0
            var lastPush = Date.distantPast
            let s1Group = DispatchGroup()
            let s1Sem = DispatchSemaphore(value: 2)

            for url in paths {
                guard control.checkpoint() else { break }
                s1Sem.wait()
                s1Group.enter()
                DispatchQueue.global(qos: .userInitiated).async {
                    var info = Inventory.readBundle(url, caskIndex: casks)
                    let bundleScan = bundles.measurement(url, control: control)
                    info.size = bundleScan.bytes
                    info.incompleteBundleScan = !bundleScan.unreadable.isEmpty
                    info.bundleAccessDenied = bundleScan.denied
                    s1Sem.signal()

                    s1Lock.lock()
                    found.append(info)
                    doneCount += 1
                    let now = Date()
                    let shouldPush = doneCount == total || now.timeIntervalSince(lastPush) >= 0.32
                    let curDone = doneCount
                    let name = info.name
                    if shouldPush { lastPush = now }
                    s1Lock.unlock()

                    if shouldPush {
                        DispatchQueue.main.async {
                            self.scanMeter.noteApp(done: curDone, total: total, name: name)
                        }
                    }
                    s1Group.leave()
                }
            }
            s1Group.wait()

            let sortedFound = found.sorted { $0.size > $1.size }
            DispatchQueue.main.async {
                self.scanMeter.noteAppsReady(total: total)
            }

            // Stage 2: Parallel leftover matching. Directory sizes are reused within the scan.
            let index = control.checkpoint() ? Inventory.libraryIndex() : []
            let dataOwners = Inventory.dataOwnerPaths(in: sortedFound)
            let sizes = DirectorySizeCache(control: control)
            let s2Lock = NSLock()
            var updatedApps = sortedFound
            var loDone = 0
            var lastS2Push = Date.distantPast
            let group = DispatchGroup()
            let sem = DispatchSemaphore(value: 2)
            for (idx, app) in sortedFound.enumerated() {
                guard control.checkpoint() else { break }
                sem.wait()
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    let leftovers = dataOwners.contains(app.id)
                        ? Inventory.leftovers(for: app, index: index, fda: fda, sizes: sizes)
                        : []
                    sem.signal()

                    s2Lock.lock()
                    updatedApps[idx].leftovers = leftovers
                    loDone += 1
                    let now = Date()
                    let shouldPush = loDone == sortedFound.count || now.timeIntervalSince(lastS2Push) >= 0.32
                    let curLo = loDone
                    if shouldPush { lastS2Push = now }
                    s2Lock.unlock()

                    if shouldPush {
                        DispatchQueue.main.async {
                            self.scanMeter.noteLeftovers(done: curLo, total: sortedFound.count, name: app.name)
                        }
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                if self.scanMeter.cancelled {
                    self.scanMeter.finishCancellation()
                    self.scanning = false
                    if self.softwareRescanPending {
                        self.softwareRescanPending = false
                        self.scan(incremental: true)
                    }
                    return
                }
                self.softwareCoverage = discovery.coverage
                self.softwareDownloads = discovery.downloads
                self.appScanDate = Date()
                self.apps = updatedApps
                self.scanning = false
                self.scanMeter.finish(count: updatedApps.count)
                self.saveSnapshot(self.apps)
                if self.sizeBaseline == nil && !self.apps.isEmpty {
                    self.resetSizeBaseline()
                }
                // Stagger secondary scans after main scan completes to avoid SSD I/O contention
                if includeSpaceSources {
                    if incremental { self.loadMissingSpaceSources() }
                    else { self.scanSpaceSources() }
                }
                if self.softwareRescanPending {
                    self.softwareRescanPending = false
                    self.scan(incremental: true)
                } else if self.orphans.isEmpty && !self.scanningOrphans {
                    self.scanOrphans()
                }
            }
        }
    }

    // MARK: - Homebrew Cask & Mach-O Arch detection

    static func homebrewCaskIndex() -> BrewCaskIndex {
        SoftwareRegistry.caskIndex(at: [URL(fileURLWithPath: "/opt/homebrew/Caskroom", isDirectory: true),
                                        URL(fileURLWithPath: "/usr/local/Caskroom", isDirectory: true)])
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
            sem.wait()
            group.enter()
            DispatchQueue.global(qos: .utility).async {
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
        initialProbePending = false
        disk = DiskSpace.current()
        let casks = Inventory.homebrewCaskIndex()
        let paths = SoftwareRegistry.discover(roots: Inventory.roots()).apps
        var found: [AppInfo] = []
        for url in paths {
            var info = Inventory.readBundle(url, caskIndex: casks)
            let bundleScan = Inventory.inventoryMeasurement(url)
            info.size = bundleScan.bytes
            info.incompleteBundleScan = !bundleScan.unreadable.isEmpty
            info.bundleAccessDenied = bundleScan.denied
            found.append(info)
        }
        found.sort { $0.size > $1.size }
        let fda = Inventory.hasFullDiskAccess()
        let index = Inventory.libraryIndex()
        let dataOwners = Inventory.dataOwnerPaths(in: found)
        let leftoverSizes = DirectorySizeCache()
        for i in found.indices where dataOwners.contains(found[i].id) {
            found[i].leftovers = Inventory.leftovers(for: found[i], index: index, fda: fda, sizes: leftoverSizes)
        }
        apps = found
        fullDiskAccess = fda
        scanMeter.finishSync(count: found.count)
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

    static func readBundle(_ url: URL, caskIndex: BrewCaskIndex = BrewCaskIndex()) -> AppInfo {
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
        let evidence = caskIndex.targets[url.path]
        let hasStoreReceipt = FileManager.default.fileExists(atPath: receiptPath)
        let source: InstallSource = hasStoreReceipt ? .appStore : (evidence == nil ? .manual : .homebrew)
        let possibleBrew = source == .manual
            && (caskIndex.possibleTargets.contains(fileBaseNorm) || caskIndex.possibleTargets.contains(nameNorm))
        return AppInfo(name: name, path: url, bundleID: bid, version: ver,
                       size: 0, lastUsed: last, isSystem: SoftwareRegistry.isProtected(url),
                       arch: arch, source: source, brewCask: evidence?.token,
                       softwareIdentity: SoftwarePathIdentity(url, directory: true),
                       downloadOrigin: SoftwareRegistry.downloadHost(for: url),
                       brewInstallation: source == .homebrew ? evidence : nil, possibleBrewInstall: possibleBrew)
    }

    /// Fast POSIX fts_open allocated-size walker (avoids ObjC URL & resourceValues overhead).
    static func directorySize(_ url: URL) -> Int64 {
        allocatedSize(url, recordingErrors: false).bytes
    }

    static func measureDirectory(_ url: URL, control: ScanControl? = nil) -> (bytes: Int64, unreadable: Set<String>) {
        let result = inventoryMeasurement(url, control: control)
        return (result.bytes, result.unreadable)
    }

    typealias Measurement = (bytes: Int64, unreadable: Set<String>, denied: Bool)

    static func inventoryMeasurement(_ url: URL, control: ScanControl? = nil) -> Measurement {
        allocatedSize(url, recordingErrors: true, control: control)
    }

    static func readIssues(_ apps: [AppInfo]) -> (denied: Int, other: Int) {
        var failed = Set<String>()
        var denied = Set<String>()
        for app in apps {
            if app.incompleteBundleScan == true {
                failed.insert(app.id)
                if app.bundleAccessDenied == true { denied.insert(app.id) }
            }
            for item in app.leftovers where item.restricted {
                failed.insert(item.id)
                if item.accessDenied == true { denied.insert(item.id) }
            }
        }
        return (denied.count, failed.count - denied.count)
    }

    private static func allocatedSize(_ url: URL, recordingErrors: Bool, control: ScanControl? = nil) -> Measurement {
        var denied = false
        let path = url.path
        var total: Int64 = 0
        var unreadable: Set<String> = []
        var links = FileLinkTracker()
        path.withCString { cstr in
            var cPaths: [UnsafeMutablePointer<CChar>?] = [strdup(cstr), nil]
            defer { free(cPaths[0]) }
            guard let fts = fts_open(&cPaths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else {
                denied = errno == EACCES || errno == EPERM
                if recordingErrors { unreadable.insert(path) }
                return
            }
            defer { fts_close(fts) }
            var visited = 0
            while let ent = fts_read(fts) {
                if visited % 256 == 0, let control, !control.checkpoint() {
                    unreadable.insert(path)
                    return
                }
                visited += 1
                switch Int32(ent.pointee.fts_info) {
                case FTS_F:
                    guard let st = ent.pointee.fts_statp, links.include(st.pointee) else { continue }
                    total += Int64(st.pointee.st_blocks) * 512
                case FTS_DNR, FTS_ERR, FTS_NS:
                    // A child may disappear while an app rotates its logs.
                    if ent.pointee.fts_level > 0 && ent.pointee.fts_errno == ENOENT { continue }
                    if ent.pointee.fts_errno == EACCES || ent.pointee.fts_errno == EPERM { denied = true }
                    if recordingErrors { unreadable.insert(String(cString: ent.pointee.fts_path)) }
                default:
                    break
                }
            }
        }

        return (total, unreadable, denied)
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

    static func leftovers(for app: AppInfo, index: [LibraryEntry], fda: Bool,
                          sizes: DirectorySizeCache? = nil) -> [Leftover] {
        let tokens = matchTokens(app)
        guard !tokens.isEmpty else { return [] }
        var picked: [URL] = []
        var seen = Set<String>()
        for ent in index {
            guard tokens.contains(where: { ent.norm.contains($0) }) else { continue }
            guard !seen.contains(ent.url.path) else { continue }
            if seen.contains(ent.url.deletingLastPathComponent().path) { continue }
            seen.insert(ent.url.path)
            picked.append(ent.url)
        }
        var out: [Leftover] = []
        for url in picked {
            let scan = sizes?.scan(url) ?? inventoryMeasurement(url)
            let size = scan.bytes
            if scan.unreadable.contains(url.path) {
                var info = stat()
                if lstat(url.path, &info) != 0 && errno == ENOENT { continue }
            }
            let restricted = !scan.unreadable.isEmpty
            guard size > 1024 * 512 || restricted else { continue }
            out.append(Leftover(id: url.path, url: url, size: size, restricted: restricted, accessDenied: scan.denied))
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
