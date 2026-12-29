import Foundation
import AppKit
import IOKit
import IOKit.ps

enum TrainingStage: Equatable {
    case ready
    case warmup
    case running
    case warning(String)
    case completed

    var label: String {
        switch self {
        case .ready:      return "准备中"
        case .warmup:     return "开始监控"
        case .running:    return "正在监控"
        case .warning:    return "异常预警"
        case .completed:  return "监控已结束"
        }
    }
}

struct TrainingSession {
    var startedAt: Date? = nil
    var endedAt: Date? = nil
    var processName: String = ""
    var pid: Int32 = 0
    var peakMemBytes: Int64 = 0
    var peakMemRatio: Double = 0
    var gpuSum: Double = 0
    var gpuSamples: Int = 0
    var startSwapBytes: Int64 = 0
    var peakSwapDeltaBytes: Int64 = 0
    var maxThermalLevel: Int = 0
    var lowGPUStreak: TimeInterval = 0
    var idleAfterEndStreak: TimeInterval = 0

    var avgGPU: Int {
        gpuSamples > 0 ? Int(round(gpuSum / Double(gpuSamples))) : 0
    }

    var duration: TimeInterval {
        guard let start = startedAt else { return 0 }
        return (endedAt ?? Date()).timeIntervalSince(start)
    }

    var durationText: String {
        let s = max(0, Int(duration))
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return "\(h) 小时 \(m) 分" }
        if m > 0 { return "\(m) 分 \(sec) 秒" }
        return "\(sec) 秒"
    }
}

struct GPUStats {
    var deviceUtilization: Int = 0
    var rendererUtilization: Int = 0
    var inUseMemory: Int64 = 0
    var allocMemory: Int64 = 0
    var modelName: String = "Apple GPU"
    var available: Bool = false
}

struct ChildProcess: Identifiable, Hashable {
    var id: Int32 { pid }
    let pid: Int32
    let name: String
    let cpu: Double
    let rss: Int64
    let sampledAt: Date

    func currentIdentity() -> ProcessIdentity? {
        guard let reading = ProcessReading.read(pid: pid),
              reading.identity.startedAt <= sampledAt else { return nil }
        return reading.identity
    }
}

struct RunningGroup: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let name: String
    var cpu: Double
    var rss: Int64
    var procs: Int
    var children: [ChildProcess]
}

struct RawGroup {
    var name: String
    var pcpuSum: Double
    var rss: Int64
    var procs: Int
    var children: [ChildProcess]
}

struct MemoryBreakdown {
    var active: Int64 = 0
    var wired: Int64 = 0
    var compressed: Int64 = 0
    var total: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)
    var sampled = false

    var used: Int64 { active + wired + compressed }
    var available: Int64 { max(0, total - used) }
}

final class SystemMonitor: ObservableObject {
    @Published var groups: [RunningGroup] = []
    @Published private(set) var processes: [ChildProcess] = []
    @Published private(set) var watchedProcess: WatchedProcess?
    @Published var load1: Double = 0
    @Published var load5: Double = 0
    @Published var load15: Double = 0
    @Published var memUsed: Int64 = 0
    @Published var memTotal: Int64 = Int64(ProcessInfo.processInfo.physicalMemory)
    @Published var memBreakdown = MemoryBreakdown()
    @Published var swapUsed: Int64 = 0
    @Published var swapTotal: Int64 = 0
    @Published var swapDeltaPerSec: Double = 0
    @Published var gpu = GPUStats()
    @Published var gpuHistory: [Double] = []
    @Published var thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState
    @Published var computeProcesses: [ChildProcess] = []
    @Published var onACPower: Bool = true
    @Published var preventSleep: Bool = false
    @Published var trainingStage: TrainingStage = .ready
    @Published var session = TrainingSession()
    @Published var uptimeSeconds: TimeInterval = 0
    @Published var totalProcessCount: Int = 0
    @Published var loadHistory: [Double] = []
    @Published var memHistory: [Double] = []
    @Published var swapHistory: [Double] = []
    @Published var active = false
    @Published var paused = false

    var thermalAssessment: (title: String, detail: String, level: Int) {
        switch thermalState {
        case .nominal:
            return ("温度正常", "散热充裕，未发生热节流降频。", 0)
        case .fair:
            return ("机身微热", "持续负载中，当前性能基本不受影响。", 1)
        case .serious:
            return ("偏热预警", "系统已开始限制部分功耗，训练吞吐量可能下降。", 2)
        case .critical:
            return ("过热降频", "已触发严重热节流，建议改善散热或降低 Batch Size。", 2)
        @unknown default:
            return ("正常", "温度状态正常。", 0)
        }
    }

    /// Non-essential heavy desktop apps that can be safely quit before starting ML training.
    var reclaimableForTraining: [RunningGroup] {
        let protectedKeywords = ["terminal", "iterm", "tabby", "warp", "kitty", "alacritty",
                                 "xcode", "vscode", "code", "cursor", "antigravity", "applens", "maclens",
                                 "finder", "activity monitor", "system settings"]
        return groups.filter { g in
            guard !g.individual, g.rss >= 200 * 1024 * 1024 else { return false }
            let low = g.name.lowercased()
            return !protectedKeywords.contains(where: { low.contains($0) })
        }
        .sorted { $0.rss > $1.rss }
    }

    var cpuCores: Int { max(ProcessInfo.processInfo.activeProcessorCount, 1) }

    var uptimeText: String {
        let s = Int(uptimeSeconds)
        guard s > 0 else { return "—" }
        let days = s / 86400
        let hours = (s % 86400) / 3600
        let mins = (s % 3600) / 60
        if days > 0 { return "\(days) 天 \(hours) 小时" }
        if hours > 0 { return "\(hours) 小时 \(mins) 分钟" }
        return "\(max(1, mins)) 分钟"
    }

    var loadAssessment: (title: String, detail: String, level: Int) {
        let ratio = load1 / Double(cpuCores)
        if ratio < 0.45 {
            return ("系统流畅", "当前 1 分钟负载 \(String(format: "%.2f", load1))，远低于 \(cpuCores) 核处理能力。", 0)
        } else if ratio < 0.85 {
            return ("负载适中", "当前 1 分钟负载 \(String(format: "%.2f", load1))，部分应用正在运算，整体仍流畅。", 1)
        } else {
            return ("负载偏高", "当前 1 分钟负载 \(String(format: "%.2f", load1))，CPU 负荷较高，可检查高占用应用。", 2)
        }
    }

    var memoryAssessment: (title: String, detail: String, level: Int) {
        guard memTotal > 0 else { return ("采样中", "正在读取内存状态…", 0) }
        switch pressureLevel {
        case 1: return ("正常", "系统内存压力正常。", 0)
        case 2: return ("偏高", "系统报告内存压力升高。", 1)
        case 4: return ("紧张", "系统报告内存压力严重，请检查占用较大的进程。", 2)
        default: return ("未知", "系统未提供内存压力。", 0)
        }
    }

    private var previousTicks: HostTicks?
    private(set) var cpuFraction: Double?
    private(set) var cpuTrend: [Double] = []
    private(set) var pressureLevel: Int32 = 0
    private(set) var swapSampled = false
    private(set) var swapRateKnown = false

    private var timer: Timer?
    private var caffeinateProc: Process?
    private var lastSwapUsed: Int64?
    private var lastWarningNotifiedAt: Date?
    private var lastSampleUptime: TimeInterval?
    private var sampleInProgress = false
    private var sampleQueued = false
    private var sampleGeneration = 0
    private var trainingMonitoring = false

    deinit {
        stopCaffeinate()
    }

    func setPreventSleep(_ enabled: Bool) {
        if enabled {
            startCaffeinate()
        } else {
            stopCaffeinate()
        }
    }

    private func startCaffeinate() {
        guard caffeinateProc == nil else { preventSleep = true; return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/caffeinate")
        p.arguments = ["-dims", "-w", "\(ProcessInfo.processInfo.processIdentifier)"]
        p.standardOutput = Pipe()
        p.standardError = Pipe()
        do {
            try p.run()
            caffeinateProc = p
            preventSleep = true
        } catch {
            preventSleep = false
        }
    }

    private func stopCaffeinate() {
        if let p = caffeinateProc, p.isRunning {
            p.terminate()
        }
        caffeinateProc = nil
        preventSleep = false
    }

    func resetTrainingSession() {
        session = TrainingSession()
        trainingStage = .ready
        lastWarningNotifiedAt = nil
    }

    func setTrainingMonitoring(_ enabled: Bool) {
        guard trainingMonitoring != enabled else { return }
        trainingMonitoring = enabled
        if !enabled { stopCaffeinate() }
        resetTrainingSession()
    }

    @discardableResult
    func watchProcess(_ candidate: ChildProcess) -> Bool {
        guard let identity = candidate.currentIdentity() else { return false }
        guard watchedProcess?.identity != identity || watchedProcess?.status == .ended else { return true }
        watchedProcess = WatchedProcess(identity: identity, name: candidate.name)
        if trainingMonitoring { resetTrainingSession() }
        if !paused { tick() }
        return true
    }

    func clearWatchedProcess() {
        watchedProcess = nil
        if trainingMonitoring { resetTrainingSession() }
    }

    @discardableResult
    static func sendInterrupt(pid: Int32) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, SIGINT) == 0
    }

    @discardableResult
    static func sendTerminate(pid: Int32, force: Bool = false) -> Bool {
        guard pid > 0 else { return false }
        return kill(pid, force ? SIGKILL : SIGTERM) == 0
    }

    static func sampleMemory() -> MemoryBreakdown {
        // Native zero-fork memory statistics via Mach host_statistics64()
        let pageSize = Int64(getpagesize())
        var vmStats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        let breakdown: MemoryBreakdown
        if kr == KERN_SUCCESS {
            breakdown = MemoryBreakdown(
                active: Int64(vmStats.active_count) * pageSize,
                wired: Int64(vmStats.wire_count) * pageSize,
                compressed: Int64(vmStats.compressor_page_count) * pageSize,
                total: Int64(ProcessInfo.processInfo.physicalMemory),
                sampled: true
            )
        } else {
            breakdown = MemoryBreakdown(total: Int64(ProcessInfo.processInfo.physicalMemory))
        }

        return breakdown
    }

    func start(menuPanel: Bool = false) {
        guard !active else { return }
        active = true
        paused = false
        resetSamplingInterval()
        tick()
        let configured = UserDefaults.standard.double(forKey: "monitorInterval")
        let interval = configured > 0.3 ? configured : 2.5
        scheduleTimer(interval: menuPanel ? 2.5 : interval)
    }

    func togglePause() {
        paused.toggle()
        resetSamplingInterval()
        if !paused { tick() }
    }

    func updateInterval(_ configured: Double) {
        guard active else { return }
        let interval = configured > 0.3 ? configured : 2.5
        scheduleTimer(interval: interval)
    }

    private func scheduleTimer(interval: Double) {
        if let timer, timer.isValid, timer.timeInterval == interval { return }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in
            if !self.paused { self.tick() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        active = false
        resetSamplingInterval()
    }

    private func resetSamplingInterval() {
        sampleGeneration += 1
        sampleQueued = false
        lastSwapUsed = nil
        lastSampleUptime = nil
        watchedProcess?.resetBaseline()
    }

    @discardableResult
    static func terminateApp(bundlePath: String, force: Bool) -> Bool {
        let path = ScanCoverage.canonical(URL(fileURLWithPath: bundlePath)).path
        let matches = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL.map(ScanCoverage.canonical)?.path == path
        }
        guard !matches.isEmpty else { return false }
        var ok = false
        for app in matches {
            if force ? app.forceTerminate() : app.terminate() { ok = true }
        }
        return ok
    }

    static func isAppRunning(bundlePath: String) -> Bool {
        let path = ScanCoverage.canonical(URL(fileURLWithPath: bundlePath)).path
        return NSWorkspace.shared.runningApplications.contains {
            !$0.isTerminated && $0.bundleURL.map(ScanCoverage.canonical)?.path == path
        }
    }

    /// Gracefully terminates running apps before moving their bundles to Trash.
    static func terminateAndWait(bundlePaths: [String], timeout: TimeInterval = 1.2, completion: @escaping () -> Void) {
        let running = bundlePaths.filter { isAppRunning(bundlePath: $0) }
        guard !running.isEmpty else {
            completion()
            return
        }
        for path in running {
            _ = terminateApp(bundlePath: path, force: false)
        }
        let deadline = Date().addingTimeInterval(timeout)
        DispatchQueue.global(qos: .userInitiated).async {
            while Date() < deadline {
                let stillRunning = running.contains { isAppRunning(bundlePath: $0) }
                if !stillRunning { break }
                Thread.sleep(forTimeInterval: 0.1)
            }
            DispatchQueue.main.async {
                completion()
            }
        }
    }

    func tick() {
        guard !sampleInProgress else {
            sampleQueued = true
            return
        }
        sampleInProgress = true
        let generation = sampleGeneration
        let watchedIdentity = watchedProcess?.status == .ended ? nil : watchedProcess?.identity

        DispatchQueue.global(qos: .utility).async {
            let (raw, computeProcs, processes, load, mem, swap, gpu, onAC, uptime) = SystemMonitor.sampleRaw()
            let ticks = HostTicks.read()
            let pressure = HostTicks.pressure()
            let processUpdate = watchedIdentity.map(WatchedProcessUpdate.read)
            let thermal = ProcessInfo.processInfo.thermalState
            let now = Date()
            let sampledUptime = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async {
                self.sampleInProgress = false
                let shouldSampleAgain = self.sampleQueued
                self.sampleQueued = false
                defer { if shouldSampleAgain { self.tick() } }
                guard self.sampleGeneration == generation else { return }
                let interval = self.lastSampleUptime.map { sampledUptime - $0 }
                let dt = max(interval ?? 0, 0.5)
                var out: [RunningGroup] = []
                for (path, g) in raw {
                    // Sum the same per-process samples shown in the inspector. Child churn
                    // makes deltas of cumulative group CPU time unreliable.
                    let cpu = g.pcpuSum
                    let sortedChildren = g.children.sorted {
                        if $0.rss != $1.rss { return $0.rss > $1.rss }
                        return $0.cpu > $1.cpu
                    }
                    out.append(RunningGroup(path: path, name: g.name, cpu: cpu, rss: g.rss,
                                            procs: g.procs, children: sortedChildren))
                }
                let swapRate = self.lastSwapUsed.flatMap { previous in
                    swap.sampled && interval != nil ? Double(swap.used - previous) / dt : nil
                }
                self.pressureLevel = pressure
                self.cpuFraction = self.previousTicks.flatMap { previous in
                    interval == nil ? nil : ticks?.utilization(since: previous)
                }
                self.previousTicks = ticks
                if let fraction = self.cpuFraction {
                    self.cpuTrend = Array(self.cpuTrend.suffix(29)) + [fraction]
                } else { self.cpuTrend = [] }
                self.swapSampled = swap.sampled
                self.swapRateKnown = swapRate != nil
                self.swapDeltaPerSec = swapRate ?? 0
                self.lastSwapUsed = swap.sampled ? swap.used : nil
                self.lastSampleUptime = sampledUptime
                self.groups = LiveProcessList.groups(appGroups: out, computeProcesses: computeProcs)
                    .filter { $0.cpu >= 0.4 || $0.rss >= 40 * 1024 * 1024 }
                    .sorted {
                        if $0.cpu != $1.cpu { return $0.cpu > $1.cpu }
                        return $0.rss > $1.rss
                    }
                self.computeProcesses = computeProcs
                self.processes = processes
                self.load1 = load.0
                self.load5 = load.1
                self.load15 = load.2
                self.memBreakdown = mem
                self.memUsed = mem.used
                self.memTotal = mem.total
                self.swapUsed = swap.used
                self.swapTotal = swap.total
                self.gpu = gpu
                self.onACPower = onAC
                self.thermalState = thermal
                self.uptimeSeconds = uptime
                self.totalProcessCount = processes.count

                if let processUpdate, self.watchedProcess?.identity == watchedIdentity {
                    let host = WatchedHostReading(memoryUsed: mem.sampled ? mem.used : nil,
                                                  memoryTotal: mem.sampled ? mem.total : nil,
                                                  swapUsed: swap.sampled ? swap.used : nil,
                                                  swapBytesPerSecond: swapRate)
                    self.watchedProcess?.apply(processUpdate, host: host, date: now)
                }

                let cap = 30
                self.loadHistory.append(load.0)
                if self.loadHistory.count > cap { self.loadHistory.removeFirst() }
                let memRatio = mem.total > 0 ? Double(mem.used) / Double(mem.total) : 0
                self.memHistory.append(memRatio)
                if self.memHistory.count > cap { self.memHistory.removeFirst() }
                let swapRatio = swap.total > 0 ? Double(swap.used) / Double(swap.total) : 0
                self.swapHistory.append(swapRatio)
                if self.swapHistory.count > cap { self.swapHistory.removeFirst() }
                if gpu.available { self.gpuHistory.append(Double(gpu.deviceUtilization) / 100.0) }
                else { self.gpuHistory = [] }
                if self.gpuHistory.count > cap { self.gpuHistory.removeFirst() }

                if self.trainingMonitoring {
                    self.updateTrainingSession(dt: interval ?? 0, memRatio: memRatio, now: now)
                }
            }
        }
    }

    private func updateTrainingSession(dt: TimeInterval, memRatio: Double, now: Date) {
        let activeTrainProc: ChildProcess?
        if let watched = watchedProcess {
            if watched.status == .ended {
                finishTrainingSession(at: now)
                return
            }
            guard watched.status == .active, let residentBytes = watched.residentBytes,
                  let sampledAt = watched.sampledAt else { return }
            activeTrainProc = ChildProcess(pid: watched.identity.pid, name: watched.name,
                                           cpu: watched.cpuPercent ?? 0, rss: residentBytes, sampledAt: sampledAt)
        } else {
            activeTrainProc = computeProcesses.first { $0.cpu >= 15.0 || $0.rss >= 300 * 1024 * 1024 }
        }
        let gpuBusy = gpu.available && gpu.deviceUtilization >= 30

        if let proc = activeTrainProc {
            if session.startedAt == nil || trainingStage == .completed {
                session = TrainingSession(
                    startedAt: now,
                    endedAt: nil,
                    processName: proc.name,
                    pid: proc.pid,
                    peakMemBytes: memUsed,
                    peakMemRatio: memRatio,
                    gpuSum: Double(gpu.deviceUtilization),
                    gpuSamples: gpu.available ? 1 : 0,
                    startSwapBytes: swapUsed,
                    peakSwapDeltaBytes: 0,
                    maxThermalLevel: thermalAssessment.level,
                    lowGPUStreak: 0,
                    idleAfterEndStreak: 0
                )
            } else {
                session.processName = proc.name
                session.pid = proc.pid
                session.idleAfterEndStreak = 0
                session.peakMemBytes = max(session.peakMemBytes, memUsed)
                session.peakMemRatio = max(session.peakMemRatio, memRatio)
                if gpu.available {
                    session.gpuSum += Double(gpu.deviceUtilization)
                    session.gpuSamples += 1
                    if gpu.deviceUtilization < 5 && proc.cpu < 5 {
                        session.lowGPUStreak += dt
                    } else {
                        session.lowGPUStreak = 0
                    }
                }
                let swapGain = max(0, swapUsed - session.startSwapBytes)
                session.peakSwapDeltaBytes = max(session.peakSwapDeltaBytes, swapGain)
                session.maxThermalLevel = max(session.maxThermalLevel, thermalAssessment.level)
            }

            // Determine stage & anomalies
            let prevStage = trainingStage
            let elapsed = session.duration
            if thermalAssessment.level >= 2 {
                trainingStage = .warning("检测到高温降频风险（\(thermalAssessment.title)），建议改善散热或降低 Batch Size")
            } else if swapDeltaPerSec > 2 * 1024 * 1024 || session.peakSwapDeltaBytes > 1024 * 1024 * 1024 {
                trainingStage = .warning("训练期间 Swap 快速增长（+\(humanSize(session.peakSwapDeltaBytes))），物理内存已超载，建议减小 Batch Size 或开启梯度检查点")
            } else if session.lowGPUStreak >= 120 {
                trainingStage = .warning("进程 CPU 与整机 GPU 连续低负载超过 2 分钟，请检查训练日志")
            } else if elapsed < 180 {
                trainingStage = .warmup
            } else {
                trainingStage = .running
            }

            if case .warning(let msg) = trainingStage, prevStage != trainingStage {
                let canNotify = lastWarningNotifiedAt.map { now.timeIntervalSince($0) > 180 } ?? true
                if canNotify {
                    lastWarningNotifiedAt = now
                    SystemNotifier.notify(title: "MacLens · 训练异常预警", body: msg)
                }
            }
        } else if gpuBusy && session.startedAt == nil {
            // GPU-heavy task without matching CLI keyword
            session = TrainingSession(
                startedAt: now,
                endedAt: nil,
                processName: "GPU 计算任务",
                pid: 0,
                peakMemBytes: memUsed,
                peakMemRatio: memRatio,
                gpuSum: Double(gpu.deviceUtilization),
                gpuSamples: 1,
                startSwapBytes: swapUsed,
                peakSwapDeltaBytes: 0,
                maxThermalLevel: thermalAssessment.level,
                lowGPUStreak: 0,
                idleAfterEndStreak: 0
            )
            trainingStage = .warmup
        } else if session.startedAt != nil && session.endedAt == nil {
            session.idleAfterEndStreak += dt
            if session.idleAfterEndStreak >= 10 { finishTrainingSession(at: now) }
        }
    }

    private func finishTrainingSession(at date: Date) {
        guard session.startedAt != nil, session.endedAt == nil else { return }
        session.endedAt = date
        trainingStage = .completed
        if preventSleep { stopCaffeinate() }
        SystemNotifier.notify(
            title: "MacLens · 训练监控已结束",
            body: "\(session.processName) 共监控 \(session.durationText)，整机内存峰值 \(Int(session.peakMemRatio * 100))%"
        )
    }

    static func sampleGPU() -> GPUStats {
        var stats = GPUStats()
        var iter: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOAccelerator") else { return stats }
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter)
        guard kr == KERN_SUCCESS else { return stats }
        defer { IOObjectRelease(iter) }

        var service = IOIteratorNext(iter)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iter)
            }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = props?.takeRetainedValue() as? [String: Any] {
                if let model = dict["model"] as? String, !model.isEmpty {
                    stats.modelName = model
                }
                if let perf = dict["PerformanceStatistics"] as? [String: Any] {
                    if let u = perf["Device Utilization %"] as? Int, (0...100).contains(u) {
                        stats.available = true
                        stats.deviceUtilization = max(stats.deviceUtilization, u)
                    }
                    if let r = perf["Renderer Utilization %"] as? Int {
                        stats.rendererUtilization = max(stats.rendererUtilization, r)
                    }
                    if let inUse = perf["In use system memory"] as? Int64 {
                        stats.inUseMemory += inUse
                    } else if let inUse = perf["In use system memory"] as? Int {
                        stats.inUseMemory += Int64(inUse)
                    }
                    if let alloc = perf["Alloc system memory"] as? Int64 {
                        stats.allocMemory += alloc
                    } else if let alloc = perf["Alloc system memory"] as? Int {
                        stats.allocMemory += Int64(alloc)
                    }
                }
            }
        }
        return stats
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

    typealias RawSample = ([String: RawGroup], [ChildProcess], [ChildProcess], (Double, Double, Double),
                                MemoryBreakdown, (used: Int64, total: Int64, sampled: Bool), GPUStats, Bool, TimeInterval)
    private static let sampleLock = NSLock()
    private static var previousSample: (TimeInterval,RawSample)?
    private static var previousProcCPU: [Int32: (birth: UInt64, cpuNs: Double, uptime: TimeInterval)] = [:]
    private static let timebaseFactor: Double = {
        var tb = mach_timebase_info_data_t()
        mach_timebase_info(&tb)
        return Double(tb.numer) / Double(max(1, tb.denom))
    }()

    static func sampleRaw() -> RawSample {
        sampleLock.lock()
        defer { sampleLock.unlock() }
        let time = ProcessInfo.processInfo.systemUptime
        if let (stamp, sample) = previousSample, time - stamp < 0.25 { return sample }
        let result = collectRaw()
        previousSample = (time,result)
        return result
    }

    /// Reads process argv via native KERN_PROCARGS2 sysctl (zero fork).
    static func processArguments(pid: Int32) -> [String]? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size, size <= 262_144 else {
            return nil
        }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else {
            return nil
        }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        guard argc > 0, argc < 256 else { return nil }
        var idx = MemoryLayout<Int32>.size
        // Skip executable path + trailing NUL padding
        while idx < size && buffer[idx] != 0 { idx += 1 }
        while idx < size && buffer[idx] == 0 { idx += 1 }
        var args: [String] = []
        args.reserveCapacity(Int(min(argc, 16)))
        while idx < size && args.count < Int(min(argc, 16)) {
            let start = idx
            while idx < size && buffer[idx] != 0 { idx += 1 }
            if idx > start {
                args.append(String(decoding: buffer[start..<idx], as: UTF8.self))
            }
            idx += 1
        }
        return args.isEmpty ? nil : args
    }

    static func processCommandLine(pid: Int32) -> String? {
        processArguments(pid: pid).map { $0.joined(separator: " ") }
    }

    private static func collectRaw() -> RawSample {
        let sampledAt = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        var map: [String: RawGroup] = [:]
        var computeProcs: [ChildProcess] = []
        var processes: [ChildProcess] = []
        let mlKeywords = ["python", "mlx", "torch", "ollama", "llama", "jupyter", "accelerate", "vllm", "ray", "conda", "uv", "lerobot"]

        // Native zero-fork process enumeration via libproc (proc_listallpids + proc_pidinfo + proc_pidpath)
        let estimated = max(proc_listallpids(nil, 0), 256)
        var pids = [pid_t](repeating: 0, count: Int(estimated) + 128)
        let filled = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride)))
        let pidSlice = filled > 0 ? pids.prefix(filled) : [getpid()].prefix(1)
        var nextProcCPU: [Int32: (birth: UInt64, cpuNs: Double, uptime: TimeInterval)] = [:]
        nextProcCPU.reserveCapacity(pidSlice.count)
        var pathBuf = [CChar](repeating: 0, count: 4096)
        let taskInfoSize = Int32(MemoryLayout<proc_taskallinfo>.size)

        for pid in pidSlice where pid > 0 {
            var info = proc_taskallinfo()
            guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, taskInfoSize) == taskInfoSize else { continue }
            let rssBytes = Int64(info.ptinfo.pti_resident_size)
            let cpuNs = Double(info.ptinfo.pti_total_user &+ info.ptinfo.pti_total_system) * timebaseFactor
            let birth = UInt64(info.pbsd.pbi_start_tvsec) &* 1_000_000 &+ UInt64(info.pbsd.pbi_start_tvusec)
            let pcpu: Double
            if let prev = previousProcCPU[pid], prev.birth == birth {
                let dt = uptime - prev.uptime
                pcpu = dt > 0.05 ? max(0, (cpuNs - prev.cpuNs) / 1e9 / dt * 100.0) : 0
            } else {
                pcpu = 0
            }
            nextProcCPU[pid] = (birth, cpuNs, uptime)

            let comm: String
            if proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 {
                comm = String(cString: pathBuf)
            } else {
                let fallbackName = withUnsafeBytes(of: info.pbsd.pbi_name) {
                    String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                }
                if !fallbackName.isEmpty {
                    comm = fallbackName
                } else {
                    comm = withUnsafeBytes(of: info.pbsd.pbi_comm) {
                        String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
                    }
                }
            }
            guard !comm.isEmpty else { continue }
            let executableName = (comm as NSString).lastPathComponent
            let bundle = appBundlePath(comm)
            let lowExec = executableName.lowercased()
            let procName = bundle == nil && ProcessDisplay.isInterpreter(lowExec)
                ? ProcessDisplay.name(executable: comm, arguments: processArguments(pid: pid))
                : executableName
            let child = ChildProcess(pid: pid, name: procName, cpu: pcpu, rss: rssBytes, sampledAt: sampledAt)
            processes.append(child)

            if let path = bundle {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                map[path, default: RawGroup(name: name, pcpuSum: 0, rss: 0, procs: 0, children: [])].children.append(child)
                map[path]?.pcpuSum += pcpu
                map[path]?.rss += rssBytes
                map[path]?.procs += 1
            } else {
                let lowName = procName.lowercased()
                let isML = mlKeywords.contains(where: { lowExec.contains($0) || lowName.contains($0) })
                if (isML && (rssBytes >= 30 * 1024 * 1024 || pcpu >= 1.0))
                    || pcpu >= 25.0
                    || rssBytes >= 400 * 1024 * 1024 {
                    computeProcs.append(child)
                }
            }
        }
        previousProcCPU = nextProcCPU
        computeProcs.sort {
            if abs($0.cpu - $1.cpu) > 1.0 { return $0.cpu > $1.cpu }
            return $0.rss > $1.rss
        }

        // Native zero-fork load average via getloadavg()
        var loads = [Double](repeating: 0, count: 3)
        let loadCount = getloadavg(&loads, 3)
        let load = loadCount == 3 ? (loads[0], loads[1], loads[2]) : (0.0, 0.0, 0.0)

        let breakdown = sampleMemory()

        // Native zero-fork swap usage via sysctlbyname("vm.swapusage")
        var xsw = xsw_usage()
        var xswSize = MemoryLayout<xsw_usage>.size
        var swapUsedBytes: Int64 = 0
        var swapTotalBytes: Int64 = 0
        let swapSampled = sysctlbyname("vm.swapusage", &xsw, &xswSize, nil, 0) == 0
        if swapSampled {
            swapUsedBytes = Int64(xsw.xsu_used)
            swapTotalBytes = Int64(xsw.xsu_total)
        }

        // Native zero-fork GPU & AC power state via IOKit
        let gpu = sampleGPU()
        var onAC = true
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sourceType = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String? {
            onAC = (sourceType == kIOPSACPowerValue)
        }
        let finalUptime = ProcessInfo.processInfo.systemUptime
        return (map, computeProcs, processes, load, breakdown,
                (swapUsedBytes, swapTotalBytes, swapSampled), gpu, onAC, finalUptime)
    }
}
