import SwiftUI
import AppKit

struct Sparkline: View {
    let values: [Double]
    let color: Color
    var fixedRange: ClosedRange<Double>? = nil

    var body: some View {
        GeometryReader { geo in
            if values.count >= 2 {
                let lo = fixedRange?.lowerBound ?? (values.min() ?? 0)
                let hi = fixedRange?.upperBound ?? max(values.max() ?? 1, lo + 0.01)
                let span = max(hi - lo, 0.001)
                let w = geo.size.width
                let h = geo.size.height

                let pts: [CGPoint] = values.enumerated().map { idx, val in
                    let x = w * CGFloat(idx) / CGFloat(values.count - 1)
                    let norm = min(max((val - lo) / span, 0), 1)
                    let y = h * (1 - CGFloat(norm))
                    return CGPoint(x: x, y: y)
                }

                Path { path in
                    path.move(to: CGPoint(x: pts[0].x, y: h))
                    for pt in pts { path.addLine(to: pt) }
                    path.addLine(to: CGPoint(x: pts[pts.count - 1].x, y: h))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.22), color.opacity(0.02)],
                                     startPoint: .top, endPoint: .bottom))

                Path { path in
                    path.move(to: pts[0])
                    for pt in pts.dropFirst() { path.addLine(to: pt) }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

extension ContentView {
    var filteredRunningGroups: [RunningGroup] {
        var list = monitor.groups
        switch ui.liveFilter {
        case .all:       break
        case .heavyMem:  list = list.filter { $0.rss >= 500 * 1024 * 1024 }
        case .heavyCPU:  list = list.filter { $0.cpu >= 10.0 }
        case .multiProc: list = list.filter { $0.procs >= 5 }
        }
        if !ui.query.isEmpty {
            let q = ui.query.lowercased()
            list = list.filter {
                $0.name.lowercased().contains(q) || $0.path.lowercased().contains(q)
            }
        }
        let asc = ui.liveSortAscending
        switch ui.liveSortKey {
        case .memory:
            return list.sorted { asc ? $0.rss < $1.rss : $0.rss > $1.rss }
        case .cpu:
            return list.sorted {
                if abs($0.cpu - $1.cpu) > 0.2 { return asc ? $0.cpu < $1.cpu : $0.cpu > $1.cpu }
                return $0.rss > $1.rss
            }
        case .procs:
            return list.sorted {
                if $0.procs != $1.procs { return asc ? $0.procs < $1.procs : $0.procs > $1.procs }
                return $0.rss > $1.rss
            }
        case .name:
            return list.sorted {
                let cmp = $0.name.localizedStandardCompare($1.name)
                return asc ? cmp == .orderedAscending : cmp == .orderedDescending
            }
        }
    }

    var selectedRunningGroup: RunningGroup? {
        guard let id = ui.selectedRunningID else { return nil }
        return monitor.groups.first { $0.id == id }
    }

    var liveArea: some View {
        let maxRss = max(filteredRunningGroups.map(\.rss).max() ?? 1, 1)
        return VStack(spacing: 0) {
            liveTopBar
            Divider().overlay(T.border1)
            watchedProcessArea
            Divider().overlay(T.border1)
            if ui.trainingMode {
                trainingMetricsRow
                Divider().overlay(T.border1)
                computeProcessesStrip
            } else {
                liveMetricsRow
            }
            Divider().overlay(T.border1)
            liveFilterBar
            Divider().overlay(T.border1)
            liveColumnHeader
            Divider().overlay(T.border1)

            if filteredRunningGroups.isEmpty {
                ContentUnavailableView(
                    monitor.groups.isEmpty ? "正在采样实时进程…" : "当前筛选下没有匹配的应用",
                    systemImage: "waveform.path.ecg",
                    description: Text(monitor.groups.isEmpty ? "请稍候片刻" : "试试切换上方筛选条件或清空搜索词"))
            } else {
                List(filteredRunningGroups) { g in
                    liveRow(g, maxRss: maxRss)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var liveTopBar: some View {
        let intervalText = monitorInterval == floor(monitorInterval)
            ? "\(Int(monitorInterval))"
            : String(format: "%.1f", monitorInterval)
        return HStack(spacing: 9) {
            Circle()
                .fill(monitor.paused ? T.amber : T.green)
                .frame(width: 7, height: 7)
            Text("实时运行状态")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Text(monitor.paused ? "已暂停刷新" : "每 \(intervalText) 秒刷新 · \(monitor.groups.count) 个活跃应用")
                .font(.system(size: 11)).foregroundStyle(T.text3)
            Spacer(minLength: 6)
            if ui.trainingMode {
                Button {
                    monitor.setPreventSleep(!monitor.preventSleep)
                    showToast(monitor.preventSleep ? "已开启训练防休眠（训练结束后自动恢复）" : "已关闭防休眠")
                } label: {
                    Label(monitor.preventSleep ? "防休眠 · 开" : "防休眠",
                          systemImage: monitor.preventSleep ? "cup.and.saucer.fill" : "moon.zzz")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(monitor.preventSleep ? .white : T.amber)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(monitor.preventSleep ? T.amber : T.amber.opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(T.amber.opacity(monitor.preventSleep ? 0 : 0.30), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .help("调用系统 caffeinate 防止合盖/闲置休眠中断训练，关闭应用后自动释放")
            }

            Button {
                ui.trainingMode.toggle()
            } label: {
                Label(ui.trainingMode ? "训练模式 · 开" : "训练模式", systemImage: "cpu.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(ui.trainingMode ? .white : T.purple)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(ui.trainingMode ? T.purple : T.purple.opacity(0.12), in: Capsule())
                    .overlay(Capsule().strokeBorder(T.purple.opacity(ui.trainingMode ? 0 : 0.30), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("开启 Mac 模型训练专属指标（GPU 利用率、Swap 增速、热节流、Python/MLX 进程）")

            Button {
                monitor.togglePause()
            } label: {
                Label(monitor.paused ? "继续" : "暂停", systemImage: monitor.paused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(GhostButtonStyle())

            Button {
                monitor.tick()
            } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(GhostButtonStyle())
            .help("立即采样一次")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var liveMetricsRow: some View {
        let loadAssess = monitor.loadAssessment
        let memAssess = monitor.memoryAssessment
        let swapColor: Color = monitor.swapUsed > 10 * 1024 * 1024 * 1024
            ? T.red
            : (monitor.swapUsed > 2 * 1024 * 1024 * 1024 ? T.amber : T.green)
        let swapStatus = monitor.swapUsed > 10 * 1024 * 1024 * 1024
            ? "交换偏高"
            : (monitor.swapUsed > 100 * 1024 * 1024 ? "使用中" : "几乎未用")

        return HStack(spacing: 10) {
            liveMetric("处理器负载 (\(monitor.cpuCores) 核)",
                       loadAssess.title,
                       subValue: String(format: "%.2f · %.2f · %.2f", monitor.load1, monitor.load5, monitor.load15),
                       color: loadAssess.level >= 2 ? T.red : (loadAssess.level == 1 ? T.amber : T.green),
                       history: monitor.loadHistory,
                       sparkColor: T.blue)
            liveMetric("物理内存",
                       memAssess.title,
                       subValue: "\(humanSize(monitor.memUsed)) / \(humanSize(monitor.memTotal))",
                       color: memAssess.level >= 2 ? T.red : (memAssess.level == 1 ? T.amber : T.green),
                       history: monitor.memHistory,
                       sparkColor: memAssess.level >= 2 ? T.red : T.green,
                       fixedRange: 0...1)
            liveMetric("虚拟内存 (Swap)",
                       swapStatus,
                       subValue: monitor.swapTotal > 0
                           ? "\(humanSize(monitor.swapUsed)) / \(humanSize(monitor.swapTotal))"
                           : "未分配交换文件",
                       color: swapColor,
                       history: monitor.swapHistory,
                       sparkColor: swapColor,
                       fixedRange: 0...1)
        }
        .padding(12)
    }

    private var trainingMetricsRow: some View {
        let gpuUtil = monitor.gpu.deviceUtilization
        let gpuColor: Color = gpuUtil >= 80 ? T.green : (gpuUtil >= 25 ? T.blue : T.text2)
        let memRatio = monitor.memTotal > 0 ? Double(monitor.memUsed) / Double(monitor.memTotal) : 0
        let memColor: Color = memRatio >= 0.85 ? T.red : (memRatio >= 0.75 ? T.amber : T.green)
        let swapMBPerSec = monitor.swapDeltaPerSec / (1024 * 1024)
        let swapGrowing = swapMBPerSec > 2.0
        let swapColor: Color = swapGrowing || monitor.swapUsed > 10 * 1024 * 1024 * 1024
            ? T.red
            : (monitor.swapUsed > 2 * 1024 * 1024 * 1024 ? T.amber : T.green)
        let swapBadge = swapGrowing
            ? String(format: "+%.0f MB/s", swapMBPerSec)
            : (monitor.swapUsed > 10 * 1024 * 1024 * 1024 ? "Swap 偏高" : "稳定")
        let thermal = monitor.thermalAssessment
        let thermalColor: Color = thermal.level >= 2 ? T.red : (thermal.level == 1 ? T.amber : T.green)

        return HStack(spacing: 8) {
            liveMetric("Apple GPU",
                       monitor.gpu.available ? "\(gpuUtil)%" : "待采样",
                       subValue: monitor.gpu.inUseMemory > 0
                           ? "显存 \(humanSize(monitor.gpu.inUseMemory))"
                           : monitor.gpu.modelName,
                       color: gpuColor,
                       history: monitor.gpuHistory,
                       sparkColor: T.purple,
                       fixedRange: 0...1)

            liveMetric("统一内存红线",
                       "\(Int(memRatio * 100))%",
                       subValue: "可用 \(humanSize(monitor.memBreakdown.available))",
                       color: memColor,
                       history: monitor.memHistory,
                       sparkColor: memColor,
                       fixedRange: 0...1)

            liveMetric("Swap 增速",
                       swapBadge,
                       subValue: "已用 \(humanSize(monitor.swapUsed))",
                       color: swapColor,
                       history: monitor.swapHistory,
                       sparkColor: swapColor,
                       fixedRange: 0...1)

            liveMetric("散热与节流",
                       thermal.title,
                       subValue: String(format: "负载 %.1f / %d 核", monitor.load1, monitor.cpuCores),
                       color: thermalColor,
                       history: monitor.loadHistory,
                       sparkColor: thermalColor)
        }
        .padding(12)
    }

    private var computeProcessesStrip: some View {
        let stageColor: Color = {
            switch monitor.trainingStage {
            case .ready:     return T.text3
            case .warmup:    return T.blue
            case .running:   return T.green
            case .warning:   return T.red
            case .completed: return T.purple
            }
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text(monitor.trainingStage.label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(stageColor)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(stageColor.opacity(0.14), in: Capsule())
                if monitor.session.startedAt != nil {
                    Text("\(monitor.session.processName) · 已监控 \(monitor.session.durationText)")
                        .font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(T.text1)
                } else {
                    Text(monitor.watchedProcess == nil ? "命令行训练 / 算力进程" : "训练模式跟踪固定进程")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text1)
                }
                Spacer()
                Text("\(monitor.computeProcesses.count) 个活跃")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(T.text3)
            }

            if monitor.computeProcesses.isEmpty {
                Text("暂未发现活跃的命令行算力进程，可通过「选择进程」手动固定。")
                    .font(.system(size: 10.5)).foregroundStyle(T.text3)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(monitor.computeProcesses.prefix(8)) { p in
                            HStack(spacing: 7) {
                                Text("#\(p.pid)")
                                    .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(T.text3)
                                Text(p.name)
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text1)
                                Text(String(format: "%.0f%%", p.cpu))
                                    .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                                    .foregroundStyle(p.cpu > 50 ? T.purple : T.blue)
                                Text(humanSize(p.rss))
                                    .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(T.text2)
                                processPinButton(p)
                                Button {
                                    let ok = p.currentIdentity() != nil && SystemMonitor.sendInterrupt(pid: p.pid)
                                    showToast(ok ? "已向 #\(p.pid) (\(p.name)) 发送 SIGINT (Ctrl+C)" : "发送中断信号失败",
                                              isWarning: !ok)
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
                                } label: {
                                    Image(systemName: "stop.circle.fill")
                                        .font(.system(size: 11))
                                        .foregroundStyle(T.red.opacity(0.85))
                                }
                                .buttonStyle(.plain)
                                .help("发送 SIGINT (等同于 Ctrl+C，优雅中断并允许保存 Checkpoint)")
                            }
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(T.purple.opacity(0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(T.purple.opacity(0.24), lineWidth: 1))
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(T.purple.opacity(0.04))
    }

    private var liveFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(LiveFilter.allCases) { f in
                    let active = ui.liveFilter == f
                    let count = liveFilterCount(f)
                    Button { ui.liveFilter = f } label: {
                        Text(f == .all ? "全部 (\(count))" : "\(f.rawValue) \(count)")
                            .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                            .foregroundStyle(active ? T.accent : T.text2)
                            .padding(.horizontal, 9).padding(.vertical, 4)
                            .background(active ? T.accent.opacity(0.14) : T.layer2, in: Capsule())
                            .overlay(Capsule().strokeBorder(active ? T.accent.opacity(0.35) : T.border1, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .background(T.layer1)
    }

    private func liveFilterCount(_ f: LiveFilter) -> Int {
        switch f {
        case .all:       return monitor.groups.count
        case .heavyMem:  return monitor.groups.filter { $0.rss >= 500 * 1024 * 1024 }.count
        case .heavyCPU:  return monitor.groups.filter { $0.cpu >= 10.0 }.count
        case .multiProc: return monitor.groups.filter { $0.procs >= 5 }.count
        }
    }

    private var liveColumnHeader: some View {
        HStack(spacing: 10) {
            liveSortButton("应用", .name, width: 120, alignment: .leading)
            Spacer(minLength: 6)
            liveSortButton("进程数", .procs, width: 54)
            liveSortButton("CPU 占用", .cpu, width: 112)
            liveSortButton("内存占用", .memory, width: 126)
        }
        .padding(.horizontal, 16).padding(.vertical, 7)
        .background(T.layer1)
    }

    private func liveSortButton(_ title: String, _ key: LiveSortKey,
                                width: CGFloat? = nil,
                                alignment: Alignment = .trailing) -> some View {
        Button {
            if ui.liveSortKey == key {
                ui.liveSortAscending.toggle()
            } else {
                ui.liveSortKey = key
                ui.liveSortAscending = (key == .name)
            }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if ui.liveSortKey == key {
                    Image(systemName: ui.liveSortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                }
            }
            .font(.system(size: 10.5, weight: ui.liveSortKey == key ? .semibold : .regular))
            .foregroundStyle(ui.liveSortKey == key ? T.text1 : T.text3)
            .frame(width: width, alignment: alignment)
        }
        .buttonStyle(.plain)
    }

    private func liveMetric(_ title: String, _ value: String, subValue: String, color: Color,
                            history: [Double], sparkColor: Color,
                            fixedRange: ClosedRange<Double>? = nil) -> some View {
        SurfaceCard(padding: 12, cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(.system(size: 10.5)).foregroundStyle(T.text3)
                    Spacer()
                    Text(value).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
                }
                Text(subValue)
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
                    .contentTransition(.numericText())
                    .lineLimit(1).minimumScaleFactor(0.85)
                Sparkline(values: history, color: sparkColor, fixedRange: fixedRange)
                    .frame(height: 20)
                    .padding(.top, 2)
            }
        }
    }

    private func liveRow(_ g: RunningGroup, maxRss: Int64) -> some View {
        let cpuColor: Color = g.cpu > 50 ? T.red : (g.cpu > 15 ? T.amber : T.blue)
        let memRatio = CGFloat(g.rss) / CGFloat(max(maxRss, 1))
        let memShare = monitor.memTotal > 0 ? Double(g.rss) / Double(monitor.memTotal) * 100 : 0
        let memColor: Color = g.rss > 2 * 1024 * 1024 * 1024 ? T.red : (g.rss > 800 * 1024 * 1024 ? T.amber : T.teal)
        let isInspecting = ui.selectedRunningID == g.id
        let isHover = ui.hovered == g.id

        return HStack(spacing: 10) {
            Image(nsImage: IconCache.icon(forPath: g.path))
                .resizable().frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 2) {
                Text(g.name)
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text(String(format: "占物理内存 %.1f%%", memShare))
                    .font(.system(size: 10)).foregroundStyle(T.text3)
            }

            Spacer(minLength: 6)

            if isHover {
                Button {
                    let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: false)
                    showToast(ok ? "已发送退出请求：\(g.name)" : "无法退出 \(g.name)（可能是后台进程）", isWarning: !ok)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
                } label: {
                    Text("退出")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(T.red)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(T.red.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("安全退出 \(g.name)")
            }

            Text("\(g.procs)")
                .font(.system(size: 11, weight: g.procs >= 10 ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(g.procs >= 10 ? T.amber : T.text3)
                .frame(width: 54, alignment: .trailing)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.65)).frame(width: 52, height: 5)
                    Capsule().fill(cpuColor)
                        .frame(width: g.cpu > 0.1 ? max(3, 52 * min(CGFloat(g.cpu) / 100, 1)) : 0, height: 5)
                }
                Text(String(format: "%.1f%%", g.cpu))
                    .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(g.cpu > 0.5 ? cpuColor : T.text3)
                    .frame(width: 52, alignment: .trailing)
            }
            .frame(width: 112, alignment: .trailing)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.65)).frame(width: 52, height: 5)
                    Capsule().fill(memColor)
                        .frame(width: max(4, 52 * memRatio), height: 5)
                }
                Text(humanSize(g.rss))
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(T.text1)
                    .frame(width: 66, alignment: .trailing)
            }
            .frame(width: 126, alignment: .trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { h in
            ui.hovered = h ? g.id : (ui.hovered == g.id ? nil : ui.hovered)
        }
        .onTapGesture {
            ui.selectedRunningID = g.id
        }
        .contextMenu {
            if inv.apps.contains(where: { $0.id == g.path }) {
                Button("查看磁盘占用") {
                    ui.selection = g.path
                    showInstalledApps()
                }
            }
            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: g.path)])
            }
            Divider()
            Button("退出应用") {
                let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: false)
                showToast(ok ? "已发送退出请求：\(g.name)" : "无法退出 \(g.name)（可能是后台进程）", isWarning: !ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
            }
            Button("强制退出") {
                let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: true)
                showToast(ok ? "已强制退出：\(g.name)" : "无法强制退出 \(g.name)", isWarning: !ok)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { monitor.tick() }
            }
        }
    }
}
