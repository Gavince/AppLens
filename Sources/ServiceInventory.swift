import Foundation

enum ServiceKind: String {
    case ai = "AI 服务", database = "数据库", dev = "开发服务", system = "系统服务", other = "其他"
    var icon: String {
        switch self {
        case .ai: return "brain.head.profile"
        case .database: return "cylinder.split.1x2"
        case .dev: return "terminal"
        case .system: return "gearshape"
        case .other: return "network"
        }
    }
}

extension PortItem {
    // lsof exits with 1 and no output when the last matching listener closes.
    static func listenerSnapshot() -> String? {
        let command = Process()
        command.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
        command.arguments = ["-nP", "+c", "0", "-iTCP", "-sTCP:LISTEN"]
        let pipe = Pipe()
        command.standardOutput = pipe
        command.standardError = pipe
        do { try command.run() } catch { return nil }
        let raw = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        command.waitUntilExit()
        if command.terminationStatus == 1 && raw.isEmpty { return "" }
        guard command.terminationStatus == 0, let header = raw.range(of: "COMMAND") else { return nil }
        return String(raw[header.lowerBound...])
    }

    var addresses: [String] { [bindAddress] + additionalAddresses }
    var systemService: Bool {
        executable.hasPrefix("/System/") || executable.hasPrefix("/usr/libexec/") ||
        ["controlcenter","airplayxpchelper","sharingd","rapportd","launchd"].contains(processName.lowercased())
    }
    var database: String? {
        ["postgres":"PostgreSQL","mysqld":"MySQL","mariadbd":"MariaDB","redis-server":"Redis","mongod":"MongoDB"][processName.lowercased()]
    }
    var kind: ServiceKind {
        if systemService { return .system }
        if database != nil { return .database }
        if service != nil || verifiedInterface == "OpenAI 兼容" { return .ai }
        if [3306,33060,5432,6379,27017].contains(port) { return .database }
        let name = processName.lowercased()
        return serviceHint != nil || name.hasPrefix("python") || ["node","bun","ruby","java","uvicorn","deno","gunicorn"].contains(name) ? .dev : .other
    }
    var displayName: String { database ?? namedService?.rawValue ?? processName }
    var cpuText: String { cpu.map { String(format: "%.1f%%", $0) } ?? "—" }
    var age: String {
        guard let birth else { return "—" }
        let seconds = max(0, Int(Date().timeIntervalSince1970 - Double(birth)/1e6))
        return "\(seconds / 3600) 小时 \(seconds / 60 % 60) 分 \(seconds % 60) 秒"
    }
    func project(in paths: [String]) -> String? {
        guard let directory else { return nil }
        return paths.filter { directory == $0 || directory.hasPrefix($0 + "/") }.max { $0.count < $1.count }
    }
    static func grouped(_ items: [Self]) -> [Self] {
        Dictionary(grouping: items, by: \.id).values.compactMap { group -> Self? in
            let ordered = group.sorted {
                if $0.isLocalOnly != $1.isLocalOnly { return $0.isLocalOnly }
                return $0.bindAddress < $1.bindAddress
            }
            guard var first = ordered.first else { return nil }
            first.additionalAddresses = ordered.dropFirst().map(\.bindAddress)
            first.isLocalOnly = ordered.allSatisfy(\.isLocalOnly)
            return first
        }.sorted { ($0.port, $0.pid) < ($1.port, $1.pid) }
    }
    mutating func readLocation() {
        guard let birth else { return }
        var buf = [CChar](repeating: 0, count: 4096)
        if proc_pidpath(pid, &buf, UInt32(buf.count)) > 0 { executable = String(cString: buf) }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout.size(ofValue: info))
        if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size {
            let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) {
                String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
            }
            if path.hasPrefix("/") { directory = path }
        }
        if ProcessReading.read(pid: pid)?.identity.birthKey != birth {
            directory = nil
            executable = ""
            self.birth = nil
            rss = nil
        }
    }
}

struct ServiceEvent: Identifiable {
    let id = UUID()
    let time = Date()
    let label: String
    let added: Bool
}

struct ServiceTimeline {
    var events: [ServiceEvent] = []
    var updated: Date?
    var recent = Set<String>()
    var requestedStops = Set<UInt64>()
    var samples: [String: [ProcessReading]] = [:]

    mutating func record(old: [PortItem], new: [PortItem], readings: [Int32: ProcessReading]) {
        let previous = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        let ids = Set(new.map(\.id))
        recent = updated == nil ? [] : ids.subtracting(previous.keys)
        samples = samples.filter { ids.contains($0.key) }
        for item in old where !ids.contains(item.id) {
            let stopped = item.birth.map { requestedStops.contains($0) } ?? false
            let ended = item.birth.map { ProcessReading.read(pid: item.pid)?.identity.birthKey != $0 } ?? false
            let reason = stopped ? "停止请求后消失" : ended ? "进程结束或不可读" : "停止监听"
            events.insert(ServiceEvent(label: "\(reason) · \(item.processName) :\(item.port)", added: false), at: 0)
        }
        requestedStops.formIntersection(new.compactMap(\.birth))
        for item in new {
            if recent.contains(item.id) || previous[item.id]?.addresses != item.addresses && previous[item.id] != nil {
                let label = recent.contains(item.id) ? "新增" : "地址改变"
                events.insert(ServiceEvent(label: "\(label) · \(item.processName) :\(item.port)", added: true), at: 0)
            }
            if let reading = readings[item.pid], reading.identity.birthKey == item.birth {
                samples[item.id] = Array((samples[item.id] ?? []).suffix(29)) + [reading]
            }
        }
        events = Array(events.prefix(100))
        updated = Date()
    }
}
