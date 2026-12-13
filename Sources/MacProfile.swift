import Foundation
import AppKit
import IOKit

struct SSDHealthInfo {
    let mediaName: String
    let smartStatus: String
    let sessionBytesRead: Int64
    let sessionBytesWritten: Int64
    let lifetimeTBW: String?
    let wearPercentUsed: Int?
    let powerOnHours: Int?
    let hasSmartctl: Bool
}

struct DevToolStatus: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let installed: Bool
    let detail: String
    let path: String
}

struct BatteryInfo {
    let present: Bool
    let percent: Int
    let charging: Bool
    let onAC: Bool
    let cycleCount: Int?
    let maxCapacityPct: Int?
    var fullCapacity:Int? = nil
    var designCapacity:Int? = nil
}

struct MacProfile {
    let modelID: String
    let friendlyModel: String
    let chipName: String
    let totalCores: Int
    let perfCores: Int
    let effCores: Int
    let gpuName: String
    let memoryBytes: Int64
    let pageSizeBytes: Int64
    let osVersion: String
    let osBuild: String
    let kernelVersion: String
    let hostName: String
    let arch: String
    let battery: BatteryInfo
    let ssd: SSDHealthInfo
    let devTools: [DevToolStatus]
    let rosettaInstalled: Bool

    static func empty() -> MacProfile {
        MacProfile(
            modelID: "—", friendlyModel: "Mac", chipName: "正在读取…",
            totalCores: 0,
            perfCores: 0, effCores: 0, gpuName: "—",
            memoryBytes: Int64(ProcessInfo.processInfo.physicalMemory),
            pageSizeBytes: Int64(getpagesize()),
            osVersion: "—", osBuild: "—", kernelVersion: "—",
            hostName: ProcessInfo.processInfo.hostName,
            arch: "—",
            battery: BatteryInfo(present: false, percent: 100, charging: false, onAC: true, cycleCount: nil, maxCapacityPct: nil),
            ssd: SSDHealthInfo(mediaName: "—", smartStatus: "读取中…",
                               sessionBytesRead: 0, sessionBytesWritten: 0,
                               lifetimeTBW: nil, wearPercentUsed: nil, powerOnHours: nil, hasSmartctl: false),
            devTools: [],
            rosettaInstalled: false
        )
    }

    var recommendedConcurrency: Int {
        perfCores > 0 ? max(2, perfCores) : max(2, totalCores / 2)
    }

    var recommendedDataLoaderWorkers: Int {
        perfCores > 0 ? min(max(2, perfCores / 2), 6) : min(max(2, totalCores / 4), 4)
    }

    var aiMemoryTierAdvice: (tier: String, inference: String, fineTune: String) {
        let gb = Double(memoryBytes) / (1024 * 1024 * 1024)
        return ("\(Int(gb.rounded())) GiB 物理内存",
                "请在本机透视的 AI 开发能力中按精度、上下文和实时余量评估。",
                "训练还需要梯度、优化器和激活值空间，不能直接套用推理估算。")
    }

    func markdownReport(hardware:MacHardware, disk: DiskSpace, monitor: SystemMonitor, appCount: Int, intelCount: Int) -> String {
        let memGB = String(format: "%.0f GB", Double(memoryBytes) / (1024 * 1024 * 1024))
        let coreDesc = totalCores == 0 ? "未读取" : perfCores > 0 ? "\(totalCores) 核 (\(perfCores) 性能核 + \(effCores) 能效核)" : "\(totalCores) 核"
        let toolsLine = devTools.filter { $0.installed }.map { "\($0.name) (\($0.detail))" }.joined(separator: ", ")
        let battLine = !battery.present || battery.percent < 0 ? "未读取电量" : battery.present
            ? "\(battery.percent)% · \(battery.onAC ? "交流电" : "电池")\(battery.cycleCount.map { " · 循环 \($0) 次" } ?? "")"
            : "台式 Mac (交流电)"
        return """
        ## My Mac 硬件与环境报告（由 MacLens 生成）
        - **机型**：\(friendlyModel) (`\(modelID)`)
        - **芯片**：\(chipName) · \(coreDesc) · 架构 `\(arch)`
        - **GPU**：\(hardware.gpu) · 核心数 \(hardware.cores)
        - **Metal 设备**：\(hardware.metal)
        - **内存规格**：\(hardware.memory)
        - **NVMe**：\(hardware.drives)
        - **物理内存**：\(memGB)（页大小 \(pageSizeBytes / 1024) KB）
        - **系统版本**：macOS \(osVersion) (\(osBuild)) · Kernel \(kernelVersion)
        - **储存空间**：Macintosh HD 可用 \(humanSize(disk.available)) / 共 \(humanSize(disk.total))
        - **电源与散热**：\(battLine) · 散热状态：\(monitor.thermalAssessment.title)
        - **实时负载与内存**：Load \(String(format: "%.2f / %.2f / %.2f", monitor.load1, monitor.load5, monitor.load15)) · 内存已用 \(humanSize(monitor.memUsed)) · Swap \(humanSize(monitor.swapUsed))
        - **已安装应用**：\(appCount) 个（其中 Intel 转译 \(intelCount) 个 · Rosetta 2 \(rosettaInstalled ? "已安装" : "未安装")）
        - **开发与 AI 工具链**：\(toolsLine.isEmpty ? "未检测到常用工具" : toolsLine)
        """
    }

    static func collect() -> MacProfile {
        func sysctlStr(_ key: String) -> String {
            Inventory.run("/usr/sbin/sysctl", ["-n", key]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func sysctlInt(_ key: String) -> Int {
            Int(sysctlStr(key)) ?? 0
        }

        let modelID = sysctlStr("hw.model")
        let chip = sysctlStr("machdep.cpu.brand_string")
        let pCores = sysctlInt("hw.perflevel0.physicalcpu")
        let eCores = sysctlInt("hw.perflevel1.physicalcpu")
        let ncpu = sysctlInt("hw.physicalcpu")
        let osVer = sysctlStr("kern.osproductversion")
        let osBuild = sysctlStr("kern.osversion")
        let kernel = sysctlStr("kern.osrelease")
        let arch = Inventory.run("/usr/bin/uname", ["-m"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let gpuStats = SystemMonitor.sampleGPU()
        let battery = readBattery()
        let ssd = readSSDHealth()
        let rosetta = FileManager.default.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
        let tools = detectDevTools()

        return MacProfile(
            modelID: modelID.isEmpty ? "Unknown" : modelID,
            friendlyModel: friendlyModelName(modelID),
            chipName: chip.isEmpty ? "未读取" : chip,
            totalCores: ncpu,
            perfCores: pCores,
            effCores: eCores,
            gpuName: gpuStats.modelName == "Apple GPU" ? "—" : gpuStats.modelName,
            memoryBytes: Int64(ProcessInfo.processInfo.physicalMemory),
            pageSizeBytes: Int64(getpagesize()),
            osVersion: osVer.isEmpty ? ProcessInfo.processInfo.operatingSystemVersionString : osVer,
            osBuild: osBuild.isEmpty ? "—" : osBuild,
            kernelVersion: kernel.isEmpty ? "—" : kernel,
            hostName: ProcessInfo.processInfo.hostName,
            arch: sysctlInt("hw.optional.arm64") == 1 ? "arm64" : (arch.isEmpty ? "未读取" : arch),
            battery: battery,
            ssd: ssd,
            devTools: tools,
            rosettaInstalled: rosetta
        )
    }

    private static func friendlyModelName(_ id: String) -> String {
        let map: [String: String] = [
            "MacBookAir10,1": "MacBook Air (M1)",
            "Mac14,2": "MacBook Air 13\" (M2)",
            "Mac14,15": "MacBook Air 15\" (M2)",
            "Mac15,12": "MacBook Air 13\" (M3)",
            "Mac15,13": "MacBook Air 15\" (M3)",
            "Mac16,12": "MacBook Air 13\" (M4)",
            "Mac16,13": "MacBook Air 15\" (M4)",
            "MacBookPro17,1": "MacBook Pro 13\" (M1)",
            "MacBookPro18,1": "MacBook Pro 16\" (M1 Pro)",
            "MacBookPro18,2": "MacBook Pro 16\" (M1 Max)",
            "MacBookPro18,3": "MacBook Pro 14\" (M1 Pro)",
            "MacBookPro18,4": "MacBook Pro 14\" (M1 Max)",
            "Mac14,7": "MacBook Pro 13\" (M2)",
            "Mac14,9": "MacBook Pro 14\" (M2 Pro)",
            "Mac14,5": "MacBook Pro 14\" (M2 Max)",
            "Mac14,10": "MacBook Pro 16\" (M2 Pro)",
            "Mac14,6": "MacBook Pro 16\" (M2 Max)",
            "Mac15,3": "MacBook Pro 14\" (M3)",
            "Mac15,6": "MacBook Pro 14\" (M3 Pro)",
            "Mac15,8": "MacBook Pro 14\" (M3 Max)",
            "Mac15,7": "MacBook Pro 16\" (M3 Pro)",
            "Mac15,9": "MacBook Pro 16\" (M3 Max)",
            "Mac16,1": "MacBook Pro 14\" (M4)",
            "Mac16,6": "MacBook Pro 14\" (M4 Pro)",
            "Mac16,8": "MacBook Pro 14\" (M4 Max)",
            "Mac16,7": "MacBook Pro 16\" (M4 Pro)",
            "Mac16,5": "MacBook Pro 16\" (M4 Max)",
            "Macmini9,1": "Mac mini (M1)",
            "Mac14,3": "Mac mini (M2)",
            "Mac14,12": "Mac mini (M2 Pro)",
            "Mac16,10": "Mac mini (M4)",
            "Mac16,11": "Mac mini (M4 Pro)",
            "Mac13,1": "Mac Studio (M1 Max)",
            "Mac13,2": "Mac Studio (M1 Ultra)",
            "Mac14,13": "Mac Studio (M2 Max)",
            "Mac14,14": "Mac Studio (M2 Ultra)"
        ]
        return map[id] ?? (id.isEmpty ? "Mac" : "Mac (\(id))")
    }

    private static func readSSDHealth() -> SSDHealthInfo {
        // 1. Session cumulative block I/O from IOKit IOBlockStorageDriver
        var bytesRead: Int64 = 0
        var bytesWritten: Int64 = 0
        var iter: io_iterator_t = 0
        if let matching = IOServiceMatching("IOBlockStorageDriver"),
           IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS {
            defer { IOObjectRelease(iter) }
            var svc = IOIteratorNext(iter)
            while svc != 0 {
                defer {
                    IOObjectRelease(svc)
                    svc = IOIteratorNext(iter)
                }
                var props: Unmanaged<CFMutableDictionary>?
                if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                   let dict = props?.takeRetainedValue() as? [String: Any],
                   let stats = dict["Statistics"] as? [String: Any] {
                    if let r = stats["Bytes (Read)"] as? Int64 { bytesRead = max(bytesRead, r) }
                    else if let r = stats["Bytes (Read)"] as? Int { bytesRead = max(bytesRead, Int64(r)) }
                    if let w = stats["Bytes (Written)"] as? Int64 { bytesWritten = max(bytesWritten, w) }
                    else if let w = stats["Bytes (Written)"] as? Int { bytesWritten = max(bytesWritten, Int64(w)) }
                }
            }
        }

        // 2. diskutil SMART verification & media name
        var mediaName = "—"
        var smartStatus = "SMART 未读取"
        let du = Inventory.run("/usr/sbin/diskutil", ["info", "/"])
        for line in du.split(separator: "\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let k = parts[0].trimmingCharacters(in: .whitespaces)
            let v = parts[1].trimmingCharacters(in: .whitespaces)
            if k == "Device / Media Name" && !v.isEmpty { mediaName = v }
            if k == "SMART Status" && !v.isEmpty {
                smartStatus = v == "Verified" ? "已验证健康 (Verified)" : v
            }
        }

        // 3. Optional lifetime NVMe SMART via smartctl if installed
        let smartctlPaths = ["/opt/homebrew/bin/smartctl", "/opt/homebrew/sbin/smartctl",
                             "/usr/local/bin/smartctl", "/usr/local/sbin/smartctl"]
        var tbw: String? = nil
        var wear: Int? = nil
        var hours: Int? = nil
        let smartBin = smartctlPaths.first { FileManager.default.isExecutableFile(atPath: $0) }
        if let bin = smartBin {
            let out = Inventory.run(bin, ["-a", "disk0"])
            for line in out.split(separator: "\n") {
                let t = line.trimmingCharacters(in: .whitespaces)
                if t.hasPrefix("Data Units Written:") {
                    if let lb = t.firstIndex(of: "["), let rb = t.firstIndex(of: "]"), lb < rb {
                        tbw = String(t[t.index(after: lb)..<rb])
                    }
                } else if t.hasPrefix("Percentage Used:") {
                    let num = t.replacingOccurrences(of: "Percentage Used:", with: "")
                        .replacingOccurrences(of: "%", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    wear = Int(num)
                } else if t.hasPrefix("Power On Hours:") {
                    let num = t.replacingOccurrences(of: "Power On Hours:", with: "")
                        .replacingOccurrences(of: ",", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    hours = Int(num)
                }
            }
        }

        return SSDHealthInfo(
            mediaName: mediaName,
            smartStatus: smartStatus,
            sessionBytesRead: bytesRead,
            sessionBytesWritten: bytesWritten,
            lifetimeTBW: tbw,
            wearPercentUsed: wear,
            powerOnHours: hours,
            hasSmartctl: smartBin != nil
        )
    }

    private static func readBattery() -> BatteryInfo {
        let batt = Inventory.run("/usr/bin/pmset", ["-g", "batt"])
        let present = batt.contains("InternalBattery")
        let onAC = batt.isEmpty || batt.contains("AC Power")
        let charging = batt.contains("; charging;")
        var percent = -1
        if let r = batt.range(of: #"\d+%"#, options: .regularExpression) {
            percent = Int(batt[r].dropLast()) ?? -1
        }
        var cycles: Int? = nil
        var healthPct: Int? = nil
        var maxCap:Int?, designCap:Int?
        if present {
            let io = Inventory.run("/usr/sbin/ioreg", ["-rn", "AppleSmartBattery"])

            for line in io.split(separator: "\n") {
                let s = line.trimmingCharacters(in: .whitespaces)
                if s.hasPrefix("\"CycleCount\" =") {
                    cycles = Int(s.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? "")
                } else if s.hasPrefix("\"AppleRawMaxCapacity\" =") {
                    maxCap = Int(s.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? "")
                } else if s.hasPrefix("\"DesignCapacity\" =") {
                    designCap = Int(s.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? "")
                }
            }
            if let mc = maxCap, let dc = designCap, dc > 0 {
                healthPct = min(100, Int(round(Double(mc) / Double(dc) * 100)))
            }
        }
        return BatteryInfo(present: present, percent: percent, charging: charging, onAC: onAC,
                           cycleCount: cycles, maxCapacityPct: healthPct, fullCapacity:maxCap, designCapacity:designCap)
    }

    private static func detectDevTools() -> [DevToolStatus] {
        let candidates: [(String, [String], [String])] = [
            ("Xcode CLT", ["/Library/Developer/CommandLineTools/usr/bin/swiftc", "/usr/bin/swiftc"], ["--version"]),
            ("Homebrew", ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"], ["--version"]),
            ("Python 3", ["/opt/homebrew/bin/python3", "/usr/local/bin/python3", "/usr/bin/python3"], ["--version"]),
            ("uv", ["/opt/homebrew/bin/uv", NSHomeDirectory() + "/.local/bin/uv", "/usr/local/bin/uv"], ["--version"]),
            ("Node.js", ["/opt/homebrew/bin/node", "/usr/local/bin/node"], ["--version"]),
            ("Git", ["/opt/homebrew/bin/git", "/usr/bin/git"], ["--version"]),
            ("Docker", ["/usr/local/bin/docker", "/opt/homebrew/bin/docker", "/Applications/Docker.app/Contents/Resources/bin/docker"], ["--version"]),
            ("Ollama", ["/opt/homebrew/bin/ollama", "/usr/local/bin/ollama"], ["--version"])
        ]
        var out: [DevToolStatus] = []
        for (name, paths, args) in candidates {
            if let found = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) {
                let raw = Inventory.run(found, args)
                let firstLine = raw.split(separator: "\n").first.map(String.init) ?? "已安装"
                let clean = firstLine
                    .replacingOccurrences(of: "Apple Swift version ", with: "Swift ")
                    .replacingOccurrences(of: "git version ", with: "")
                    .replacingOccurrences(of: "Docker version ", with: "")
                    .replacingOccurrences(of: "Homebrew ", with: "")
                    .trimmingCharacters(in: .whitespaces)
                let short = clean.count > 26 ? String(clean.prefix(26)) + "…" : clean
                out.append(DevToolStatus(name: name, installed: true, detail: short.isEmpty ? "已安装" : short, path: found))
            } else {
                out.append(DevToolStatus(name: name, installed: false, detail: "未安装", path: ""))
            }
        }
        return out
    }
}
