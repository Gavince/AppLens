import Foundation
import Darwin

struct ProcessIdentity: Equatable {
    let pid: Int32
    let startedSeconds: UInt64
    let startedMicroseconds: UInt64

    var startedAt: Date {
        Date(timeIntervalSince1970: Double(startedSeconds) + Double(startedMicroseconds) / 1_000_000)
    }

    init(_ info: proc_bsdinfo) {
        pid = Int32(info.pbi_pid)
        startedSeconds = info.pbi_start_tvsec
        startedMicroseconds = info.pbi_start_tvusec
    }
}

struct ProcessReading {
    let identity: ProcessIdentity
    let residentBytes: Int64
    let cpuTicks: UInt64
    let sampledTicks: UInt64

    static func read(pid: Int32) -> ProcessReading? {
        var info = proc_taskallinfo()
        let size = Int32(MemoryLayout<proc_taskallinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size,
              info.pbsd.pbi_status != UInt32(SZOMB) else { return nil }
        return ProcessReading(identity: ProcessIdentity(info.pbsd),
                              residentBytes: Int64(clamping: info.ptinfo.pti_resident_size),
                              cpuTicks: info.ptinfo.pti_total_user + info.ptinfo.pti_total_system,
                              sampledTicks: mach_absolute_time())
    }

    func cpuPercent(since previous: ProcessReading) -> Double? {
        guard identity == previous.identity, sampledTicks > previous.sampledTicks,
              cpuTicks >= previous.cpuTicks else { return nil }
        // Task CPU time and mach_absolute_time use the same Mach clock units.
        return Double(cpuTicks - previous.cpuTicks) / Double(sampledTicks - previous.sampledTicks) * 100
    }
}

enum WatchedProcessUpdate {
    case reading(ProcessReading)
    case unavailable
    case ended

    static func read(_ identity: ProcessIdentity) -> WatchedProcessUpdate {
        if let reading = ProcessReading.read(pid: identity.pid) {
            return reading.identity == identity ? .reading(reading) : .ended
        }

        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        let result = proc_pidinfo(identity.pid, PROC_PIDTBSDINFO, 0, &info, size)
        if result == size {
            if ProcessIdentity(info) != identity || info.pbi_status == UInt32(SZOMB) {
                return .ended
            }
        } else if kill(identity.pid, 0) == -1 && errno == ESRCH {
            return .ended
        }
        return .unavailable
    }
}

struct WatchedHostReading {
    let memoryUsed: Int64?
    let memoryTotal: Int64?
    let swapUsed: Int64?
    let swapBytesPerSecond: Double?
}

struct WatchedProcess {
    enum Status: String {
        case waiting, active, unavailable, ended

        var title: String {
            switch self {
            case .waiting: return "等待采样"
            case .active: return "正在跟踪"
            case .unavailable: return "暂时无法读取"
            case .ended: return "进程已结束"
            }
        }
    }

    let identity: ProcessIdentity
    let name: String
    private(set) var status: Status = .waiting
    private(set) var residentBytes: Int64?
    private(set) var cpuPercent: Double?
    private(set) var sampledAt: Date?
    private(set) var host: WatchedHostReading?
    private var baseline: ProcessReading?

    init(identity: ProcessIdentity, name: String) {
        self.identity = identity
        self.name = name
    }

    mutating func resetBaseline() { baseline = nil }

    mutating func apply(_ update: WatchedProcessUpdate, host: WatchedHostReading, date: Date) {
        guard status != .ended else { return }
        switch update {
        case .reading(let reading) where reading.identity == identity:
            cpuPercent = baseline.flatMap { reading.cpuPercent(since: $0) }
            residentBytes = reading.residentBytes
            status = .active
            sampledAt = date
            self.host = host
            baseline = reading
        case .unavailable:
            status = .unavailable
            resetBaseline()
        case .ended, .reading:
            status = .ended
            resetBaseline()
        }
    }
}
