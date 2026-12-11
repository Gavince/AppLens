import Foundation
import AppKit

// MARK: - Icon Cache

enum IconCache {
    private static let cache = NSCache<NSString, NSImage>()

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
        let avail: Int64
        if let imp = vals.volumeAvailableCapacityForImportantUsage, imp > 0 {
            avail = imp
        } else {
            avail = Int64(vals.volumeAvailableCapacity ?? 0)
        }
        return DiskSpace(total: total, available: avail)
    }
}

// MARK: - Cleanup History & Ignore Lists

struct CleanupRecord: Identifiable, Codable, Hashable {
    let id: UUID
    let date: Date
    let title: String
    let itemCount: Int
    let bytes: Int64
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

    static func record(title: String, itemCount: Int, bytes: Int64) {
        guard itemCount > 0 else { return }
        var list = loadRecords()
        list.insert(CleanupRecord(id: UUID(), date: Date(), title: title, itemCount: itemCount, bytes: bytes), at: 0)
        if list.count > 50 { list = Array(list.prefix(50)) }
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: recordsKey)
        }
        let newTotal = totalReclaimedBytes() + max(0, bytes)
        UserDefaults.standard.set(newTotal, forKey: totalBytesKey)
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
