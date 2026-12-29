import Foundation

@main
struct TrainingMonitorTests {
    static func main() {
        displayNames()
        cliGroups()
        autoMonitor()
        developmentNames()
        print("Training monitor passed")
    }

    static func displayNames() {
        precondition(ProcessDisplay.name(executable: "/opt/homebrew/bin/python3", arguments: nil) == "python3")
        precondition(ProcessDisplay.name(
            executable: "/opt/fixtures/Documents/Sample Project/.lelab-tools/lelab/bin/python",
            arguments: [
                "/opt/fixtures/Documents/Sample Project/.lelab-tools/lelab/bin/python",
                "/opt/fixtures/Documents/Sample Project/.lelab-tools/lelab/bin/lerobot-train",
                "--policy.device=mps"
            ]
        ) == "lerobot-train")
        precondition(ProcessDisplay.name(
            executable: "/usr/bin/python3",
            arguments: ["python3", "-m", "mlx_lm.lora", "--model", "foo"]
        ) == "mlx_lm.lora")
        precondition(ProcessDisplay.name(
            executable: "/usr/bin/python3",
            arguments: ["python3", "-c", "print(1)"]
        ) == "python3")
        precondition(ProcessDisplay.name(
            executable: "/opt/homebrew/bin/uv",
            arguments: ["uv", "run", "lerobot-train", "--steps=10"]
        ) == "lerobot-train")
    }

    static func cliGroups() {
        let train = ChildProcess(pid: 22856, name: "lerobot-train", cpu: 33.5, rss: 240 * 1024 * 1024, sampledAt: Date())
        let idle = ChildProcess(pid: 9, name: "zsh", cpu: 0.1, rss: 4 * 1024 * 1024, sampledAt: Date())
        let groups = LiveProcessList.groups(appGroups: [], computeProcesses: [train, idle])
        precondition(groups.map(\.name) == ["lerobot-train"])
        precondition(groups[0].individual)
        precondition(groups[0].children.first?.pid == 22856)
        precondition(groups[0].id == "pid:22856")
    }

    static func autoMonitor() {
        let train = ChildProcess(pid: 22856, name: "lerobot-train", cpu: 33.5, rss: 240 * 1024 * 1024, sampledAt: Date())
        precondition(TrainingDetect.shouldStart(compute: [train], gpuUtilization: 10, gpuAvailable: true))
        precondition(TrainingDetect.shouldStart(compute: [], gpuUtilization: 86, gpuAvailable: true))
        precondition(!TrainingDetect.shouldStart(compute: [], gpuUtilization: 12, gpuAvailable: true))
        precondition(!TrainingDetect.shouldStart(
            compute: [ChildProcess(pid: 1, name: "python", cpu: 2, rss: 40 * 1024 * 1024, sampledAt: Date())],
            gpuUtilization: 8,
            gpuAvailable: true
        ))
        precondition(TrainingDetect.shouldKeepSampling(livePage: false, trainingMode: true))
        precondition(TrainingDetect.shouldKeepSampling(livePage: true, trainingMode: false))
        precondition(!TrainingDetect.shouldKeepSampling(livePage: false, trainingMode: false))
        precondition(TrainingDetect.shouldAutoEnable(detected: true, userDisabled: false, currentlyOn: false))
        precondition(!TrainingDetect.shouldAutoEnable(detected: true, userDisabled: true, currentlyOn: false))
        precondition(!TrainingDetect.shouldAutoEnable(detected: false, userDisabled: false, currentlyOn: false))
        precondition(!TrainingDetect.shouldAutoEnable(detected: true, userDisabled: false, currentlyOn: true))
    }

    static func developmentNames() {
        let group = RunningGroup(path: "pid:22856", name: "lerobot-train", cpu: 33, rss: 1, procs: 1, children: [])
        precondition(group.developmentTool)
        precondition(RunningGroup(path: "pid:1", name: "python", cpu: 1, rss: 1, procs: 1, children: []).developmentTool)
        precondition(!RunningGroup(path: "/Applications/Safari.app", name: "Safari", cpu: 1, rss: 1, procs: 1, children: []).developmentTool)
    }
}
