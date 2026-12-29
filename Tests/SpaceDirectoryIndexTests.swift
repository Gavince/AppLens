import Foundation

@main
struct SpaceDirectoryIndexTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let a = root.appendingPathComponent("a")
        let b = root.appendingPathComponent("ab")
        let nested = a.appendingPathComponent("nested")
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: b, withIntermediateDirectories: true)
        let file = nested.appendingPathComponent("demo")
        try Data(repeating: 1, count: 65536).write(to: file)
        let index = SpaceDirectoryIndex()
        let control = ScanControl()
        var calls = 0
        func size(_ url: URL) -> Int64 {
            index.measure(url, control: control) { path, token in
                calls += 1
                return Inventory.measureDirectory(path, control: token)
            }.bytes
        }
        index.prepare([root], force: false)
        // Drain creation events before measuring reuse.
        Thread.sleep(forTimeInterval: 0.8)
        index.prepare([root], force: false)
        let before = size(a)
        _ = size(b)
        index.prepare([root], force: false)
        _ = size(a)
        _ = size(b)
        let monitored = calls == 2
        try Data(repeating: 2, count: 524288).write(to: file)
        for _ in 0..<30 where monitored && !index.needsRefresh { Thread.sleep(forTimeInterval: 0.1) }
        index.prepare([root], force: false)
        let after = size(a)
        _ = size(b)
        precondition(after > before && after == Inventory.directorySize(a))
        if monitored { precondition(calls == 3) }
        let prior = calls
        index.prepare([root], force: true)
        _ = size(b)
        precondition(calls == prior + 1)
        index.prepare([root], force: true)
        let stopped = ScanControl()
        let partial = index.measurement(a, control: stopped) { _,_ in
            stopped.cancel()
            return (1, [], false)
        }
        precondition(partial.bytes == 1)
        let denied = index.measurement(a, control: control) { _,_ in (2, [], true) }
        precondition(denied.denied)
        let valid = index.measurement(a, control: control) { _,_ in (3, [], false) }
        precondition(valid.bytes == 3)
        print("Directory index passed, monitored: \(monitored)")
    }
}
