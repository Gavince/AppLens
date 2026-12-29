import Foundation

enum ProcessDisplay {
    private static let interpreters: Set<String> = [
        "python", "python3", "uv", "conda", "poetry", "pipenv", "pip", "node", "ruby", "perl", "bash", "zsh", "sh"
    ]

    static func name(executable: String, arguments: [String]?) -> String {
        let fallback = (executable as NSString).lastPathComponent
        guard let arguments, !arguments.isEmpty else { return fallback }

        var index = 0
        while index < arguments.count {
            let token = arguments[index]
            let base = (token as NSString).lastPathComponent
            let low = base.lowercased()

            if token == "-c" { return fallback }
            if token == "-m" {
                let next = index + 1
                guard next < arguments.count else { return fallback }
                return arguments[next]
            }
            if token.hasPrefix("-") {
                index += 1
                continue
            }
            if isInterpreter(low) || low == "run" {
                index += 1
                continue
            }
            return base
        }
        return fallback
    }

    static func isInterpreter(_ name: String) -> Bool {
        interpreters.contains(name) || name.hasPrefix("python3.")
    }
}

enum LiveProcessList {
    static func groups(appGroups: [RunningGroup], computeProcesses: [ChildProcess]) -> [RunningGroup] {
        var result = appGroups
        let existing = Set(appGroups.map(\.path))
        for proc in computeProcesses where proc.cpu >= 0.4 || proc.rss >= 40 * 1024 * 1024 {
            let path = "pid:\(proc.pid)"
            guard !existing.contains(path) else { continue }
            result.append(RunningGroup(path: path, name: proc.name, cpu: proc.cpu, rss: proc.rss,
                                       procs: 1, children: [proc]))
        }
        return result
    }
}

enum TrainingDetect {
    static func shouldStart(compute: [ChildProcess], gpuUtilization: Int, gpuAvailable: Bool) -> Bool {
        if compute.contains(where: { $0.cpu >= 15.0 || $0.rss >= 300 * 1024 * 1024 }) {
            return true
        }
        return gpuAvailable && gpuUtilization >= 30
    }

    static func shouldKeepSampling(livePage: Bool, trainingMode: Bool) -> Bool {
        livePage || trainingMode
    }

    static func shouldAutoEnable(detected: Bool, userDisabled: Bool, currentlyOn: Bool) -> Bool {
        detected && !userDisabled && !currentlyOn
    }
}
