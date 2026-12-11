import Foundation
import AppKit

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
    let devTools: [DevToolStatus]
    let rosettaInstalled: Bool

    static func empty() -> MacProfile {
        MacProfile(
            modelID: "—", friendlyModel: "Mac", chipName: "正在读取…",
            totalCores: ProcessInfo.processInfo.activeProcessorCount,
            perfCores: 0, effCores: 0, gpuName: "Apple GPU",
            memoryBytes: Int64(ProcessInfo.processInfo.physicalMemory),
            pageSizeBytes: Int64(getpagesize()),
            osVersion: "—", osBuild: "—", kernelVersion: "—",
            hostName: ProcessInfo.processInfo.hostName,
            arch: "arm64",
            battery: BatteryInfo(present: false, percent: 100, charging: false, onAC: true, cycleCount: nil, maxCapacityPct: nil),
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
        if gb >= 60 {
            return ("高配统一内存 (\(Int(round(gb))) GB)",
                    "可流畅本地运行 32B–70B (4-bit) 大模型，多任务余量充裕。",
                    "适合 14B–32B QLoRA 微调或 7B 全参数微调。")
        } else if gb >= 30 {
            return ("中大型统一内存 (\(Int(round(gb))) GB)",
                    "适合 14B–32B (4-bit) 本地推理，7B–8B 可开大上下文。",
                    "推荐 7B–14B 4-bit QLoRA（MLX / PyTorch MPS），开启 Gradient Checkpointing。")
        } else if gb >= 14 {
            return ("主流统一内存 (\(Int(round(gb))) GB)",
                    "最适合 3B–8B (4-bit) 量化模型推理（MLX / Ollama / llama.cpp）。",
                    "微调建议选 1.5B–7B 4-bit LoRA/QLoRA，micro batch 设 1–2 并配合梯度累积，避免触发 Swap。")
        } else {
            return ("紧凑统一内存 (\(Int(round(gb))) GB)",
                    "建议运行 1.5B–3B (4-bit) 轻量端侧模型。",
                    "本地训练建议仅跑轻量脚本/小模型，大模型优先用云端 GPU。")
        }
    }

    func markdownReport(disk: DiskSpace, monitor: SystemMonitor, appCount: Int, intelCount: Int) -> String {
        let memGB = String(format: "%.0f GB", Double(memoryBytes) / (1024 * 1024 * 1024))
        let coreDesc = perfCores > 0 ? "\(totalCores) 核 (\(perfCores) 性能核 + \(effCores) 能效核)" : "\(totalCores) 核"
        let toolsLine = devTools.filter { $0.installed }.map { "\($0.name) (\($0.detail))" }.joined(separator: ", ")
        let battLine = battery.present
            ? "\(battery.percent)% · \(battery.onAC ? "交流电" : "电池")\(battery.cycleCount.map { " · 循环 \($0) 次" } ?? "")"
            : "台式 Mac (交流电)"
        return """
        ## My Mac 硬件与环境报告（由 AppLens 生成）
        - **机型**：\(friendlyModel) (`\(modelID)`)
        - **芯片**：\(chipName) · \(coreDesc) · 架构 `\(arch)`
        - **GPU**：\(gpuName)
        - **统一内存**：\(memGB)（页大小 \(pageSizeBytes / 1024) KB）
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
        let ncpu = max(sysctlInt("hw.ncpu"), ProcessInfo.processInfo.activeProcessorCount)
        let osVer = sysctlStr("kern.osproductversion")
        let osBuild = sysctlStr("kern.osversion")
        let kernel = sysctlStr("kern.osrelease")
        let arch = Inventory.run("/usr/bin/uname", ["-m"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let gpuStats = SystemMonitor.sampleGPU()
        let battery = readBattery()
        let rosetta = FileManager.default.fileExists(atPath: "/Library/Apple/usr/share/rosetta/rosetta")
        let tools = detectDevTools()

        return MacProfile(
            modelID: modelID.isEmpty ? "Unknown" : modelID,
            friendlyModel: friendlyModelName(modelID),
            chipName: chip.isEmpty ? "Apple Silicon" : chip,
            totalCores: ncpu,
            perfCores: pCores,
            effCores: eCores,
            gpuName: gpuStats.modelName,
            memoryBytes: Int64(ProcessInfo.processInfo.physicalMemory),
            pageSizeBytes: Int64(getpagesize()),
            osVersion: osVer.isEmpty ? ProcessInfo.processInfo.operatingSystemVersionString : osVer,
            osBuild: osBuild.isEmpty ? "—" : osBuild,
            kernelVersion: kernel.isEmpty ? "—" : kernel,
            hostName: ProcessInfo.processInfo.hostName,
            arch: arch.isEmpty ? "arm64" : arch,
            battery: battery,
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

    private static func readBattery() -> BatteryInfo {
        let batt = Inventory.run("/usr/bin/pmset", ["-g", "batt"])
        let present = batt.contains("InternalBattery")
        let onAC = batt.isEmpty || batt.contains("AC Power")
        let charging = batt.contains("charging;") && !batt.contains("discharging;")
        var percent = 100
        if let r = batt.range(of: #"\d+%"#, options: .regularExpression) {
            percent = Int(batt[r].dropLast()) ?? 100
        }
        var cycles: Int? = nil
        var healthPct: Int? = nil
        if present {
            let io = Inventory.run("/usr/sbin/ioreg", ["-rn", "AppleSmartBattery"])
            var maxCap: Int? = nil
            var designCap: Int? = nil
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
                           cycleCount: cycles, maxCapacityPct: healthPct)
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
