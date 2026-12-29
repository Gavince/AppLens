import Darwin
import Foundation

@main
struct InventoryScanTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("InventoryScanTests-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let cacheDir = root.appendingPathComponent("Caches/DemoApp")
        try fm.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try Data(repeating: 7, count: 600_000).write(to: cacheDir.appendingPathComponent("blob.bin"))
        let otherDir = root.appendingPathComponent("Caches/OtherTool")
        try fm.createDirectory(at: otherDir, withIntermediateDirectories: true)
        try Data(repeating: 3, count: 600_000).write(to: otherDir.appendingPathComponent("blob.bin"))

        let app = AppInfo(
            name: "DemoApp",
            path: root.appendingPathComponent("DemoApp.app"),
            bundleID: "com.example.demoapp",
            version: "1",
            size: 1,
            lastUsed: nil,
            isSystem: false
        )
        let index = [
            Inventory.LibraryEntry(url: cacheDir, norm: Inventory.normalizeName(cacheDir.lastPathComponent), nested: false),
            Inventory.LibraryEntry(url: otherDir, norm: Inventory.normalizeName(otherDir.lastPathComponent), nested: false),
        ]
        let hits = Inventory.leftovers(for: app, index: index, fda: true)
        precondition(hits.map(\.url.lastPathComponent) == ["DemoApp"])
        precondition(hits[0].size >= 600_000)

        let cache = DirectorySizeCache()
        let first = cache.scan(cacheDir).bytes
        precondition(first >= 600_000)
        try Data(repeating: 9, count: 600_000).write(to: cacheDir.appendingPathComponent("more.bin"))
        let third = cache.scan(cacheDir).bytes
        precondition(third > first)
        let missing = root.appendingPathComponent("missing")
        precondition(cache.scan(missing).unreadable.contains(missing.path))

        let nested = cacheDir.appendingPathComponent("nested")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        let original = nested.appendingPathComponent("original")
        try Data(repeating: 1, count: 1048576).write(to: original)
        let before = cache.scan(cacheDir).bytes
        try fm.linkItem(at: original, to: cacheDir.appendingPathComponent("alias"))
        try fm.createSymbolicLink(at: nested.appendingPathComponent("loop"), withDestinationURL: cacheDir)
        precondition(Inventory.measureDirectory(cacheDir).bytes == before)
        try Data(repeating: 2, count: 2097152).write(to: original)
        let after = cache.scan(cacheDir).bytes
        precondition(after > before && after == Inventory.directorySize(cacheDir))
        precondition(after == third + Inventory.directorySize(original))

        let empty = root.appendingPathComponent("Containers/DemoApp")
        try fm.createDirectory(at: empty, withIntermediateDirectories: true)
        let nestedEntry = Inventory.LibraryEntry(url: empty, norm: "demoapp", nested: true)
        precondition(Inventory.leftovers(for: app, index: [nestedEntry], fda: false).isEmpty)
        try fm.removeItem(at: empty)
        precondition(Inventory.leftovers(for: app, index: [nestedEntry], fda: true).isEmpty)

        var sample = app
        sample.leftovers = hits
        sample.leftovers[0].restricted = true
        sample.leftovers[0].accessDenied = true
        let issues = Inventory.readIssues([sample, sample])
        precondition(issues.denied == 1 && issues.other == 0)
        sample.leftovers = hits
        precondition(Inventory.afterRemovingCaches([cacheDir.path], from: [sample])?.first?.leftovers.isEmpty == true)
        precondition(Inventory.afterRemovingCaches([cacheDir.path + "2"], from: [sample])?.first?.leftovers == hits)
        precondition(Inventory.afterRemovingCaches([nested.path], from: [sample]) == nil)

        let meter = ScanMeter()
        meter.begin()
        meter.togglePause()
        let control = meter.control
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            precondition(!control.checkpoint())
            done.signal()
        }
        precondition(done.wait(timeout: .now() + 0.05) == .timedOut)
        meter.cancel()
        precondition(done.wait(timeout: .now() + 2) == .success)
        precondition(Inventory.measureDirectory(cacheDir, control: control).bytes == 0)
        meter.finishCancellation()
        precondition(!meter.scanning && meter.cancelled)
        meter.begin()
        meter.togglePause()
        meter.togglePause()
        precondition(!meter.paused && !meter.cancelled && meter.control.checkpoint())
        meter.finish(count: 0)
        meter.begin()
        precondition(meter.scanning && meter.progress == 0 && meter.status == "定位 App…")
        meter.noteDiscovery(total: 4)
        meter.noteApp(done: 2, total: 4, name: "DemoApp")
        precondition(meter.scannedApps == 2 && meter.totalApps == 4 && abs(meter.progress - 0.225) < 0.000_001)
        meter.noteLeftovers(done: 2, total: 4, name: "DemoApp")
        precondition(meter.leftoverDone == 2 && abs(meter.progress - 0.725) < 0.000_001)
        meter.finish(count: 4)
        precondition(!meter.scanning && meter.progress == 1 && meter.status == "完成")

        print("Inventory scan fixtures passed")
    }
}
