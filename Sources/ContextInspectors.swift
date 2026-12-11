import SwiftUI
import AppKit

extension ContentView {
    // MARK: - Orphans Context Inspector

    var orphansGuideRail: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("残留清理说明")
            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("点击左侧任意目录查看内容与安全建议")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(T.text1)
                    Text("为了安全起见，所有残留目录默认都不勾选，且清理时只会移到废纸篓。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            sectionTitle("分类含义")
            ForEach(LeftoverKind.allCases) { kind in
                let tint = Color(nsColor: nsColor(kind.tint))
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(tint).frame(width: 7, height: 7)
                        Text(kind.rawValue).font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
                    }
                    Text(kind.explanation)
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }
        }
    }

    func orphanDetail(_ item: OrphanItem) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(2)
                    Text("\(humanSize(item.size)) · \(item.kind.rawValue)")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedOrphanID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            SurfaceCard(padding: 12, tint: tint) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("安全提示")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                    Text(item.kind.explanation)
                        .font(.system(size: 11.5)).foregroundStyle(T.text1)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            metaRow("完整路径", item.url.path)

            if !ui.orphanPreview.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    sectionTitle("目录内容预览")
                    VStack(spacing: 5) {
                        ForEach(ui.orphanPreview) { child in
                            HStack(spacing: 6) {
                                Image(systemName: child.isDir ? "folder" : "doc")
                                    .font(.system(size: 10.5)).foregroundStyle(T.text3)
                                Text(child.name)
                                    .font(.system(size: 11)).foregroundStyle(T.text2)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                if child.size > 0 {
                                    Text(humanSize(child.size))
                                        .font(.system(size: 10)).foregroundStyle(T.text3)
                                }
                            }
                        }
                    }
                    .padding(10)
                    .background(T.layer2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(T.border1, lineWidth: 1))
                }
            }

            HStack(spacing: 8) {
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                }
                .buttonStyle(GhostButtonStyle())
                Button("忽略此目录") {
                    inv.ignoreOrphan(item)
                    ui.selectedOrphanID = nil
                    showToast("已忽略「\(item.name)」，可在设置中恢复")
                }
                .buttonStyle(GhostButtonStyle())
            }

            Button {
                let res = Trash.moveToTrash([item.url])
                if res.ok > 0 {
                    inv.recordCleanup(title: "清理残留「\(item.name)」", itemCount: 1, bytes: item.size)
                }
                showToast(res.failed == 0 ? "已移到废纸篓：\(item.name)（\(humanSize(item.size))）" : "移入废纸篓失败",
                          showTrashButton: res.ok > 0,
                          isWarning: res.failed > 0)
                ui.selectedOrphanID = nil
                inv.scanOrphans()
            } label: {
                Label("将此目录移到废纸篓", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle(destructive: true))
        }
    }

    // MARK: - Launch Items Context Inspector

    var launchGuideRail: some View {
        let userAgents = inv.launchItems.filter { $0.scope == .userAgent }
        let globalAgents = inv.launchItems.filter { $0.scope == .globalAgent }
        let daemons = inv.launchItems.filter { $0.scope == .daemon }
        let total = max(Int64(inv.launchItems.count), 1)
        let scopeSegments: [StorageSegment] = [
            StorageSegment(id: "user", label: "用户代理", bytes: Int64(userAgents.count), color: T.blue),
            StorageSegment(id: "global", label: "全局代理", bytes: Int64(globalAgents.count), color: T.amber),
            StorageSegment(id: "daemon", label: "系统守护", bytes: Int64(daemons.count), color: T.purple)
        ]
        let quickToggleItems = userAgents.filter { $0.runAtLoad || $0.running }.prefix(5)
        let brokenItems = inv.launchItems.filter { !$0.programExists }

        return VStack(alignment: .leading, spacing: 15) {
            sectionTitle("启动项类型分布")

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    SegmentedStorageBar(total: total, segments: scopeSegments)
                    VStack(spacing: 5) {
                        scopeCountRow(T.blue, "用户代理（可直接开关）", userAgents.count)
                        scopeCountRow(T.amber, "全局代理（系统只读）", globalAgents.count)
                        scopeCountRow(T.purple, "系统守护（系统只读）", daemons.count)
                    }
                }
            }

            if !brokenItems.isEmpty {
                SurfaceCard(padding: 12, tint: T.red) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11)).foregroundStyle(T.red)
                            Text("检测到 \(brokenItems.count) 个失效启动项")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
                        }
                        Text("这些启动项指向的程序文件已不存在，通常是软件卸载后遗留的配置。")
                            .font(.system(size: 11)).foregroundStyle(T.text2)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("筛选失效项") { ui.launchFilter = .broken }
                            .buttonStyle(GhostButtonStyle(destructive: true))
                    }
                }
            }

            if !quickToggleItems.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("常用用户启动项快捷开关")
                    ForEach(Array(quickToggleItems)) { item in
                        HStack(spacing: 8) {
                            Button { ui.selectedLaunchID = item.id } label: {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(inv.linkedApp(for: item)?.name ?? item.label)
                                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text1)
                                        .lineLimit(1).truncationMode(.middle)
                                    Text(item.rss > 0 ? "运行中 · \(humanSize(item.rss))" : (item.disabled ? "已禁用" : "已停止"))
                                        .font(.system(size: 9.5)).foregroundStyle(T.text3)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Spacer(minLength: 4)
                            Toggle("", isOn: Binding(
                                get: { !item.disabled },
                                set: { v in toggleLaunchItem(item, enabled: v) }))
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .labelsHidden()
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Text("点击左侧任意启动项可查看完整启动命令、可执行文件状态与关联应用。")
                .font(.system(size: 11)).foregroundStyle(T.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func scopeCountRow(_ color: Color, _ label: String, _ count: Int) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11)).foregroundStyle(T.text2)
            Spacer()
            Text("\(count) 个").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
        }
    }

    func launchDetail(_ item: LaunchItem) -> some View {
        let linked = inv.linkedApp(for: item)
        let fullCommand = item.arguments.isEmpty ? item.program : item.arguments.joined(separator: " ")

        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                if let app = linked {
                    Image(nsImage: IconCache.icon(forPath: app.path.path))
                        .resizable().frame(width: 36, height: 36)
                } else {
                    Image(systemName: item.running ? "bolt.circle.fill" : "bolt.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(item.disabled ? T.text3 : (item.running ? T.green : T.blue))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(linked?.name ?? item.label)
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(2)
                    Text("\(item.scope.rawValue) · \(item.disabled ? "已禁用" : (item.running ? "运行中" : "已停止"))")
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedLaunchID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            if !item.programExists {
                SurfaceCard(padding: 11, tint: T.red) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12)).foregroundStyle(T.red)
                        Text("目标可执行文件已不存在，此启动项可能已失效。")
                            .font(.system(size: 11.5)).foregroundStyle(T.text1)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            SurfaceCard(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("行为解读")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text2)
                    Text(item.runAtLoad ? "• 登录 Mac 时会自动在后台启动。" : "• 不会随开机自动启动，仅按需触发。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text1)
                    Text(item.keepAlive ? "• 即使手动退出，系统也会自动重新拉起它。" : "• 退出后不会自动重启。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text1)
                    if let sec = item.startInterval, sec > 0 {
                        Text("• 定时任务：每 \(sec) 秒自动执行一次。")
                            .font(.system(size: 11.5)).foregroundStyle(T.text1)
                    }
                    Text(item.canToggle ? "• 属于个人用户启动项，可随时安全开关或移到废纸篓。" : "• 属于系统级启动项，需管理员权限才能停用。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow("标签", item.label)
                metaRow("运行状态", item.disabled ? "已禁用" : (item.running ? "运行中 (PID \(item.pid))" : "已停止"))
                metaRow("占用内存", item.rss > 0 ? humanSize(item.rss) : "未运行")
                metaRow("配置文件", item.plist.path)
            }

            if !fullCommand.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        sectionTitle("完整启动命令")
                        Spacer()
                        Button("复制") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(fullCommand, forType: .string)
                            showToast("已复制启动命令")
                        }
                        .font(.system(size: 10))
                        .buttonStyle(.plain)
                        .foregroundStyle(T.accent)
                    }
                    Text(fullCommand)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(T.text2)
                        .textSelection(.enabled)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(T.layer2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(T.border1, lineWidth: 1))
                }
            }

            HStack(spacing: 8) {
                if let app = linked {
                    Button("查看关联 App") {
                        ui.selection = app.id
                        ui.viewMode = .list
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                Button("访达显示 plist") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.plist])
                }
                .buttonStyle(GhostButtonStyle())
            }

            if item.canToggle {
                Button {
                    trashUserLaunchItem(item)
                } label: {
                    Label("停用并移到废纸篓", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle(destructive: true))
            } else {
                Button {
                    let cmd = "sudo launchctl bootout system \(item.plist.path)"
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                    showToast("已复制管理员停用命令，可粘贴到终端执行")
                } label: {
                    Label("复制管理员停用命令", systemImage: "terminal")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
    }

    // MARK: - Live Monitor Context Inspector

    var liveHealthRail: some View {
        let mb = monitor.memBreakdown
        let memSegments: [StorageSegment] = [
            StorageSegment(id: "active", label: "活跃内存", bytes: mb.active, color: T.blue),
            StorageSegment(id: "wired", label: "联动内存", bytes: mb.wired, color: T.amber),
            StorageSegment(id: "compressed", label: "已压缩", bytes: mb.compressed, color: T.purple)
        ]
        let topMem = monitor.groups.sorted { $0.rss > $1.rss }.prefix(5)
        let appMemTotal = monitor.groups.reduce(0) { $0 + $1.rss }
        let reclaimable = monitor.reclaimableForTraining
        let reclaimableTotal = reclaimable.reduce(0) { $0 + $1.rss }

        return VStack(alignment: .leading, spacing: 15) {
            if ui.trainingMode {
                trainingStageCard

                sectionTitle("训练前体检清单")
                SurfaceCard(padding: 12) {
                    VStack(spacing: 8) {
                        let diskOK = inv.disk.available >= 20 * 1024 * 1024 * 1024
                        let memBudget = max(0, Int64(Double(monitor.memTotal) * 0.75) - max(0, monitor.memUsed - reclaimableTotal))
                        checklistRow(
                            ok: monitor.onACPower,
                            title: monitor.onACPower ? "电源：已连接交流电" : "电源：当前使用电池",
                            detail: monitor.onACPower ? "无电池功耗墙限制" : "建议插电以获得稳定 GPU 频率"
                        )
                        Divider().overlay(T.border1)
                        checklistRow(
                            ok: diskOK,
                            title: "磁盘：可用 \(humanSize(inv.disk.available))",
                            detail: diskOK ? "足够存放多个 Checkpoint" : "低于 20 GB，建议先清理大缓存"
                        )
                        Divider().overlay(T.border1)
                        HStack(spacing: 8) {
                            Image(systemName: monitor.preventSleep ? "checkmark.circle.fill" : "moon.zzz")
                                .font(.system(size: 12))
                                .foregroundStyle(monitor.preventSleep ? T.green : T.amber)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(monitor.preventSleep ? "防休眠：已开启" : "防休眠：未开启")
                                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text1)
                                Text("建议安全显存预算 ≈ \(humanSize(memBudget))")
                                    .font(.system(size: 10)).foregroundStyle(T.text3)
                            }
                            Spacer()
                            Button(monitor.preventSleep ? "关闭" : "开启") {
                                monitor.setPreventSleep(!monitor.preventSleep)
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                    }
                }

                if !reclaimable.isEmpty {
                    SurfaceCard(padding: 13, tint: T.purple) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("可腾出约 \(humanSize(reclaimableTotal)) 内存")
                                    .font(.system(size: 12.5, weight: .bold)).foregroundStyle(T.text1)
                                Spacer()
                                Text("\(reclaimable.count) 个日常应用")
                                    .font(.system(size: 10)).foregroundStyle(T.text3)
                            }
                            Text("已自动保护终端、IDE 与应用透视自身，仅关闭高内存浏览器/聊天等日常软件。")
                                .font(.system(size: 10.5)).foregroundStyle(T.text2)
                                .fixedSize(horizontal: false, vertical: true)
                            Button {
                                var closed = 0
                                for g in reclaimable {
                                    if SystemMonitor.terminateApp(bundlePath: g.path, force: false) {
                                        closed += 1
                                    }
                                }
                                showToast(closed > 0
                                          ? "已请求退出 \(closed) 个日常应用，预计释放 \(humanSize(reclaimableTotal))"
                                          : "未能退出目标应用",
                                          isWarning: closed == 0)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { monitor.tick() }
                            } label: {
                                Label("一键退出日常应用（释放 \(humanSize(reclaimableTotal))）", systemImage: "sparkles")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PrimaryButtonStyle(tint: T.purple))
                        }
                    }
                }

                let aiTier = inv.macProfile.aiMemoryTierAdvice
                SurfaceCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("本机模型档位参考 · \(aiTier.tier)")
                            .font(.system(size: 11, weight: .semibold)).foregroundStyle(T.text2)
                        Text("• 推理：\(aiTier.inference)")
                            .font(.system(size: 10.5)).foregroundStyle(T.text2)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("• 微调：\(aiTier.fineTune)")
                            .font(.system(size: 10.5)).foregroundStyle(T.text3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            sectionTitle("内存构成细分")

            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 10) {
                    SegmentedStorageBar(total: mb.total, segments: memSegments)
                    VStack(spacing: 5) {
                        memLegendRow(T.blue, "活跃内存", mb.active)
                        memLegendRow(T.amber, "系统联动", mb.wired)
                        memLegendRow(T.purple, "压缩内存", mb.compressed)
                        memLegendRow(T.layer3, "可用余量", mb.available)
                    }
                }
            }

            sectionTitle("系统运行概况")
            HStack(spacing: 8) {
                metric("已开机", monitor.uptimeText)
                metric("总进程数", "\(monitor.totalProcessCount)")
            }
            HStack(spacing: 8) {
                metric("活跃应用", "\(monitor.groups.count) 个")
                metric("应用占内存", humanSize(appMemTotal))
            }

            if !topMem.isEmpty {
                Divider().overlay(T.border1)
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("一键减负 · 最占内存")
                    ForEach(Array(topMem)) { g in
                        HStack(spacing: 8) {
                            Button { ui.selectedRunningID = g.id } label: {
                                HStack(spacing: 8) {
                                    Image(nsImage: IconCache.icon(forPath: g.path))
                                        .resizable().frame(width: 18, height: 18)
                                    Text(g.name).font(.system(size: 12)).foregroundStyle(T.text1).lineLimit(1)
                                    Spacer(minLength: 4)
                                    Text(humanSize(g.rss)).font(.system(size: 11, weight: .semibold))
                                        .monospacedDigit().foregroundStyle(T.text2)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button("退出") {
                                let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: false)
                                showToast(ok ? "已发送退出请求：\(g.name)" : "无法退出 \(g.name)", isWarning: !ok)
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
                            }
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(T.red)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(T.red.opacity(0.10), in: Capsule())
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            Text("点击左侧任意应用可展开查看其内部子进程与 PID 明细。")
                .font(.system(size: 11)).foregroundStyle(T.text3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var trainingStageCard: some View {
        let s = monitor.session
        let tint: Color = {
            switch monitor.trainingStage {
            case .ready:     return T.blue
            case .warmup:    return T.blue
            case .running:   return T.green
            case .warning:   return T.red
            case .completed: return T.purple
            }
        }()

        return SurfaceCard(padding: 13, tint: tint) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("阶段建议 · \(monitor.trainingStage.label)")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(tint)
                    Spacer()
                    if monitor.trainingStage == .completed {
                        Button("重置") { monitor.resetTrainingSession() }
                            .font(.system(size: 10.5))
                            .buttonStyle(.plain)
                            .foregroundStyle(T.text3)
                    }
                }

                switch monitor.trainingStage {
                case .ready:
                    Text("完成下方体检并开启防休眠后，直接运行你的 Python / MLX / PyTorch 脚本；系统会自动进入「预热诊断」并全程记录峰值指标。")
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                case .warmup:
                    let gpuLow = monitor.gpu.available && monitor.gpu.deviceUtilization < 25
                    Text(gpuLow
                         ? "预热期检测到 GPU 利用率偏低（\(monitor.gpu.deviceUtilization)%）：若持续超过 1 分钟，请检查 DataLoader 瓶颈或 PyTorch MPS 是否回退 CPU。"
                         : "正在观察冷启动阶段（\(s.durationText)）：重点盯紧 Swap 是否增长以及 GPU 能否稳定拉满。")
                        .font(.system(size: 11)).foregroundStyle(T.text1)
                        .fixedSize(horizontal: false, vertical: true)
                case .running:
                    Text("已稳定训练 \(s.durationText)，峰值内存 \(Int(s.peakMemRatio * 100))%、平均 GPU \(s.avgGPU)%、Swap 增量 \(humanSize(s.peakSwapDeltaBytes))，当前状态健康。")
                        .font(.system(size: 11)).foregroundStyle(T.text1)
                        .fixedSize(horizontal: false, vertical: true)
                case .warning(let reason):
                    Text(reason)
                        .font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text1)
                        .fixedSize(horizontal: false, vertical: true)
                case .completed:
                    VStack(alignment: .leading, spacing: 6) {
                        Text("本次训练体检简报（\(s.processName)）")
                            .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(T.text1)
                        HStack(spacing: 12) {
                            Text("耗时 \(s.durationText)")
                            Text("峰值内存 \(Int(s.peakMemRatio * 100))%")
                            if s.gpuSamples > 0 { Text("均 GPU \(s.avgGPU)%") }
                        }
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(T.text2)
                        let tip = s.peakSwapDeltaBytes > 512 * 1024 * 1024
                            ? "本次出现明显 Swap 增长（+\(humanSize(s.peakSwapDeltaBytes))），下次建议降低 Batch Size 或使用 QLoRA。"
                            : (s.peakMemRatio < 0.72
                               ? "内存余量充足且未涨 Swap，下次同规模任务可尝试略微增大 Batch Size 提速。"
                               : "内存利用率接近理想区间，防休眠已自动关闭。")
                        Text(tip)
                            .font(.system(size: 11)).foregroundStyle(T.text2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func checklistRow(ok: Bool, title: String, detail: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(ok ? T.green : T.amber)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(T.text1)
                Text(detail).font(.system(size: 10)).foregroundStyle(T.text3)
            }
            Spacer()
        }
    }

    private func memLegendRow(_ color: Color, _ label: String, _ bytes: Int64) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 11)).foregroundStyle(T.text2)
            Spacer()
            Text(humanSize(bytes)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
        }
    }

    func runningDetail(_ g: RunningGroup) -> some View {
        let memShare = monitor.memTotal > 0 ? Double(g.rss) / Double(monitor.memTotal) * 100 : 0
        return VStack(alignment: .leading, spacing: 15) {
            HStack(spacing: 10) {
                Image(nsImage: IconCache.icon(forPath: g.path))
                    .resizable().frame(width: 38, height: 38)
                VStack(alignment: .leading, spacing: 2) {
                    Text(g.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(1)
                    Text(String(format: "%d 个进程 · 占物理内存 %.1f%%", g.procs, memShare))
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedRunningID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            HStack(spacing: 8) {
                metric("瞬时 CPU", String(format: "%.1f%%", g.cpu))
                metric("占用内存", humanSize(g.rss))
            }

            metaRow("应用路径", g.path)

            if !g.children.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        sectionTitle("子进程明细（按内存排序）")
                        Spacer()
                        Text("共 \(g.children.count) 个")
                            .font(.system(size: 10)).foregroundStyle(T.text3)
                    }
                    VStack(spacing: 6) {
                        ForEach(Array(g.children.prefix(8))) { child in
                            HStack(spacing: 6) {
                                Text("#\(child.pid)")
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(T.text3)
                                    .frame(width: 44, alignment: .leading)
                                Text(child.name)
                                    .font(.system(size: 11)).foregroundStyle(T.text1)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 4)
                                if child.cpu >= 0.5 {
                                    Text(String(format: "%.0f%%", child.cpu))
                                        .font(.system(size: 10, weight: .medium)).monospacedDigit()
                                        .foregroundStyle(T.blue)
                                }
                                Text(humanSize(child.rss))
                                    .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(T.text2)
                                    .frame(width: 54, alignment: .trailing)
                            }
                        }
                        if g.children.count > 8 {
                            Text("以及其余 \(g.children.count - 8) 个轻量辅助进程…")
                                .font(.system(size: 10)).foregroundStyle(T.text3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                    .background(T.layer2, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(T.border1, lineWidth: 1))
                }
            }

            HStack(spacing: 8) {
                if inv.apps.contains(where: { $0.id == g.path }) {
                    Button("查看磁盘占用") {
                        ui.selection = g.path
                        ui.viewMode = .list
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: g.path)])
                }
                .buttonStyle(GhostButtonStyle())
            }

            Divider().overlay(T.border1)

            HStack(spacing: 8) {
                Button("退出应用") {
                    let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: false)
                    showToast(ok ? "已发送退出请求：\(g.name)" : "无法退出 \(g.name)（可能是后台进程）", isWarning: !ok)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { monitor.tick() }
                }
                .buttonStyle(GhostButtonStyle())

                Button("强制退出") {
                    let ok = SystemMonitor.terminateApp(bundlePath: g.path, force: true)
                    showToast(ok ? "已强制退出：\(g.name)" : "无法强制退出 \(g.name)", isWarning: !ok)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { monitor.tick() }
                }
                .buttonStyle(GhostButtonStyle(destructive: true))
            }
        }
    }

    // MARK: - Large Files Context Inspector

    var largeFilesGuideRail: some View {
        let total = inv.largeFiles.reduce(0) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 14) {
            sectionTitle("大文件清理说明")
            HStack(spacing: 8) {
                metric("大文件数", "\(inv.largeFiles.count) 个")
                metric("总计体积", humanSize(total))
            }
            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("默认扫描个人常用目录")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(T.text1)
                    Text("自动扫描「下载 / 桌面 / 影片 / 文稿」中大于 100 MB 的单文件，并跳过代码依赖目录（node_modules / .git / .venv）。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            sectionTitle("常见可放心清理项")
            ForEach(LargeFileKind.allCases) { kind in
                let tint = Color(nsColor: nsColor(kind.tint))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(tint).frame(width: 7, height: 7)
                        Text(kind.rawValue).font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
                    }
                    Text(kind.tip).font(.system(size: 11)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    func largeFileDetail(_ item: LargeFileItem) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.kind.icon)
                    .font(.system(size: 24))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(2)
                    Text("\(humanSize(item.size)) · \(item.kind.rawValue)")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedLargeFileID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            SurfaceCard(padding: 12, tint: tint) {
                Text(item.kind.tip)
                    .font(.system(size: 11.5)).foregroundStyle(T.text1)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow("所在目录", item.folder)
                metaRow("修改时间", relativeDate(item.modified))
                metaRow("完整路径", item.url.path)
            }

            Button("在访达中显示") {
                NSWorkspace.shared.activateFileViewerSelecting([item.url])
            }
            .buttonStyle(GhostButtonStyle())

            Button {
                let res = Trash.moveToTrash([item.url])
                if res.ok > 0 {
                    inv.recordCleanup(title: "清理大文件「\(item.name)」", itemCount: 1, bytes: item.size)
                }
                showToast(res.failed == 0 ? "已移到废纸篓：\(item.name)（\(humanSize(item.size))）" : "移入废纸篓失败",
                          showTrashButton: res.ok > 0, isWarning: res.failed > 0)
                ui.selectedLargeFileID = nil
                inv.scanLargeFiles()
            } label: {
                Label("将此文件移到废纸篓", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle(destructive: true))
        }
    }

    // MARK: - Ports Context Inspector

    var portsGuideRail: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("端口占用说明")
            SurfaceCard(padding: 13) {
                VStack(alignment: .leading, spacing: 7) {
                    Text("解决端口冲突 (Address already in use)")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(T.text1)
                    Text("实时列出本机所有监听中的 TCP 端口，支持按端口号搜索、一键浏览器打开 `localhost`，或直接优雅停止占用该端口的进程。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            SurfaceCard(padding: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("绑定地址区别")
                        .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(T.text2)
                    Text("• 仅本机（127.0.0.1 / ::1）：只能本机访问，较安全。\n• 对外监听（* / 0.0.0.0）：同一局域网设备也能访问该端口。")
                        .font(.system(size: 11)).foregroundStyle(T.text3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    func portDetail(_ item: PortItem) -> some View {
        let localURL = "http://localhost:\(item.port)"
        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                Text(":\(item.port)")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(T.blue)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(T.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.processName).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text1)
                    Text(item.serviceHint ?? "TCP 监听服务")
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedPortID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow("端口号", "\(item.port)")
                metaRow("进程 PID", "#\(item.pid)")
                metaRow("运行用户", item.user)
                metaRow("监听地址", "\(item.bindAddress)（\(item.isLocalOnly ? "仅本机" : "对外开放")）")
            }

            HStack(spacing: 8) {
                if item.isWebLike {
                    Button("浏览器打开") {
                        if let u = URL(string: localURL) { NSWorkspace.shared.open(u) }
                    }
                    .buttonStyle(PrimaryButtonStyle())
                }
                Button("复制地址") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(localURL, forType: .string)
                    showToast("已复制 \(localURL)")
                }
                .buttonStyle(GhostButtonStyle())
            }

            Divider().overlay(T.border1)

            VStack(spacing: 8) {
                Button {
                    let ok = SystemMonitor.sendInterrupt(pid: item.pid)
                    showToast(ok ? "已发送 SIGINT (Ctrl+C) 到 #\(item.pid)" : "发送失败（可能需要管理员权限）", isWarning: !ok)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { inv.scanPorts() }
                } label: {
                    Label("优雅停止 (SIGINT / Ctrl+C)", systemImage: "stop.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle())

                Button {
                    let ok = SystemMonitor.sendTerminate(pid: item.pid, force: true)
                    showToast(ok ? "已强制结束 #\(item.pid)，端口 :\(item.port) 已释放" : "结束失败（可能需要管理员权限）", isWarning: !ok)
                    ui.selectedPortID = nil
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { inv.scanPorts() }
                } label: {
                    Label("强制释放端口 (SIGKILL)", systemImage: "xmark.octagon")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle(destructive: true))
            }
        }
    }
}
