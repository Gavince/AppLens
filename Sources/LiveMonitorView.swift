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
    private var processScope: Bool {
        ui.individualProcesses || Int32(ui.query) != nil
    }

    private var liveSource: [RunningGroup] {
        guard processScope else { return monitor.groups }
        return monitor.processes.map {
            RunningGroup(path: $0.liveID, name: $0.name, cpu: $0.cpu,
                         rss: $0.rss, procs: 1, children: [$0])
        }
    }

    var filteredRunningGroups: [RunningGroup] {
        var list = liveSource
        switch ui.liveFilter {
        case .all:       break
        case .dev: list = list.filter(\.developmentTool)
        case .heavyMem:  list = list.filter { $0.rss >= 500 * 1024 * 1024 }
        case .heavyCPU:  list = list.filter { $0.cpu >= 10.0 }
        case .multiProc: if !processScope { list = list.filter { $0.procs >= 5 } }
        }
        if !ui.query.isEmpty {
            let q = ui.query.lowercased()
            list = list.filter {
                group in group.name.lowercased().contains(q) || (!group.individual && group.path.lowercased().contains(q)) || group.children.contains { $0.pid == Int32(q) || $0.name.lowercased().contains(q) }
            }
        }
        if !ui.frozenProcessOrder.isEmpty {
            return list.sorted {
                (ui.frozenProcessOrder[$0.id] ?? Int.max) < (ui.frozenProcessOrder[$1.id] ?? Int.max)
            }
        }
        let asc = ui.liveSortAscending
        switch ui.liveSortKey {
        case .memory:
            return list.sorted { asc ? $0.rss < $1.rss : $0.rss > $1.rss }
        case .cpu:
            return list.sorted {
                if $0.cpu != $1.cpu { return asc ? $0.cpu < $1.cpu : $0.cpu > $1.cpu }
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
        return liveSource.first { $0.id == id }
    }

    var liveArea: some View {
        let rows = filteredRunningGroups
        let maxRss = max(rows.map(\.rss).max() ?? 1, 1)
        return VStack(spacing: 0) {
            liveTopBar
            Divider().overlay(T.border1)
            if monitor.watchedProcess != nil {
                watchedProcessArea
                Divider().overlay(T.border1)
            }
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

            if rows.isEmpty {
                ContentUnavailableView(
                    monitor.processes.isEmpty ? "正在采样实时进程…" : "当前筛选下没有匹配的项目",
                    systemImage: "waveform.path.ecg",
                    description: Text(monitor.processes.isEmpty ? "请稍候片刻" : "试试切换上方筛选条件或清空搜索词"))
            } else {
                List(rows) { g in
                    liveRow(g, maxRss: maxRss)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .onHover { inside in
                    ui.frozenProcessOrder = inside ? Dictionary(rows.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min) : [:]
                }
                .onDisappear { ui.frozenProcessOrder = [:] }
                .onChange(of: ui.liveSortKey) { ui.frozenProcessOrder = [:] }
                .onChange(of: ui.liveSortAscending) { ui.frozenProcessOrder = [:] }
                .onChange(of: ui.query) { ui.frozenProcessOrder = [:] }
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
            Text("实时监控")
                .font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Text(monitor.paused ? "已暂停刷新" : "每 \(intervalText) 秒刷新")
                .font(T.Font.caption).foregroundStyle(T.text3)
            Spacer(minLength: 6)
            if monitor.watchedProcess == nil {
                Button { ui.processPickerQuery = ""; ui.showProcessPicker = true } label: {
                    Image(systemName: "pin")
                }.buttonStyle(GhostButtonStyle()).help("固定进程")
            }
            if ui.trainingMode {
                Button {
                    monitor.setPreventSleep(!monitor.preventSleep)
                    showToast(monitor.preventSleep ? "已开启训练防休眠（训练结束后自动恢复）" : "已关闭防休眠")
                } label: {
                    Label(monitor.preventSleep ? "防休眠 · 开" : "防休眠",
                          systemImage: monitor.preventSleep ? "cup.and.saucer.fill" : "moon.zzz")
                        .font(T.Font.caption.weight(.semibold))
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
                Label(ui.trainingMode ? "任务监控 · 开" : "任务监控", systemImage: "cpu.fill")
                    .font(T.Font.caption.weight(.semibold))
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
                Image(systemName: "arrow.clockwise").font(T.Font.caption.weight(.medium))
            }
            .buttonStyle(GhostButtonStyle())
            .help("立即采样一次")
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var liveMetricsRow: some View {
        let pressure = monitor.memoryAssessment
        let tint = pressure.level == 2 ? T.red : (pressure.level == 1 ? T.amber : T.teal)
        let rate = monitor.swapDeltaPerSec / 1_048_576
        return HStack(spacing: 7) {
            liveMetric("CPU", monitor.cpuFraction.map { String(format: "%.1f%%", $0 * 100) } ?? "—",
                       subValue: "\(monitor.cpuCores) 核 · 整机", color: T.blue,
                       history: monitor.cpuTrend, sparkColor: T.blue, fixedRange: 0...1)
                .onTapGesture { rankProcesses(.cpu) }
                .help("查看 CPU 排名 · 1 / 5 / 15 分钟负载 " + String(format: "%.2f / %.2f / %.2f", monitor.load1, monitor.load5, monitor.load15))
            liveMetric("GPU", monitor.gpu.available ? "\(monitor.gpu.deviceUtilization)%" : "—",
                       subValue: monitor.gpu.available ? monitor.gpu.modelName : "未提供利用率",
                       color: T.purple, history: monitor.gpuHistory, sparkColor: T.purple, fixedRange: 0...1)
            liveMetric("内存压力", pressure.title, subValue: monitor.memBreakdown.sampled
                       ? String(format: "%.1f / %.0f GiB", Double(monitor.memUsed)/1073741824, Double(monitor.memTotal)/1073741824) : "—",
                       color: tint, history: monitor.memHistory, sparkColor: tint, fixedRange: 0...1)
                .onTapGesture { rankProcesses(.memory) }.help(pressure.detail + " 点击查看 RSS 排名")
            liveMetric("Swap", monitor.swapSampled ? liveBytes(monitor.swapUsed) : "—",
                       subValue: monitor.swapRateKnown ? String(format: "%+.2f MiB/s", rate) : "变化率待采样",
                       color: rate > 2 ? T.amber : T.text2, history: monitor.swapHistory,
                       sparkColor: T.amber, fixedRange: 0...1)
                .help("变化率为两次采样之间的净增量，曲线为已分配交换空间使用比例")
        }.padding(10)
    }

    private func rankProcesses(_ key: LiveSortKey) {
        ui.query = ""
        ui.individualProcesses = true
        ui.selectedRunningID = nil
        ui.liveFilter = .all
        ui.liveSortAscending = false
        ui.liveSortKey = key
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
                    .font(T.Font.micro.weight(.semibold))
                    .foregroundStyle(stageColor)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(stageColor.opacity(0.14), in: Capsule())
                if monitor.session.startedAt != nil {
                    Text("\(monitor.session.processName) · 已监控 \(monitor.session.durationText)")
                        .font(T.Font.caption.weight(.medium)).monospacedDigit().foregroundStyle(T.text1)
                } else {
                    Text(monitor.watchedProcess == nil ? "命令行训练 / 算力进程" : "任务监控跟踪固定进程")
                        .font(T.Font.caption.weight(.semibold)).foregroundStyle(T.text1)
                }
                Spacer()
                Text("\(monitor.computeProcesses.count) 个活跃")
                    .font(T.Font.micro).foregroundStyle(T.text3)
            }

            if monitor.computeProcesses.isEmpty {
                Text("暂未发现活跃的命令行算力进程，可通过「选择进程」手动固定。")
                    .font(T.Font.micro).foregroundStyle(T.text3)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(monitor.computeProcesses.prefix(8)) { p in
                            HStack(spacing: 7) {
                                Text("#\(p.pid)")
                                    .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(T.text3)
                                Text(p.name)
                                    .font(T.Font.caption.weight(.semibold)).foregroundStyle(T.text1)
                                Text(String(format: "%.0f%%", p.cpu))
                                    .font(T.Font.micro.weight(.semibold)).monospacedDigit()
                                    .foregroundStyle(p.cpu > 50 ? T.purple : T.blue)
                                Text(humanSize(p.rss))
                                    .font(T.Font.micro).monospacedDigit()
                                    .foregroundStyle(T.text2)
                                processPinButton(p)
                                Button {
                                    let ok = p.currentIdentity() != nil && SystemMonitor.sendInterrupt(pid: p.pid)
                                    showToast(ok ? "已向 #\(p.pid) (\(p.name)) 发送 SIGINT (Ctrl+C)" : "发送中断信号失败",
                                              isWarning: !ok)
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
                                } label: {
                                    Image(systemName: "stop.circle.fill")
                                        .font(T.Font.caption)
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
        let source = liveSource
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Picker("范围", selection: Binding(get: { processScope }, set: { value in
                    if Int32(ui.query) != nil { ui.query = "" }
                    ui.individualProcesses = value
                    ui.liveFilter = .all
                    ui.selectedRunningID = nil
                    if ui.liveSortKey == .procs { ui.liveSortKey = .memory }
                })) {
                    Text("活跃应用").tag(false)
                    Text("全部进程").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 150)
                ForEach(LiveFilter.allCases.filter { !processScope || $0 != .multiProc }) { f in
                    let active = ui.liveFilter == f
                    let count = liveFilterCount(f, source)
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

    private func liveFilterCount(_ f: LiveFilter, _ source: [RunningGroup]) -> Int {
        switch f {
        case .dev: return source.filter(\.developmentTool).count
        case .all:       return source.count
        case .heavyMem:  return source.filter { $0.rss >= 500 * 1024 * 1024 }.count
        case .heavyCPU:  return source.filter { $0.cpu >= 10.0 }.count
        case .multiProc: return source.filter { $0.procs >= 5 }.count
        }
    }

    private var liveColumnHeader: some View {
        HStack(spacing: 10) {
            liveSortButton(processScope ? "进程" : "应用", .name, width: 120, alignment: .leading)
            Spacer(minLength: 6)
            if processScope { Text("PID").font(.caption).frame(width: 54, alignment: .trailing) }
            else { liveSortButton("进程数", .procs, width: 54) }
            liveSortButton("CPU 占用", .cpu, width: 112).help("一个核心为 100%，多核可超过 100%")
            liveSortButton("内存 RSS", .memory, width: 126)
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
        SurfaceCard(padding: 9, cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(T.Font.micro).foregroundStyle(T.text3)
                    Spacer()
                    Text(value).font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)
                }
                Text(subValue)
                    .font(T.Font.caption.weight(.semibold)).monospacedDigit().foregroundStyle(T.text1)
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

        return HoverContainer { isHover in
            HStack(spacing: 10) {
            if g.individual { Image(systemName: "terminal").frame(width: 26).foregroundStyle(T.text2) }
            else { Image(nsImage: IconCache.icon(forPath: g.path)).resizable().frame(width: 26, height: 26) }

            VStack(alignment: .leading, spacing: 2) {
                Text(g.name)
                    .font(T.Font.bodyMedium).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text(String(format: "占物理内存 %.1f%%", memShare))
                    .font(T.Font.micro).foregroundStyle(T.text3)
            }

            Spacer(minLength: 6)

            if isHover && !g.individual {
                Button {
                    let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: false)
                    showToast(ok ? "已发送退出请求：\(g.name)" : "无法退出 \(g.name)（可能是后台进程）", isWarning: !ok)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
                } label: {
                    Text("退出")
                        .font(T.Font.micro)
                        .foregroundStyle(T.red)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(T.red.opacity(0.10), in: Capsule())
                }
                .buttonStyle(.plain)
                .help("安全退出 \(g.name)")
            }

            Text(g.individual ? String(g.children[0].pid) : String(g.procs))
                .font(.system(size: 11, weight: g.procs >= 10 ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(T.text2)
                .frame(width: 54, alignment: .trailing)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.65)).frame(width: 52, height: 5)
                    Capsule().fill(cpuColor)
                        .frame(width: g.cpu > 0.1 ? max(3, 52 * min(CGFloat(g.cpu) / 100, 1)) : 0, height: 5)
                }
                Text(String(format: "%.1f%%", g.cpu))
                    .font(T.Font.caption.weight(.semibold)).monospacedDigit()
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
                Text(liveBytes(g.rss)).lineLimit(1).minimumScaleFactor(0.8)
                    .font(T.Font.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(T.text1)
                    .frame(width: 66, alignment: .trailing)
            }
            .frame(width: 126, alignment: .trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        }
        .onTapGesture {
            ui.selectedRunningID = g.id
        }
        .contextMenu {
            if g.individual, let child = g.children.first {
                Button("固定进程") { pinProcess(child) }
            } else {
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
}
