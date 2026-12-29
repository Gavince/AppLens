import SwiftUI

extension ContentView {
    var watchedProcessArea: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "pin")
                    .foregroundStyle(T.accent)
                if let process = monitor.watchedProcess {
                    Text(process.name)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Text("#\(process.identity.pid)")
                        .monospacedDigit()
                        .foregroundStyle(T.text2)
                    Text(monitor.paused && process.status != .ended ? "已暂停" : process.status.title)
                        .foregroundStyle(process.status == .unavailable ? T.amber : T.text2)
                    if let time = process.sampledAt {
                        Text(time.formatted(date: .omitted, time: .standard))
                            .foregroundStyle(T.text2)
                            .monospacedDigit()
                            .help("最后一次有效采样时间")
                    }
                } else {
                    Text("固定进程")
                        .fontWeight(.semibold)
                }
                Spacer(minLength: 6)
                if monitor.watchedProcess != nil {
                    Button("取消固定") { monitor.clearWatchedProcess() }
                        .buttonStyle(GhostButtonStyle())
                }
                Button(monitor.watchedProcess == nil ? "选择进程" : "更换进程") {
                    ui.processPickerQuery = ""
                    ui.showProcessPicker = true
                    if monitor.processes.isEmpty { monitor.tick() }
                }
                .buttonStyle(GhostButtonStyle())
                .popover(isPresented: $ui.showProcessPicker, arrowEdge: .top) {
                    processPicker
                }
            }

            if let process = monitor.watchedProcess {
                watchedProcessMetrics(process)
            }
        }
        .font(.system(size: 11.5))
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(T.layer1)
    }

    private func watchedProcessMetrics(_ process: WatchedProcess) -> some View {
        let processCPU = process.cpuPercent.map { String(format: "%.1f%%", $0) } ?? "—"
        let memory: String = if let used = process.host?.memoryUsed, let total = process.host?.memoryTotal {
            "\(humanSize(used)) / \(humanSize(total))"
        } else {
            "—"
        }
        let swapRate = process.host?.swapBytesPerSecond.map { rate in
            String(format: "%+.1f MiB/s", rate / 1_048_576)
        }

        return HStack(spacing: 14) {
            watchMetric("进程 CPU", value: processCPU)
                .help("一个逻辑核心满载为 100%")
            watchMetric("进程驻留内存", value: process.residentBytes.map(humanSize) ?? "—")
                .help("进程的驻留内存（RSS），包含共享内存页。")
            watchMetric("整机物理内存", value: memory)
            watchMetric("整机 Swap", value: process.host?.swapUsed.map(humanSize) ?? "—", detail: swapRate)
        }
    }

    private func watchMetric(_ title: String, value: String, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(T.text2)
            HStack(spacing: 5) {
                Text(value).fontWeight(.semibold)
                if let detail {
                    Text(detail)
                        .font(.system(size: 10))
                        .foregroundStyle(T.text2)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var processPicker: some View {
        let query = ui.processPickerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let pidQuery = query.hasPrefix("#") ? String(query.dropFirst()) : query
        let candidates = monitor.processes.filter { process in
            query.isEmpty || process.name.localizedCaseInsensitiveContains(query)
                || (!pidQuery.isEmpty && String(process.pid).hasPrefix(pidQuery))
        }
        .sorted {
            if $0.cpu != $1.cpu { return $0.cpu > $1.cpu }
            if $0.rss != $1.rss { return $0.rss > $1.rss }
            return $0.pid < $1.pid
        }
        return VStack(alignment: .leading, spacing: 10) {
            TextField("按进程名或 PID 搜索", text: $ui.processPickerQuery)
                .textFieldStyle(.roundedBorder)
            if candidates.isEmpty {
                Text(monitor.processes.isEmpty ? "尚无可用进程样本" : "没有匹配的进程")
                    .foregroundStyle(T.text2)
                    .padding(.vertical, 14)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(candidates.prefix(80))) { process in
                            Button {
                                ui.showProcessPicker = false
                                pinProcess(process)
                            } label: {
                                HStack(spacing: 8) {
                                    Text(process.name)
                                        .lineLimit(1)
                                    Text("#\(process.pid)")
                                        .foregroundStyle(T.text2)
                                    Spacer()
                                    Text(humanSize(process.rss))
                                        .foregroundStyle(T.text2)
                                }
                                .monospacedDigit()
                                .padding(.horizontal, 6)
                                .padding(.vertical, 5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                if candidates.count > 80 {
                    Text("显示前 80 个进程，可按名称或 PID 缩小范围。")
                        .foregroundStyle(T.text2)
                }
            }
        }
        .font(.system(size: 11.5))
        .padding(12)
        .frame(width: 370, height: 300)
    }

    func pinProcess(_ candidate: ChildProcess) {
        if !monitor.watchProcess(candidate) {
            showToast("无法读取该进程。请刷新后重试。", isWarning: true)
        }
    }

    func processPinButton(_ candidate: ChildProcess) -> some View {
        Button { pinProcess(candidate) } label: {
            Image(systemName: "pin")
                .font(.system(size: 11))
                .foregroundStyle(T.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("固定 \(candidate.name)，PID \(candidate.pid)")
        .help("固定查看此进程")
    }
}

extension ChildProcess {
    var liveID: String { "pid:\(pid):\(name)" }
}

private final class ProcessLocationState: ObservableObject {
    @Published var directory: String?
    @Published var birth: UInt64?
    @Published var checked = false
}

struct ProcessLocation: View {
    let child: ChildProcess
    let ports: [PortItem]
    let scanning: Bool
    let projects: [String]
    let refresh: () -> Void
    let openProject: (String) -> Void
    var openServices: (() -> Void)? = nil
    var openLaunch: (() -> Void)? = nil
    var launchPrograms: [String] = []
    @StateObject private var state = ProcessLocationState()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text("工作目录").font(.headline)
            if let path = state.directory {
                Text(path).textSelection(.enabled).font(.caption)
                Button("在访达中打开") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                if let project = projects.filter({ path == $0 || path.hasPrefix($0 + "/") })
                    .max(by: { $0.count < $1.count }) {
                    Button("查看项目 · " + URL(fileURLWithPath: project).lastPathComponent) {
                        openProject(project)
                    }
                }
            } else {
                Text(state.checked ? "目录不可用或进程已结束" : "读取中…").foregroundStyle(.secondary)
            }
            Divider()
            Text("TCP 监听端口").font(.headline)
            let matches = ports.filter { $0.pid == child.pid && $0.birth != nil && $0.birth == state.birth }
            if scanning || !state.checked {
                ProgressView().controlSize(.small)
            } else if matches.isEmpty {
                Text("未发现可确认的监听端口").foregroundStyle(.secondary)
            } else {
                ForEach(matches) { port in
                    Text(port.addresses.map { $0 + ":" + String(port.port) }.joined(separator: " · ")).monospacedDigit().textSelection(.enabled)
                }
                if let openServices {
                    Button("查看服务与端口", action: openServices)
                }
            }
            if launchPrograms.contains(where: { child.name.localizedCaseInsensitiveContains(URL(fileURLWithPath: $0).lastPathComponent) || ($0 as NSString).lastPathComponent == child.name }),
               let openLaunch {
                Button("查看启动项", action: openLaunch)
            }
            Text("选中时采样").font(.caption).foregroundStyle(.secondary)
        }
        .task {
            refresh()
            let process = child
            let result = await Task.detached(priority: .utility) { () -> (UInt64?, String?) in
                guard let identity = process.currentIdentity() else { return (nil, nil) }
                let output = Inventory.run("/usr/sbin/lsof", ["-a", "-p", String(process.pid), "-d", "cwd", "-Fn"])
                let path = output.split(separator: "\n").first { $0.hasPrefix("n/") }
                guard process.currentIdentity() == identity else { return (nil, nil) }
                return (identity.birthKey, path.map { String($0.dropFirst()) })
            }.value
            guard !Task.isCancelled else { return }
            state.birth = result.0
            state.directory = result.1
            state.checked = true
        }
    }
}
