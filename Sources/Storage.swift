import Foundation
import AppKit

// MARK: - Icon Cache

enum IconCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 256
        return cache
    }()

    static func icon(forPath path: String) -> NSImage {
        let key = path as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(img, forKey: key)
        return img
    }
}

// MARK: - Disk Space

struct DiskSpace {
    let total: Int64
    let available: Int64
    var free: Int64? = nil

    static func capacity(total: Int64, free: Int64?, important: Int64?) -> DiskSpace {
        guard total > 0 else { return DiskSpace(total: 0, available: 0) }
        let validFree = free.flatMap { (0...total).contains($0) ? $0 : nil }
        let estimate = important.flatMap { (1...total).contains($0) ? $0 : nil }
        guard let available = estimate ?? validFree else { return DiskSpace(total: 0, available: 0) }
        return DiskSpace(total: total, available: max(available, validFree ?? 0), free: validFree)
    }
    var used: Int64 { max(0, total - available) }
    var usedRatio: Double { total > 0 ? Double(used) / Double(total) : 0 }

    static func current() -> DiskSpace {
        let url = URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let vals = try? url.resourceValues(forKeys: keys) else {
            return DiskSpace(total: 0, available: 0)
        }
        let total = Int64(vals.volumeTotalCapacity ?? 0)
        return capacity(total: total, free: vals.volumeAvailableCapacity.map { Int64($0) },
                        important: vals.volumeAvailableCapacityForImportantUsage)
    }
}

// MARK: - Cleanup History & Ignore Lists

struct TrashedEntry: Codable, Hashable {
    let originalPath: String
    let trashedPath: String
    var bytes: Int64? = nil
}

struct CleanupVolumeSpace: Codable, Hashable, Identifiable {
    let path: String
    let name: String
    let available: Int64

    var id: String { path }
}

struct CleanupRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let date: Date
    let title: String
    let itemCount: Int
    let bytes: Int64
    var entries: [TrashedEntry]? = nil
    var restored: Bool? = nil
    var restoredItemCount: Int? = nil
    var volumeSpace: [CleanupVolumeSpace]? = nil

    var canRestore: Bool {
        guard restored != true, let entries = entries, !entries.isEmpty else { return false }
        return entries.contains { FileManager.default.fileExists(atPath: $0.trashedPath) }
    }
}

enum CleanupHistoryStore {
    private static let recordsKey = "cleanupHistoryRecords"
    private static let totalBytesKey = "cleanupTotalReclaimedBytes"

    static func loadRecords() -> [CleanupRecord] {
        guard let data = UserDefaults.standard.data(forKey: recordsKey),
              let list = try? JSONDecoder().decode([CleanupRecord].self, from: data) else { return [] }
        return list
    }

    static func totalReclaimedBytes() -> Int64 {
        Int64(UserDefaults.standard.object(forKey: totalBytesKey) as? Int64
              ?? Int64(UserDefaults.standard.integer(forKey: totalBytesKey)))
    }

    @discardableResult
    static func record(title: String, itemCount: Int, bytes: Int64, entries: [TrashedEntry] = [],
                       volumeSpace: [CleanupVolumeSpace] = []) -> UUID? {
        guard itemCount > 0 else { return nil }
        var list = loadRecords()
        let id = UUID()
        list.insert(CleanupRecord(id: id, date: Date(), title: title, itemCount: itemCount, bytes: bytes,
                                  entries: entries.isEmpty ? nil : entries, restored: false,
                                  volumeSpace: volumeSpace.isEmpty ? nil : volumeSpace), at: 0)
        if list.count > 50 { list = Array(list.prefix(50)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: recordsKey)
        }
        let newTotal = totalReclaimedBytes() + max(0, bytes)
        UserDefaults.standard.set(newTotal, forKey: totalBytesKey)
        return id
    }

    static func recordRestore(id: UUID, result: Trash.RestoreResult) {
        var list = loadRecords()
        guard !result.restored.isEmpty,
              let idx = list.firstIndex(where: { $0.id == id && $0.restored != true }) else { return }
        let record = list[idx]
        let restored = Set(result.restored)
        let pending = record.entries ?? []
        let completed = pending.filter { restored.contains($0) }
        guard !completed.isEmpty else { return }
        let remaining = pending.filter { !restored.contains($0) }
        list[idx].entries = remaining
        list[idx].restored = remaining.isEmpty
        list[idx].restoredItemCount = (record.restoredItemCount ?? 0) + completed.count

        // Legacy records only have a batch total. Apply it once the last item is restored.
        let bytes = completed.allSatisfy { $0.bytes != nil }
            ? completed.reduce(0) { $0 + ($1.bytes ?? 0) }
            : (remaining.isEmpty ? record.bytes : 0)
        guard let data = try? JSONEncoder().encode(list) else { return }
        UserDefaults.standard.set(data, forKey: recordsKey)
        UserDefaults.standard.set(max(0, totalReclaimedBytes() - bytes), forKey: totalBytesKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: recordsKey)
    }
}

enum IgnoreStore {
    static let orphansKey = "ignoredOrphanPaths"
    static let suggestionsKey = "ignoredSuggestionIDs"

    static func ignoredOrphans() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: orphansKey) ?? [])
    }

    static func addIgnoredOrphan(_ path: String) {
        var set = ignoredOrphans()
        set.insert(path)
        UserDefaults.standard.set(Array(set).sorted(), forKey: orphansKey)
    }

    static func clearIgnoredOrphans() {
        UserDefaults.standard.removeObject(forKey: orphansKey)
    }

    static func ignoredSuggestions() -> Set<String> {
        Set(UserDefaults.standard.stringArray(forKey: suggestionsKey) ?? [])
    }

    static func addIgnoredSuggestion(_ id: String) {
        var set = ignoredSuggestions()
        set.insert(id)
        UserDefaults.standard.set(Array(set).sorted(), forKey: suggestionsKey)
    }

    static func clearIgnoredSuggestions() {
        UserDefaults.standard.removeObject(forKey: suggestionsKey)
    }
}

// MARK: - Size Baseline (Space Growth Tracking)

struct SizeBaseline: Codable {
    let date: Date
    let appTotals: [String: Int64]
}

struct AppGrowthItem: Identifiable, Hashable {
    var id: String { app.id }
    let app: AppInfo
    let deltaBytes: Int64
}

enum SizeBaselineStore {
    private static var url: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Caches")
        return base.appendingPathComponent("com.gavince.applens/size_baseline.json")
    }

    static func load() -> SizeBaseline? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SizeBaseline.self, from: data)
    }

    static func save(apps: [AppInfo]) {
        var map: [String: Int64] = [:]
        for a in apps { map[a.id] = a.size + a.leftoverSize }
        let baseline = SizeBaseline(date: Date(), appTotals: map)
        DispatchQueue.global(qos: .utility).async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                     withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(baseline) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}

// MARK: - Native Notifications

enum SystemNotifier {
    static func notify(title: String, body: String) {
        let safeTitle = title.replacingOccurrences(of: "\"", with: "'")
        let safeBody = body.replacingOccurrences(of: "\"", with: "'")
        let script = "display notification \"\(safeBody)\" with title \"\(safeTitle)\""
        DispatchQueue.global(qos: .utility).async {
            _ = Inventory.run("/usr/bin/osascript", ["-e", script])
        }
    }
}

// MARK: - Trash & Formatting

enum Trash {
    struct Result {
        let ok: Int
        let failed: Int
        let bytes: Int64
        let entries: [TrashedEntry]
        let volumeSpace: [CleanupVolumeSpace]

        static let empty = Result(ok: 0, failed: 0, bytes: 0, entries: [], volumeSpace: [])

        func combined(with next: Result) -> Result {
            let volumes = Dictionary((volumeSpace + next.volumeSpace).map { ($0.path, $0) },
                                     uniquingKeysWith: { _, latest in latest })
            return Result(ok: ok + next.ok, failed: failed + next.failed, bytes: bytes + next.bytes,
                          entries: entries + next.entries, volumeSpace: volumes.values.sorted { $0.path < $1.path })
        }
    }

    struct RestoreResult {
        let restored: [TrashedEntry]
        let failed: Int
    }

    @discardableResult
    static func moveToTrash(_ targets: [(url: URL, bytes: Int64)],
                            fileManager: FileManager = .default,
                            validating isValid: (URL) -> Bool = { _ in true }) -> Result {
        var ok = 0, failed = 0
        var bytes: Int64 = 0
        var entries: [TrashedEntry] = []
        var volumes: Set<URL> = []
        var seen = Set<String>()
        // Move parent directories first so nested selections are counted only once.
        let ordered = targets.sorted { $0.url.pathComponents.count < $1.url.pathComponents.count }
        var movedDirectories = Set<String>()
        for target in ordered {
            let u = target.url.standardizedFileURL
            guard seen.insert(u.path).inserted else { continue }
            var parent = u.deletingLastPathComponent()
            var covered = false
            while parent.path != "/" && !parent.path.isEmpty {
                if movedDirectories.contains(parent.path) {
                    covered = true
                    break
                }
                parent.deleteLastPathComponent()
            }
            if covered { continue }
            guard isValid(u) else {
                failed += 1
                continue
            }
            var trashed: NSURL?
            do {
                let values = try? u.resourceValues(forKeys: [.isDirectoryKey, .volumeURLKey])
                try fileManager.trashItem(at: u, resultingItemURL: &trashed)
                ok += 1
                let size = max(0, target.bytes)
                bytes += size
                if values?.isDirectory == true { movedDirectories.insert(u.path) }
                if let volume = values?.allValues[.volumeURLKey] as? URL { volumes.insert(volume) }
                if let tp = trashed?.path {
                    entries.append(TrashedEntry(originalPath: u.path, trashedPath: tp, bytes: size))
                }
            } catch {
                failed += 1
            }
        }
        let space = volumes.sorted { $0.path < $1.path }.compactMap { volume -> CleanupVolumeSpace? in
            let fresh = URL(fileURLWithPath: volume.path)
            guard let values = try? fresh.resourceValues(forKeys: [.volumeNameKey, .volumeAvailableCapacityKey]),
                  let available = values.volumeAvailableCapacity else { return nil }
            return CleanupVolumeSpace(path: volume.path, name: values.volumeName ?? volume.path,
                                      available: Int64(available))
        }
        return Result(ok: ok, failed: failed, bytes: bytes, entries: entries, volumeSpace: space)
    }

    static func restore(_ entries: [TrashedEntry]) -> RestoreResult {
        var restored: [TrashedEntry] = []
        var failed = 0
        let fm = FileManager.default
        for e in entries {
            guard fm.fileExists(atPath: e.trashedPath) else {
                failed += 1
                continue
            }
            let destURL = URL(fileURLWithPath: e.originalPath)
            let parentURL = destURL.deletingLastPathComponent()
            do {
                if !fm.fileExists(atPath: parentURL.path) {
                    try fm.createDirectory(at: parentURL, withIntermediateDirectories: true)
                }
                if fm.fileExists(atPath: e.originalPath) {
                    failed += 1
                    continue
                }
                try fm.moveItem(atPath: e.trashedPath, toPath: e.originalPath)
                restored.append(e)
            } catch {
                failed += 1
            }
        }
        return RestoreResult(restored: restored, failed: failed)
    }
}

func humanSize(_ bytes: Int64) -> String {
    if bytes <= 0 { return "0 MB" }
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowedUnits = bytes >= 1_000_000_000 ? [.useGB] : [.useMB]
    return f.string(fromByteCount: bytes)
}
