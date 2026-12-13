import Foundation

enum SpaceSource: String, Codable, CaseIterable, Identifiable {
    case projects, caches, models

    var id: Self { self }

    var title: String {
        switch self {
        case .projects: return "项目依赖与构建"
        case .caches: return "开发工具缓存"
        case .models: return "本地模型与数据集"
        }
    }
}

struct ScanCoverage: Codable {
    var roots: [String]
    var scanned: Set<String> = []
    var missing: Set<String> = []
    var unreadable: Set<String> = []

    init(_ urls: [URL]) {
        roots = Array(Set(urls.map(\.path))).sorted()
    }

    static func canonical(_ url: URL) -> URL {
        guard let resolved = realpath(url.path, nil) else { return url.standardizedFileURL }
        defer { free(resolved) }
        return URL(fileURLWithPath: String(cString: resolved))
    }

    mutating func contents(_ url: URL, keys: [URLResourceKey] = [],
                           options: FileManager.DirectoryEnumerationOptions = [],
                           expected: Bool = false) -> [URL]? {
        do {
            let entries = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: keys, options: options)
            if roots.contains(url.path) { scanned.insert(url.path) }
            return entries
        } catch {
            let error = error as NSError
            if !expected && Self.isMissing(error) {
                if roots.contains(url.path) { missing.insert(url.path) }
            } else {
                unreadable.insert(url.path)
            }
            return nil
        }
    }

    static func isMissing(_ error: NSError) -> Bool {
        (error.domain == NSCocoaErrorDomain && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code))
            || (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT))
    }

    func permitsComparison(of path: String) -> Bool {
        if unreadable.contains(where: {
            path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/")
        }) { return false }
        return roots.contains { root in
            (scanned.contains(root) || missing.contains(root))
                && (path == root || path.hasPrefix(root + "/") || root == "/")
        }
    }
}

struct SpaceScanItem: Codable {
    let path: String
    let name: String
    let bytes: Int64
}

struct SpaceChange: Identifiable {
    let source: SpaceSource
    let item: SpaceScanItem
    let bytes: Int64
    let from: Date
    let to: Date

    var id: String { source.rawValue + ":" + item.path }
}

struct SpaceScan: Codable {
    let source: SpaceSource
    let date: Date
    let coverage: ScanCoverage
    let items: [SpaceScanItem]

    func changes(since previous: Self) -> [SpaceChange] {
        guard source == previous.source, coverage.roots == previous.coverage.roots else { return [] }
        let before = Dictionary(previous.items.map { ($0.path, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        let after = Dictionary(items.map { ($0.path, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        return Set(before.keys).union(after.keys).compactMap { path in
            guard coverage.permitsComparison(of: path), previous.coverage.permitsComparison(of: path),
                  let item = after[path] ?? before[path] else { return nil }
            let delta = (after[path]?.bytes ?? 0) - (before[path]?.bytes ?? 0)
            guard abs(delta) >= 10 * 1024 * 1024 else { return nil }
            return SpaceChange(source: source, item: item, bytes: delta, from: previous.date, to: date)
        }
        .sorted { abs($0.bytes) > abs($1.bytes) }
    }
}

enum SpaceHistoryStore {
    private static let io = DispatchQueue(label: "com.gavince.applens.space-history")
    private static var cached: [SpaceScan]?
    private static var url: URL {
        URL.applicationSupportDirectory.appendingPathComponent("com.gavince.applens/space-history.json")
    }

    private static func read() -> [SpaceScan] {
        if let cached { return cached }
        guard let data = try? Data(contentsOf: url),
              let history = try? JSONDecoder().decode([SpaceScan].self, from: data) else { return [] }
        return history
    }

    static func load() -> [SpaceScan] {
        io.sync { read() }
    }

    static func append(_ scan: SpaceScan, completion: @escaping ([SpaceScan]) -> Void) {
        io.async {
            var history = read()
            history.append(scan)
            let limited = retainedScans(history)
            cached = limited
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try JSONEncoder().encode(limited).write(to: url, options: .atomic)
            } catch {
                NSLog("AppLens could not save storage scan history: %@", error.localizedDescription)
            }
            DispatchQueue.main.async { completion(limited) }
        }
    }

    static func retainedScans(_ history: [SpaceScan], calendar: Calendar = .current) -> [SpaceScan] {
        SpaceSource.allCases.flatMap { source in
            let scans = history.filter { $0.source == source }.sorted { $0.date < $1.date }
            var days: Set<Date> = []
            let recent = scans.suffix(6)
            for scan in recent { days.insert(calendar.startOfDay(for: scan.date)) }
            let older = scans.dropLast(recent.count).reversed().filter {
                days.insert(calendar.startOfDay(for: $0.date)).inserted
            }
            return Array(older.prefix(14)) + recent
        }.sorted { $0.date < $1.date }
    }
}
