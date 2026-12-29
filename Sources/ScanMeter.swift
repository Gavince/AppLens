import Combine
import Foundation

final class ScanControl: @unchecked Sendable {
    private let condition = NSCondition()
    private var paused = false
    private var stopped = false

    func setPaused(_ value: Bool) {
        condition.lock()
        paused = value
        condition.broadcast()
        condition.unlock()
    }

    func cancel() {
        condition.lock()
        stopped = true
        condition.broadcast()
        condition.unlock()
    }

    // Only call from background workers. Cancellation wakes paused workers.
    func checkpoint() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        while paused && !stopped { condition.wait() }
        return !stopped
    }
}

final class ScanMeter: ObservableObject {
    @Published private(set) var scanning = false
    @Published private(set) var status = "准备中"
    @Published private(set) var progress: Double = 0
    @Published private(set) var scannedApps = 0
    @Published private(set) var totalApps = 0
    @Published private(set) var leftoverDone = 0
    @Published private(set) var elapsed: TimeInterval = 0
    private var ticker: Timer?
    private var startedAt = Date()

    @Published private(set) var paused = false
    @Published private(set) var cancelled = false
    private(set) var control = ScanControl()

    func togglePause() {
        guard scanning && !cancelled else { return }
        paused.toggle()
        control.setPaused(paused)
    }

    func cancel() {
        guard scanning else { return }
        cancelled = true
        paused = false
        control.cancel()
    }

    func finishCancellation() {
        scanning = false
        status = "已取消"
        stopTicker()
    }

    func begin() {
        control = ScanControl()
        cancelled = false
        paused = false
        scanning = true
        progress = 0
        scannedApps = 0
        leftoverDone = 0
        totalApps = 0
        elapsed = 0
        status = "定位 App…"
        startTicker()
    }

    func noteCached() {
        status = "已加载缓存"
    }

    func noteDiscovery(total: Int) {
        totalApps = total
    }

    func noteApp(done: Int, total: Int, name: String) {
        scannedApps = done
        totalApps = total
        progress = total > 0 ? 0.45 * Double(done) / Double(total) : 0
        status = name
    }

    func noteAppsReady(total: Int) {
        scannedApps = total
        totalApps = total
        progress = 0.45
    }

    func noteLeftovers(done: Int, total: Int, name: String) {
        leftoverDone = done
        progress = 0.45 + 0.55 * Double(done) / Double(max(total, 1))
        status = name
    }

    func finish(count: Int) {
        scanning = false
        progress = 1
        scannedApps = count
        totalApps = count
        status = "完成"
        stopTicker()
    }

    func finishSync(count: Int) {
        scanning = false
        status = "完成 · \(count) 个 App"
        stopTicker()
    }

    private func startTicker() {
        stopTicker()
        startedAt = Date()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.elapsed = Date().timeIntervalSince(self.startedAt)
        }
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}

/// Track only multiply linked files. Each walk owns its tracker.
struct FileLinkTracker {
    private struct Identity: Hashable {
        let device: dev_t
        let inode: ino_t
    }
    private var seen = Set<Identity>()

    mutating func include(_ file: stat) -> Bool {
        file.st_nlink <= 1 || seen.insert(Identity(device: file.st_dev, inode: file.st_ino)).inserted
    }
}

/// Directory mtimes cannot validate descendants. Share only concurrent requests.
final class DirectorySizeCache {
    private final class Pending {
        let done = DispatchGroup()
        var result: Inventory.Measurement = (0, [], false)
        init() { done.enter() }
    }

    private let control: ScanControl?
    init(control: ScanControl? = nil) { self.control = control }

    private var pending: [String: Pending] = [:]
    private let lock = NSLock()

    func scan(_ url: URL) -> Inventory.Measurement {
        let path = url.path
        lock.lock()
        if let current = pending[path] {
            lock.unlock()
            current.done.wait()
            return current.result
        }
        let current = Pending()
        pending[path] = current
        lock.unlock()

        current.result = Inventory.inventoryMeasurement(url, control: control)
        lock.lock()
        pending.removeValue(forKey: path)
        current.done.leave()
        lock.unlock()
        return current.result
    }
}
