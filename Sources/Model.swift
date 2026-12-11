import Foundation
import AppKit
import CoreServices

struct Leftover: Identifiable, Hashable {
    let id: String
    let url: URL
    var size: Int64
    var restricted: Bool = false
    var checked: Bool = true
    var name: String { url.lastPathComponent }
}

struct AppInfo: Identifiable, Hashable {
    var id: String { path.path }
    let name: String
    let path: URL
    let bundleID: String
    let version: String
    var size: Int64
    var lastUsed: Date?
    var isSystem: Bool
    var leftovers: [Leftover] = []
    var leftoverSize: Int64 { leftovers.reduce(0) { $0 + $1.size } }
}

enum LeftoverKind: String, CaseIterable {
    case app = "应用残留"
    case dev = "开发工具"
    case shared = "共享厂商"
    case unknown = "未分类"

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
    let scope: LaunchScope
    let runAtLoad: Bool
    let keepAlive: Bool
    var disabled: Bool
    var pid: Int32
    var cpu: Double
    var rss: Int64
    var canToggle: Bool { scope == .userAgent }
    var running: Bool { pid > 0 }
}

enum UsageBucket: Int { case recent, week, month, old, never }

func bucket(for date: Date?) -> UsageBucket {
    guard let d = date else { return .never }
    let days = Calendar.current.dateComponents([.day], from: d, to: Date()).day ?? 0
    if days <= 7 { return .recent }
    if days <= 30 { return .week }
    if days <= 60 { return .month }
    return .old
}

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

    private var ticker: Timer?
    private static let sizeLock = NSLock()
    private static var sizeCache: [String: Int64] = [:]

    static let libraryDirs = ["Application Support", "Caches", "Containers", "Group Containers",
                              "Preferences", "Saved Application State", "Application Scripts",
                              "HTTPStorages", "WebKit", "Logs"]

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

        DispatchQueue.global(qos: .userInitiated).async {
            var paths: [URL] = []
            for root in Inventory.roots() {
                let items = (try? FileManager.default.contentsOfDirectory(
                    at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
                paths.append(contentsOf: items.filter { $0.pathExtension == "app" })
            }
            paths.sort { $0.lastPathComponent < $1.lastPathComponent }
            let total = paths.count
            DispatchQueue.main.async { self.totalApps = total }

            var found: [AppInfo] = []
            for (i, url) in paths.enumerated() {
                var info = Inventory.readBundle(url)
                info.size = Inventory.directorySize(url)
                found.append(info)
                let snapshot = found.sorted { $0.size > $1.size }
                let done = i + 1
                let name = info.name
                DispatchQueue.main.async {
                    self.apps = snapshot
                    self.scannedApps = done
                    self.progress = total > 0 ? 0.45 * Double(done) / Double(total) : 0
                    self.status = name
                }
            }

            let index = Inventory.libraryIndex()
            let group = DispatchGroup()
            let sem = DispatchSemaphore(value: 8)
            for app in found {
                group.enter()
                DispatchQueue.global(qos: .utility).async {
                    sem.wait()
                    let leftovers = Inventory.leftovers(for: app, index: index, fda: fda)
                    sem.signal()
                    DispatchQueue.main.async {
                        if let idx = self.apps.firstIndex(where: { $0.id == app.id }) {
                            self.apps[idx].leftovers = leftovers
                        }
                        self.leftoverDone += 1
                        self.progress = 0.45 + 0.55 * Double(self.leftoverDone) / Double(max(found.count, 1))
                        self.status = app.name
                    }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                self.scanning = false
                self.progress = 1
                self.status = "完成"
                self.stopTicker()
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
                var program = d["Program"] as? String ?? ""
                if program.isEmpty, let args = d["ProgramArguments"] as? [String], let first = args.first {
                    program = first
                }
                let runAtLoad = (d["RunAtLoad"] as? Bool) ?? false
                let keepAlive = (d["KeepAlive"] as? Bool) ?? false
                let hit = procs[program] ?? procs[program.split(separator: "/").last.map(String.init) ?? ""]
                items.append(LaunchItem(label: label, plist: url, program: program, scope: scope,
                                        runAtLoad: runAtLoad, keepAlive: keepAlive,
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
        "pyinstaller", "electron-builder", "esbuild", "swiftpm", "node", "python"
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
        DispatchQueue.global(qos: .userInitiated).async {
            let items = Inventory.findOrphans(apps: apps) { name in
                DispatchQueue.main.async { self.orphanStatus = "检查 " + name }
            }
            DispatchQueue.main.async {
                self.orphans = items
                self.scanningOrphans = false
                self.orphanStatus = "完成 · \(items.count) 项"
            }
        }
    }

    static func findOrphans(apps: [AppInfo], progress: (String) -> Void) -> [OrphanItem] {
        let tokens = ownerTokens(apps)
        let lib = NSHomeDirectory() + "/Library"
        var out: [OrphanItem] = []
        for d in libraryDirs {
            let base = URL(fileURLWithPath: lib + "/" + d)
            guard let entries = try? FileManager.default.contentsOfDirectory(
                at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for e in entries {
                let low = e.lastPathComponent.lowercased()
                let norm = normalizeName(low)
                if low.hasPrefix("com.apple.") { continue }
                if tokens.contains(where: { norm.contains($0) }) { continue }
                let size = directorySize(e)
                guard size > 20 * 1024 * 1024 else { continue }
                progress(e.lastPathComponent)
                out.append(OrphanItem(url: e, size: size, kind: classify(low)))
            }
        }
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
        var paths: [URL] = []
        for root in Inventory.roots() {
            let items = (try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
            paths.append(contentsOf: items.filter { $0.pathExtension == "app" })
        }
        paths.sort { $0.lastPathComponent < $1.lastPathComponent }
        var found: [AppInfo] = []
        for url in paths {
            var info = Inventory.readBundle(url)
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

    static func readBundle(_ url: URL) -> AppInfo {
        let plistURL = url.appendingPathComponent("Contents/Info.plist")
        let dict = NSDictionary(contentsOf: plistURL) as? [String: Any] ?? [:]
        let name = (dict["CFBundleDisplayName"] as? String)
            ?? (dict["CFBundleName"] as? String)
            ?? url.deletingPathExtension().lastPathComponent
        let bid = (dict["CFBundleIdentifier"] as? String) ?? ""
        let ver = (dict["CFBundleShortVersionString"] as? String) ?? "?"
        var last: Date?
        if let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) {
            last = MDItemCopyAttribute(item, kMDItemLastUsedDate) as? Date
        }
        return AppInfo(name: name, path: url, bundleID: bid, version: ver,
                       size: 0, lastUsed: last, isSystem: url.path.hasPrefix("/System/"))
    }

    static func directorySize(_ url: URL) -> Int64 {
        sizeLock.lock()
        if let cached = sizeCache[url.path] {
            sizeLock.unlock()
            return cached
        }
        sizeLock.unlock()
        var total: Int64 = 0
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys,
                                                     options: [], errorHandler: { _, _ in true }) else { return 0 }
        for case let f as URL in e {
            guard let v = try? f.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isRegularFile == true {
                total += Int64(v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0)
            }
        }
        sizeLock.lock()
        sizeCache[url.path] = total
        sizeLock.unlock()
        return total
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
            let restricted = size == 0 && nested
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
        if app.bundleID.count >= 6 { t.insert(app.bundleID.lowercased()) }
        let stripped = app.name.lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: "-", with: "")
        if stripped.count >= 5 { t.insert(stripped) }
        for seg in app.bundleID.split(separator: ".") {
            let s = String(seg).lowercased()
            if s.count >= 5 && !["apple", "macos", "desktop", "public", "shared"].contains(s) { t.insert(s) }
        }
        return Array(t)
    }
}

struct RunningGroup: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    var cpu: Double
    var rss: Int64
    var procs: Int
}

struct RawGroup {
    let name: String
    let cpuTime: Double
    let rss: Int64
    let procs: Int
}

final class SystemMonitor: ObservableObject {
    @Published var groups: [RunningGroup] = []
    @Published var load1: Double = 0
    @Published var load5: Double = 0
    @Published var load15: Double = 0
    @Published var memUsed: Int64 = 0
    @Published var memTotal: Int64 = 0
    @Published var swapUsed: Int64 = 0
    @Published var swapTotal: Int64 = 0
    @Published var active = false

    private var timer: Timer?
    private var lastCPUTime: [String: Double] = [:]
    private var lastStamp = Date()

    func start() {
        guard !active else { return }
        active = true
        lastCPUTime = [:]
        lastStamp = Date()
        tick()
        let configured = UserDefaults.standard.double(forKey: "monitorInterval")
        let interval = configured > 0.3 ? configured : 2.5
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in self.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        active = false
    }

    func tick() {
        DispatchQueue.global(qos: .utility).async {
            let (raw, load, mem, swap) = SystemMonitor.sampleRaw()
            let now = Date()
            DispatchQueue.main.async {
                let dt = max(now.timeIntervalSince(self.lastStamp), 0.5)
                var out: [RunningGroup] = []
                for (path, g) in raw {
                    let prev = self.lastCPUTime[path] ?? g.cpuTime
                    let cpu = max(0, min((g.cpuTime - prev) / dt * 100, 800))
                    out.append(RunningGroup(path: path, name: g.name, cpu: cpu, rss: g.rss, procs: g.procs))
                }
                self.lastCPUTime = raw.mapValues { $0.cpuTime }
                self.lastStamp = now
                self.groups = out
                    .filter { $0.cpu >= 0.4 || $0.rss >= 80 * 1024 * 1024 }
                    .sorted { $0.cpu > $1.cpu }
                self.load1 = load.0
                self.load5 = load.1
                self.load15 = load.2
                self.memUsed = mem.0
                self.memTotal = mem.1
                self.swapUsed = swap.0
                self.swapTotal = swap.1
            }
        }
    }

    static func appBundlePath(_ comm: String) -> String? {
        guard let r = comm.range(of: ".app/") else { return nil }
        return String(comm[comm.startIndex..<r.lowerBound]) + ".app"
    }

    static func parseMB(_ s: String) -> Int64 {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("G") { return Int64((Double(t.dropLast()) ?? 0) * 1024 * 1024 * 1024) }
        if t.hasSuffix("M") { return Int64((Double(t.dropLast()) ?? 0) * 1024 * 1024) }
        if t.hasSuffix("K") { return Int64((Double(t.dropLast()) ?? 0) * 1024) }
        return Int64(Double(t) ?? 0)
    }

    static func parseCPUTime(_ s: String) -> Double {
        let parts = s.split(separator: ":").map { Double($0) ?? 0 }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return parts.first ?? 0
    }

    static func sampleRaw() -> ([String: RawGroup], (Double, Double, Double), (Int64, Int64), (Int64, Int64)) {
        let out = Inventory.run("/bin/ps", ["-axo", "pid=,time=,rss=,comm="])
        var map: [String: RawGroup] = [:]
        for line in out.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let rss = Int64(parts[2]) else { continue }
            let comm = String(parts[3])
            guard let path = appBundlePath(comm) else { continue }
            let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            let cpuTime = parseCPUTime(String(parts[1]))
            let prev = map[path]
            map[path] = RawGroup(name: name,
                                 cpuTime: (prev?.cpuTime ?? 0) + cpuTime,
                                 rss: (prev?.rss ?? 0) + rss * 1024,
                                 procs: (prev?.procs ?? 0) + 1)
        }

        var load = (0.0, 0.0, 0.0)
        let loadStr = Inventory.run("/bin/sysctl", ["-n", "vm.loadavg"])
        let nums = loadStr.split(whereSeparator: { !"0123456789.".contains($0) }).compactMap { Double($0) }
        if nums.count >= 3 { load = (nums[0], nums[1], nums[2]) }

        let pageSize = Int64(16384)
        let vm = Inventory.run("/usr/bin/vm_stat", [])
        var activePages = 0.0
        var wiredPages = 0.0
        var compressed = 0.0
        for line in vm.split(separator: "\n") {
            let parts = line.split(separator: ":")
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let raw = parts[1].trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".", with: "")
            let value = Double(raw) ?? 0
            if key == "Pages active" { activePages = value }
            if key == "Pages wired down" { wiredPages = value }
            if key == "Pages occupied by compressor" { compressed = value }
        }
        let total = Int64(ProcessInfo.processInfo.physicalMemory)
        let used = Int64((activePages + wiredPages + compressed) * Double(pageSize))

        var swap = (Int64(0), Int64(0))
        let swapStr = Inventory.run("/bin/sysctl", ["-n", "vm.swapusage"])
        let tokens = swapStr.replacingOccurrences(of: "=", with: " ").split(separator: " ")
        var pending: String?
        for tk in tokens {
            if tk == "total" { pending = "total"; continue }
            if tk == "used" { pending = "used"; continue }
            if let p = pending {
                let mb = parseMB(String(tk))
                if p == "total" { swap.0 = mb }
                if p == "used" { swap.1 = mb }
                pending = nil
            }
        }
        return (map, load, (used, total), (swap.1, swap.0))
    }
}

enum Trash {
    @discardableResult
    static func moveToTrash(_ urls: [URL]) -> (ok: Int, failed: Int) {
        var ok = 0, failed = 0
        for u in urls {
            do {
                try FileManager.default.trashItem(at: u, resultingItemURL: nil)
                ok += 1
            } catch {
                failed += 1
            }
        }
        return (ok, failed)
    }
}

func humanSize(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 MB" }
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowedUnits = bytes >= 1_000_000_000 ? [.useGB] : [.useMB]
    return f.string(fromByteCount: bytes)
}
