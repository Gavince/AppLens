import Foundation
import CoreServices

/// One instance per source. Each source prepares its stream before launching its measurement workers.
/// The event callback and directory workers share only the locked state.
final class SpaceDirectoryIndex {
    // APFS may report the same file through the Data volume or a firmlink.
    private static func key(_ raw: String) -> String {
        var path = raw.precomposedStringWithCanonicalMapping
        let data = "/System/Volumes/Data"
        if path.hasPrefix(data + "/") { path.removeFirst(data.count) }
        if path.hasPrefix("/var/") || path.hasPrefix("/tmp/") { path = "/private" + path }
        return path
    }

    private final class State {
        let lock = NSLock()
        var bytes: [String: Int64] = [:]
        var revision: UInt64 = 0
        var valid = true
        var changed = false

        func receive(_ paths: [String], reset: Bool) {
            lock.lock()
            defer { lock.unlock() }
            revision &+= 1
            changed = true
            if reset {
                valid = false
                bytes.removeAll()
                return
            }
            // Bound the work for a large burst of file changes.
            if paths.count > 128 { bytes.removeAll(); return }
            bytes = bytes.filter { path, _ in
                !paths.contains { path == $0 || path.hasPrefix($0 + "/") || $0.hasPrefix(path + "/") }
            }
        }
    }

    private let events = DispatchQueue(label: "MacLens.storage.events", qos: .utility)
    private var stream: FSEventStreamRef?
    private var roots: [String] = []
    private var state = State()
    private var started = Date.distantPast
    private let lifecycle = NSLock()

    var needsRefresh: Bool {
        guard lifecycle.try() else { return false }
        defer { lifecycle.unlock() }
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.changed || Date().timeIntervalSince(started) > 300
    }

    private func stop() {
        if let stream {
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    deinit { stop() }

    func prepare(_ urls: [URL], force: Bool) {
        let paths = Set(urls.map { $0.resolvingSymlinksInPath().path }).sorted()
        lifecycle.lock()
        defer { lifecycle.unlock() }
        if let stream, !force, paths == roots, Date().timeIntervalSince(started) < 300 {
            FSEventStreamFlushSync(stream)
            events.sync {}
            state.lock.lock()
            let valid = state.valid
            state.changed = false
            state.lock.unlock()
            if valid { return }
        }
        stop()
        state = State()
        roots = paths
        started = Date()
        guard !paths.isEmpty, paths.count <= 512, !paths.contains("/") else { return }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(state).toOpaque(),
            retain: { ptr in
                _ = Unmanaged<State>.fromOpaque(ptr!).retain()
                return ptr
            }, release: { ptr in Unmanaged<State>.fromOpaque(ptr!).release() }, copyDescription: nil)
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagWatchRoot | kFSEventStreamCreateFlagFileEvents)
        guard let watcher = FSEventStreamCreate(nil, { _, raw, count, buffer, flags, _ in
            guard let raw else { return }
            let state = Unmanaged<State>.fromOpaque(raw).takeUnretainedValue()
            let paths = buffer.assumingMemoryBound(to: UnsafePointer<CChar>.self)
            let lost = FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs | kFSEventStreamEventFlagRootChanged | kFSEventStreamEventFlagEventIdsWrapped | kFSEventStreamEventFlagMount | kFSEventStreamEventFlagUnmount)
            let reset = (0..<count).contains { flags[$0] & lost != 0 }
            state.receive((0..<min(count, 129)).map { SpaceDirectoryIndex.key(String(cString: paths[$0])) }, reset: reset)
        }, &context, paths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.25, flags) else { return }
        FSEventStreamSetDispatchQueue(watcher, events)
        guard FSEventStreamStart(watcher) else {
            FSEventStreamInvalidate(watcher)
            FSEventStreamRelease(watcher)
            return
        }
        stream = watcher
    }

    func measure(_ url: URL, control: ScanControl,
                 read: (URL, ScanControl?) -> (bytes: Int64, unreadable: Set<String>) = Inventory.measureDirectory)
        -> (bytes: Int64, unreadable: Set<String>) {
        let result = measurement(url, control: control) { path, token in
            let value = read(path, token)
            return (value.bytes, value.unreadable, false)
        }
        return (result.bytes, result.unreadable)
    }

    func measurement(_ url: URL, control: ScanControl,
                     read: (URL, ScanControl?) -> Inventory.Measurement = Inventory.inventoryMeasurement)
        -> Inventory.Measurement {
        let resolved = url.resolvingSymlinksInPath().path
        let path = Self.key(resolved)
        guard stream != nil, roots.contains(where: { resolved == $0 || resolved.hasPrefix($0 + "/") }) else {
            return read(url, control)
        }
        state.lock.lock()
        let revision = state.revision
        let hit = state.bytes[path]
        state.lock.unlock()
        if let hit { return (hit, [], false) }
        let result = read(url, control)
        // A cancelled traversal can return a partial byte count with no read error.
        guard !result.denied, result.unreadable.isEmpty, control.checkpoint() else { return result }
        state.lock.lock()
        if state.valid && state.revision == revision {
            state.bytes[path] = result.bytes
        }
        state.lock.unlock()
        return result
    }
}
