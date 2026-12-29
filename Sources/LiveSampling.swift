import Foundation

func liveBytes(_ bytes: Int64) -> String {
    let mib = Double(bytes) / 1_048_576
    return mib >= 1024 ? String(format: "%.2f GiB", mib / 1024) : String(format: "%.1f MiB", mib)
}

struct HostTicks {
    let ticks: [UInt32]

    static func read() -> Self? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        return Self(ticks: [t.0,t.1,t.2,t.3])
    }

    func utilization(since previous: Self) -> Double? {
        let delta = zip(ticks, previous.ticks).map { Double($0 &- $1) }
        let total = delta.reduce(0,+)
        return total > 0 ? 1 - delta[Int(CPU_STATE_IDLE)] / total : nil
    }

    static func pressure() -> Int32 {
        var level: Int32 = 0
        var size = MemoryLayout.size(ofValue: level)
        return sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 ? level : 0
    }
}

extension RunningGroup {
    var individual: Bool { path.hasPrefix("pid:") }
    var developmentTool: Bool {
        let key = name.lowercased()
        return ["python","node","uv","cargo","rustc","go","ruby","java","deno","bun","swift","docker","xcode","code","cursor","codex","claude","antigravity","grok build","deepseek harness","ollama","lm studio","gemini","mlx","llama-server","jupyter"].contains(key)
            || key.hasPrefix("python3") || key.hasPrefix("mlx.") || key.hasPrefix("ollama ")
            || key.contains("lerobot") || key.contains("torch") || key.contains("mlx")
            || key.hasSuffix("-train") || key.hasSuffix("_train")
    }
}
