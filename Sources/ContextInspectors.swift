import SwiftUI
import AppKit

extension ContentView {
    // MARK: - Orphans Context Inspector

    var orphansGuideRail: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionTitle("卸载残留说明")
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
                previewOrphanCleanup([item])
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
                        showInstalledApps()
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
            StorageSegment(id: "wired", label: "固定内存", bytes: mb.wired, color: T.amber),
            StorageSegment(id: "compressed", label: "已压缩", bytes: mb.compressed, color: T.purple)
        ]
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
                            Text("已自动保护终端、IDE 与 MacLens 自身，仅关闭高内存浏览器/聊天等日常软件。")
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
                        memLegendRow(T.amber, "固定内存", mb.wired)
                        memLegendRow(T.purple, "压缩内存", mb.compressed)
                        memLegendRow(T.layer3, "其他与空闲", mb.available)
                    }
                }
            }

            sectionTitle("系统运行概况")
            HStack(spacing: 8) {
                metric("已开机", monitor.uptimeText)
                metric("总进程数", "\(monitor.totalProcessCount)")
            }
            HStack(spacing: 8) {
                metric("活跃任务", "\(monitor.groups.count) 个")
                metric("活跃任务 RSS", liveBytes(appMemTotal))
            }

            Divider().overlay(T.border1)
            sectionTitle("采样解读")
            Text(monitor.memoryAssessment.detail)
            Text(String(format: "平均负载（1 / 5 / 15 分钟）\n%.2f   /   %.2f   /   %.2f", monitor.load1, monitor.load5, monitor.load15))
                .monospacedDigit()
            Text("整机 CPU 以全部核心为 100%。进程 CPU 按单核计算。RSS 可能重复计入共享内存，无法直接推算退出后可释放的空间。")
                .font(.caption).foregroundStyle(T.text2)
            Text("选择应用查看子进程，选择单个进程查看工作目录与监听端口。")
                .font(.caption).foregroundStyle(T.text2)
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
                    Text("可固定一个训练进程，也可直接启动脚本，让 MacLens 从活跃的算力进程中选择观察对象。")
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                case .warmup:
                    let gpuLow = monitor.gpu.available && monitor.gpu.deviceUtilization < 25
                    Text(gpuLow
                         ? "开始监控后，整机 GPU 利用率目前为 \(monitor.gpu.deviceUtilization)%。可以结合训练日志查看任务进度。"
                         : "已监控 \(s.durationText)，正在记录整机内存、GPU 和 Swap 的变化。")
                        .font(.system(size: 11)).foregroundStyle(T.text1)
                        .fixedSize(horizontal: false, vertical: true)
                case .running:
                    Text("已监控 \(s.durationText)。整机内存峰值 \(Int(s.peakMemRatio * 100))%，Swap 峰值增量 \(humanSize(s.peakSwapDeltaBytes))。")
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
                            Text("监控时长 \(s.durationText)")
                            Text("整机内存峰值 \(Int(s.peakMemRatio * 100))%")
                            if s.gpuSamples > 0 { Text("整机 GPU 均值 \(s.avgGPU)%") }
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
            Text(liveBytes(bytes)).font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
        }
    }

    @ViewBuilder
    func runningDetail(_ g: RunningGroup) -> some View {
        if g.individual, let child = g.children.first {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(child.name).font(.headline)
                    Spacer()
                    processPinButton(child)
                    Button { ui.selectedRunningID = nil } label: { Image(systemName: "xmark") }
                }
                Text("PID \(child.pid)").monospacedDigit()
                HStack {
                    metric("CPU · 单核", String(format: "%.1f%%", child.cpu))
                    metric("内存 RSS", liveBytes(child.rss))
                }
                ProcessLocation(child: child, ports: inv.ports, scanning: inv.scanningPorts,
                                projects: development.snapshot.index.projects.values.map(\.id),
                                refresh: { inv.scanPorts() },
                                openProject: { path in
                                    navigate(.projects)
                                    workspace.selection = path
                                    ui.query = path
                                },
                                openServices: {
                                    navigate(.services)
                                    ui.query = String(child.pid)
                                },
                                openLaunch: {
                                    navigate(.launch)
                                    ui.query = child.name
                                },
                                launchPrograms: inv.launchItems.map(\.program))
                    .id(g.id)
            }
        } else {
            applicationDetail(g)
        }
    }

    private func applicationDetail(_ g: RunningGroup) -> some View {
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
                metric("CPU · 单核", String(format: "%.1f%%", g.cpu))
                metric("内存 RSS", liveBytes(g.rss))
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
                                Text(liveBytes(child.rss))
                                    .font(.system(size: 10.5, weight: .medium)).monospacedDigit()
                                    .foregroundStyle(T.text2)
                                    .frame(width: 54, alignment: .trailing)
                                Button {
                                    ui.individualProcesses = true
                                    ui.liveFilter = .all
                                    ui.query = String(child.pid)
                                    ui.selectedRunningID = child.liveID
                                } label: { Image(systemName: "chevron.right") }
                                .buttonStyle(.plain).help("查看进程详情")
                                processPinButton(child)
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
                if let jump = LiveJump.destination(
                    path: g.path,
                    cwd: nil,
                    projects: development.snapshot.index.projects.values.map(\.id),
                    ports: inv.ports.map { (pid: $0.pid, process: $0.processName) },
                    pid: g.children.first?.pid ?? 0,
                    launchPrograms: inv.launchItems.map(\.program)
                ) {
                    Button(jump.page == .projects ? "查看项目" : jump.page == .services ? "查看服务" : "查看启动项") {
                        navigate(jump.page)
                        ui.query = jump.query
                        if jump.page == .projects { workspace.selection = jump.query }
                    }
                    .buttonStyle(GhostButtonStyle())
                }
                if inv.apps.contains(where: { $0.id == g.path }) {
                    Button("查看磁盘占用") {
                        ui.selection = g.path
                        showInstalledApps()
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
                previewLargeFilesCleanup([item])
            } label: {
                Label("将此文件移到废纸篓", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle(destructive: true))
        }
    }

    // MARK: - Ports Context Inspector

    var portsGuideRail: some View {
        let groups = Dictionary(grouping: inv.ports, by: \.pid)
        let ranked = groups.values.compactMap { $0.first }.filter { $0.rss != nil }
            .sorted { ($0.rss ?? 0) > ($1.rss ?? 0) }
        return VStack(alignment: .leading, spacing: 12) {
            sectionTitle("服务分布 · \(groups.count) 个进程")
            ForEach([ServiceKind.ai, .dev, .database, .system, .other], id: \.rawValue) { kind in
                let count = inv.ports.filter { $0.kind == kind }.count
                if count > 0 {
                    HStack {
                        Label(kind.rawValue, systemImage: kind.icon).frame(width: 100, alignment: .leading)
                        ProgressView(value: Double(count), total: Double(max(inv.ports.count,1)))
                        Text(String(count)).monospacedDigit()
                    }
                }
            }
            Divider()
            sectionTitle("内存排行 · 每个进程计一次")
            ForEach(Array(ranked.prefix(5))) { item in
                Button { focusPort(item) } label: {
                    HStack {
                        Text(item.displayName).lineLimit(1)
                        Text(":" + String(item.port)).foregroundStyle(T.blue)
                        Spacer()
                        Text(liveBytes(item.rss ?? 0)).monospacedDigit()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Divider()
            sectionTitle("监听变化 · 本次运行")
            if inv.serviceTimeline.events.isEmpty { Text("尚未观察到变化").foregroundStyle(T.text2) }
            ForEach(inv.serviceTimeline.events) { event in
                HStack {
                    Image(systemName: event.added ? "plus.circle" : "minus.circle")
                        .foregroundStyle(event.added ? T.green : T.amber)
                    Text(event.label)
                    Spacer()
                    Text(event.time.formatted(date: .omitted, time: .standard)).foregroundStyle(T.text2)
                }.font(.caption)
            }
            Text("仅比较采样快照，监听消失无法证明进程崩溃。保留最近 100 条，退出后清除。").font(.caption).foregroundStyle(T.text2)
        }
    }

    func inspectServiceProcess(_ item: PortItem, pin: Bool) {
        guard let birth = item.birth, ProcessReading.read(pid: item.pid)?.identity.birthKey == birth else {
            showToast("进程已变化或不可读取", isWarning: true)
            inv.scanPorts()
            return
        }
        let name = item.executable.isEmpty ? item.processName : URL(fileURLWithPath: item.executable).lastPathComponent
        let child = ChildProcess(pid: item.pid, name: name, cpu: item.cpu ?? 0,
                                 rss: item.rss ?? 0, sampledAt: inv.serviceTimeline.updated ?? Date())
        navigate(.processes)
        ui.individualProcesses = true
        ui.liveFilter = .all
        ui.query = String(item.pid)
        ui.selectedRunningID = child.liveID
        if pin { pinProcess(child) }
        monitor.tick()
    }

    private func serviceResources(_ item: PortItem) -> some View {
        let samples = inv.serviceTimeline.samples[item.id] ?? []
        let cpu = zip(samples, samples.dropFirst()).compactMap { $1.cpuPercent(since: $0) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                metric("CPU · 单核", item.cpuText)
                metric("内存 RSS", item.rss.map(liveBytes) ?? "—")
            }
            if samples.count > 2 {
                HStack {
                    Sparkline(values: cpu, color: T.blue)
                    Sparkline(values: samples.map { Double($0.residentBytes) }, color: T.teal)
                }.frame(height: 30)
                Text("最近 \(samples.count) 次采样 · 独立纵轴").font(.caption).foregroundStyle(T.text2)
            }
            metaRow("进程运行时间", item.age)
            if let path = item.directory {
                metaRow("工作目录", path)
                Button("在访达中打开目录") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                if let project = item.project(in: serviceProjectPaths) {
                    Button("查看项目 · " + URL(fileURLWithPath: project).lastPathComponent) {
                        navigate(.projects)
                        workspace.selection = project
                        ui.query = project
                    }
                }
            }
            ForEach(development.snapshot.entries.filter { $0.pids.contains(item.pid) }) { env in
                Button("查看环境 · " + env.source + " " + env.version) {
                    navigate(.environment)
                    development.kind = .environment
                    development.selection = env.id
                }
            }
            HStack {
                Button("查看进程") { inspectServiceProcess(item, pin: false) }
                Button("固定监控") { inspectServiceProcess(item, pin: true) }
            }.disabled(item.birth == nil)
        }
    }

    func portDetail(_ item: PortItem) -> some View {
        let localURL = item.endpoint
        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                Text(":\(String(item.port))")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(T.blue)
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(T.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.processName).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text1)
                    Text(item.verifiedInterface.map { "上次验证 · " + $0 } ?? item.serviceHint ?? item.kind.rawValue)
                        .font(.system(size: 11)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedPortID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            VStack(alignment: .leading, spacing: 7) {
                serviceResources(item)
                metaRow("端口号", String(item.port))
                if !item.executable.isEmpty { metaRow("可执行文件", item.executable) }
                metaRow("进程 PID", "#\(String(item.pid))")
                metaRow("运行用户", item.user)
                metaRow("监听地址", "\(item.addresses.joined(separator: " · "))（\(item.isLocalOnly ? "仅本机" : "非回环监听")）")
            }

            if item.isWebLike || item.kind == .dev {
                ServiceCheck(item: item, checked: { label in
                    if let index = inv.ports.firstIndex(where: { $0.id == item.id && $0.addresses == item.addresses }) {
                        inv.ports[index].verifiedInterface = label
                    }
                }, openModel: { name in
                    navigate(.models)
                    ui.modelScope = "全部"
                    ui.modelProviderFilter = nil
                    ui.query = name
                }).id(item.id + item.endpoint)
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

            if !item.systemService {
                HStack {
                    Button("停止服务") { confirmServiceStop(item, signal: SIGTERM) }
                    Menu("更多") {
                        Button("中断进程 (SIGINT)") { confirmServiceStop(item, signal: SIGINT) }
                        Button("强制结束进程 (SIGKILL)") { confirmServiceStop(item, signal: SIGKILL) }
                    }.fixedSize()
                }.disabled(item.birth == nil || inv.portScanFailed)
                Text("停止进程会影响其全部监听端口。").font(.caption).foregroundStyle(T.text2)
            }
        }
    }

    // MARK: - Project Artifacts Context Inspector

    var projectsGuideRail: some View {
        let total = inv.projectArtifacts.reduce(0) { $0 + $1.size }
        return VStack(alignment: .leading, spacing: 14) {
            sectionTitle("闲置项目瘦身说明")
            HStack(spacing: 8) {
                metric("构建依赖项", "\(inv.projectArtifacts.count) 项")
                metric("总计占用", humanSize(total))
            }
            SurfaceCard(padding: 13, tint: T.green) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("根据项目清单识别构建产物")
                        .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(T.text1)
                    Text("清理前请检查目录内容，确认没有手动保存的文件。移入废纸篓的目录可从清理记录还原。")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    func projectDetail(_ item: ProjectArtifactItem) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.kind.icon)
                    .font(.system(size: 22))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.projectName).font(.system(size: 14, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(2)
                    Text("\(item.artifactName) · \(humanSize(item.size))")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedProjectID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            SurfaceCard(padding: 12, tint: tint) {
                Text(item.kind.rebuildHint)
                    .font(.system(size: 11.5)).foregroundStyle(T.text1)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow("项目活跃", relativeDate(item.lastActive))
                metaRow("依赖类型", item.kind.rawValue)
                metaRow("项目路径", item.projectURL.path)
            }

            HStack(spacing: 8) {
                Button("打开项目目录") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.projectURL])
                }
                .buttonStyle(GhostButtonStyle())
                Button("定位 \(item.artifactName)") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.artifactURL])
                }
                .buttonStyle(GhostButtonStyle())
            }

            Button {
                previewProjectsCleanup([item])
            } label: {
                Label("将 \(item.artifactName) 移到废纸篓", systemImage: "trash")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(GhostButtonStyle(destructive: true))
        }
    }

    // MARK: - Local AI Models Context Inspector

    var modelsGuideRail: some View {
        let items = inv.localModels
        let shared = items.filter { $0.sharedWeights }.count
        return VStack(alignment:.leading,spacing:14) {
            runtimeRail
            sectionTitle("来源与占用")
            SurfaceCard(padding:14) {
                VStack(alignment:.leading,spacing:12) {
                    ForEach(AIModelProvider.allCases) { provider in
                        let group = items.filter { $0.provider == provider }
                        let bytes = provider == .ollama ? inv.ollamaModelBytes : group.reduce(Int64(0)) { $0 + $1.size }
                        if !group.isEmpty {
                            let incomplete = group.contains { $0.scanIssue != nil }
                            let tint = Color(nsColor:nsColor(provider.tint))
                            Button {
                                ui.modelScope = "全部"
                                ui.modelProviderFilter = provider
                            } label: {
                                HStack {
                                    Image(systemName:provider.icon).foregroundStyle(tint)
                                    Text(provider.rawValue + " · " + String(group.count))
                                    Spacer()
                                    Text(incomplete && bytes == 0 ? "未知" : (incomplete ? "≥" : "") + humanSize(bytes)).monospacedDigit()
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if bytes > 0 {
                                ProgressView(value:Double(bytes)/Double(max(1,inv.localModelStorageBytes))).tint(tint)
                            }
                        }
                    }
                }
            }
            sectionTitle("资产检查")
            VStack(alignment:.leading,spacing:10) {
                ForEach(["待检查","共享权重","名称相近"],id:\.self) { scope in
                    let count = scope == "共享权重" ? shared : items.filter { scope == "待检查" ? $0.scanIssue != nil : $0.hasRelatedModel }.count
                    Button {
                        ui.modelScope = scope
                        ui.modelProviderFilter = nil
                    } label: {
                        HStack { Text(scope); Spacer(); Text("\(count) 项"); Image(systemName:"chevron.right") }.contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(count == 0)
                }
            }
            Divider()
            Toggle("跨页面记录 Ollama 加载",isOn:$observeOllamaInBackground).toggleStyle(.switch).controlSize(.small)
            Text(observeOllamaInBackground ? "主窗口打开时，离开模型页或切到后台后每分钟检查一次本机服务。" : "仅在模型页处于前台时检查本机服务。")
                .font(.caption).foregroundStyle(T.text2)
            let days = ui.observationDays.count
            Text("近 90 天有 \(days) 天成功采样").font(.callout.weight(.medium))
            let candidates = items.filter { recoveryCandidate($0) }
            Button {
                ui.modelScope = "回收候选"
                ui.modelProviderFilter = nil
            } label: {
                HStack {
                    Text("回收候选 · \(candidates.count) 项")
                    Spacer()
                    Text(humanSize(candidates.reduce(Int64(0)) { $0 + ($1.estimatedRemovalBytes ?? 0) }))
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(candidates.isEmpty)
            Text(ui.runtime == nil ? "连接本机 Ollama 后评估回收候选。" : days < ModelObservation.minimumDays ? "至少需要 30 个采样日。没有加载记录的模型不会列为候选。" : "仅列出有记录且近 90 天未观察到再次加载的标签。采样可能遗漏短时使用，清理前请核实。").font(.caption).foregroundStyle(T.text2)
            Text("名称相近仅供比较。共享权重按同一 Ollama 目录的模型分片摘要判断。").font(.caption).foregroundStyle(T.text2)
        }
    }

    func modelDetail(_ item: LocalModelItem) -> some View {
        let tint = Color(nsColor: nsColor(item.provider.tint))
        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.provider.icon)
                    .font(.system(size: 22))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.displayName).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(T.text1)
                        .lineLimit(2)
                    Text("\(item.provider.rawValue) · \(item.sizeLabel)")
                        .font(.system(size: 11.5)).foregroundStyle(T.text2)
                }
                Spacer()
                Button { ui.selectedModelID = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(GhostButtonStyle())
            }

            projectLinks(item)
            runtimeDetail(item)
            if let issue = item.scanIssue {
                Label(issue,systemImage:"exclamationmark.triangle.fill").foregroundStyle(T.amber)
                Text(item.provider == .ollama ? "当前目录的清单或分片不完整。请核对模型目录、外置磁盘和下载状态。仅统计已读到的分片。" : "部分目录无法读取，请核对访问权限。")
                    .font(.callout).foregroundStyle(T.text2)
            } else if item.provider != .hfDataset {
                InferenceCard(item: item, monitor: monitor).id(item)
                if item.provider == .ollama {
                    BenchmarkCard(item: item).id(item)
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                metaRow("模型标识", item.displayName)
                if item.provider == .ollama {
                    metaRow("上次观察加载", item.manifestDigest.flatMap { ui.lastLoaded[$0] }?.formatted() ?? "暂无记录")
                    metaRow("标签引用大小", item.sizeLabel)
                    if let shared = item.sharedBytes { metaRow("共享分片",humanSize(shared)) }
                    metaRow("移除后预计释放", item.estimatedRemovalBytes.map(humanSize) ?? "暂无完整数据")
                }
                metaRow("最后更新", relativeDate(item.modified))
                metaRow("缓存路径", item.url.path)
            }

            HStack(spacing: 8) {
                Button("复制标识") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.displayName, forType: .string)
                    showToast("已复制：\(item.displayName)")
                }
                .buttonStyle(GhostButtonStyle())
                Button("在访达中显示") {
                    NSWorkspace.shared.activateFileViewerSelecting([item.url])
                }
                .buttonStyle(GhostButtonStyle())
            }

            if item.canTrashDirectly {
                Button {
                    previewModelsCleanup([item])
                } label: {
                    Label("移到废纸篓", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle(destructive: true))
            } else if item.provider == .custom {
                Text("只读目录 · 仅统计此层 GGUF 与 Safetensors 权重，不包含其他项目文件。").font(.caption).foregroundStyle(T.text2)
            } else if inv.isUsingConfiguredOllamaRoot, let cmd = item.ollamaRemovalCommand {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                    showToast("已复制：\(cmd)")
                } label: {
                    Label("复制移除命令", systemImage: "terminal")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(GhostButtonStyle())
            } else {
                Text("请在使用此目录的 Ollama 实例中移除该标签。")
                    .font(.system(size: 11))
                    .foregroundStyle(T.text2)
            }
        }
    }
}
