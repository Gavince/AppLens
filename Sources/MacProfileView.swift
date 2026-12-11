import SwiftUI
import AppKit

extension ContentView {
    var macProfileArea: some View {
        let p = inv.macProfile
        let memGB = Int(round(Double(p.memoryBytes) / (1024 * 1024 * 1024)))

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Header
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("本机透视")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundStyle(T.text1)
                        Text("完整呈现硬件拓扑、系统环境与开发工具链，助你精准调优与排错")
                            .font(.system(size: 12))
                            .foregroundStyle(T.text2)
                    }
                    Spacer()
                    Button {
                        let md = p.markdownReport(
                            disk: inv.disk,
                            monitor: monitor,
                            appCount: inv.apps.count,
                            intelCount: inv.intelApps.count
                        )
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(md, forType: .string)
                        showToast("已复制 Markdown 本机配置报告，可直接粘贴给 AI 调优")
                    } label: {
                        Label("复制配置报告", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(PrimaryButtonStyle())

                    Button { inv.loadMacProfile() } label: {
                        Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(inv.loadingMacProfile)
                    .help("重新读取本机信息")
                }

                // Urgent real-time alert banner (only shown when action is actually needed)
                let swapHigh = monitor.swapUsed > 4 * 1024 * 1024 * 1024
                let diskLow = inv.disk.total > 0 && Double(inv.disk.available) / Double(inv.disk.total) < 0.18
                if swapHigh || diskLow {
                    SurfaceCard(padding: 13, tint: swapHigh ? T.red : T.amber) {
                        HStack(spacing: 12) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 15))
                                .foregroundStyle(swapHigh ? T.red : T.amber)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(swapHigh
                                     ? "当前 Swap 已占用 \(humanSize(monitor.swapUsed))，物理内存偏紧"
                                     : "Macintosh HD 可用空间偏低（\(humanSize(inv.disk.available))）")
                                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(T.text1)
                                Text(swapHigh
                                     ? "关闭不用的高内存日常应用可立刻缓解内存压力并提升响应速度。"
                                     : "建议保留 15%–20% 可用空间以维持 APFS 与 SSD 最佳性能。")
                                    .font(.system(size: 11)).foregroundStyle(T.text2)
                            }
                            Spacer()
                            if swapHigh {
                                Button("去释放内存") {
                                    ui.trainingMode = true
                                    ui.viewMode = .live
                                }
                                .buttonStyle(PrimaryButtonStyle(tint: T.red))
                            }
                            if diskLow {
                                Button("去清理空间") { ui.viewMode = .overview }
                                    .buttonStyle(GhostButtonStyle())
                            }
                        }
                    }
                }

                // Clean Apple-native Hero Machine Card (zero GPU overhead)
                let memRatio = monitor.memTotal > 0 ? Double(monitor.memUsed) / Double(monitor.memTotal) : 0
                let thermal = monitor.thermalAssessment
                SurfaceCard(padding: 18, tint: T.blue) {
                    HStack(spacing: 16) {
                        Image(systemName: p.battery.present ? "laptopcomputer" : "desktopcomputer")
                            .font(.system(size: 36, weight: .light))
                            .foregroundStyle(T.blue)
                            .frame(width: 60, height: 60)
                            .background(T.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(p.friendlyModel)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundStyle(T.text1)
                                Text(p.modelID)
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(T.text3)
                                    .padding(.horizontal, 7).padding(.vertical, 2)
                                    .background(T.layer3.opacity(0.7), in: Capsule())
                            }
                            Text("\(p.chipName) · \(memGB) GB 统一内存 · macOS \(p.osVersion) (\(p.osBuild))")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(T.text2)

                            HStack(spacing: 8) {
                                if p.perfCores > 0 {
                                    specPill("性能核 \(p.perfCores)P", tint: T.blue)
                                    specPill("能效核 \(p.effCores)E", tint: T.teal)
                                } else {
                                    specPill("\(p.totalCores) 核 CPU", tint: T.blue)
                                }
                                specPill(p.gpuName, tint: T.purple)
                                specPill("Rosetta 2: \(p.rosettaInstalled ? "已装" : "未装")",
                                         tint: p.rosettaInstalled ? T.amber : T.green)
                            }
                            .padding(.top, 2)
                        }

                        Spacer(minLength: 12)

                        // Quick live health trio
                        HStack(spacing: 14) {
                            heroStatusBadge(
                                title: "内存占用",
                                value: "\(Int(round(memRatio * 100)))%",
                                color: memRatio >= 0.85 ? T.red : (memRatio >= 0.72 ? T.amber : T.green)
                            )
                            heroStatusBadge(
                                title: "可用磁盘",
                                value: humanSize(inv.disk.available),
                                color: inv.disk.usedRatio > 0.85 ? T.red : T.blue
                            )
                            heroStatusBadge(
                                title: "散热状态",
                                value: thermal.title,
                                color: thermal.level >= 2 ? T.red : (thermal.level == 1 ? T.amber : T.green)
                            )
                        }
                    }
                }

                // 2x2 Hardware & System Grid
                HStack(alignment: .top, spacing: 14) {
                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            cardHeader("cpu", T.blue, "处理器与图形")
                            specRow("芯片型号", p.chipName)
                            specRow("核心拓扑", p.perfCores > 0
                                    ? "\(p.totalCores) 核（\(p.perfCores) 性能核 + \(p.effCores) 能效核）"
                                    : "\(p.totalCores) 核")
                            specRow("指令架构", p.arch)
                            specRow("图形处理器", p.gpuName)
                            specRow("当前散热", monitor.thermalAssessment.title)
                        }
                    }

                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            cardHeader("memorychip", T.purple, "内存与储存")
                            specRow("统一内存", "\(memGB) GB（页大小 \(p.pageSizeBytes / 1024) KB）")
                            specRow("物理占用", "\(humanSize(monitor.memUsed)) / \(humanSize(monitor.memTotal))")
                            specRow("虚拟内存", monitor.swapUsed > 0 ? "\(humanSize(monitor.swapUsed)) / \(humanSize(monitor.swapTotal))" : "几乎未用")
                            specRow("Macintosh HD", "可用 \(humanSize(inv.disk.available)) / 共 \(humanSize(inv.disk.total))")
                            specRow("已安装应用", "\(inv.apps.count) 个（Intel 转译 \(inv.intelApps.count) 个）")
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            cardHeader("apple.terminal", T.teal, "系统与运行环境")
                            specRow("macOS 版本", "\(p.osVersion) (Build \(p.osBuild))")
                            specRow("Darwin 内核", p.kernelVersion)
                            specRow("主机名", p.hostName)
                            specRow("已开机时长", monitor.uptimeText)
                            specRow("磁盘权限", inv.fullDiskAccess ? "已开启完全磁盘访问" : "未开启完全磁盘访问")
                        }
                    }

                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            cardHeader(p.battery.present ? "battery.100" : "bolt.fill", T.green, "电源与电池健康")
                            if p.battery.present {
                                specRow("供电模式", p.battery.onAC ? "交流电源" : "电池供电")
                                specRow("当前电量", "\(p.battery.percent)%\(p.battery.charging ? "（充电中）" : "")")
                                specRow("循环次数", p.battery.cycleCount.map { "\($0) 次" } ?? "—")
                                specRow("电池健康度", p.battery.maxCapacityPct.map { "\($0)%" } ?? "—")
                                specRow("防休眠守护", monitor.preventSleep ? "已开启 (caffeinate)" : "未开启")
                            } else {
                                specRow("供电模式", "交流电源（台式 Mac）")
                                specRow("防休眠守护", monitor.preventSleep ? "已开启 (caffeinate)" : "未开启")
                                specRow("建议", "持续高负载训练无电池功耗墙限制")
                            }
                        }
                    }
                }

                // Developer & AI Toolchain Grid
                SurfaceCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            cardHeader("wrench.and.screwdriver.fill", T.amber, "本地开发与 AI 工具链快检")
                            Spacer()
                            let installedCount = p.devTools.filter { $0.installed }.count
                            Text("已检测到 \(installedCount) / \(p.devTools.count) 项")
                                .font(.system(size: 11)).foregroundStyle(T.text3)
                        }

                        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10),
                                    GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                        LazyVGrid(columns: cols, spacing: 10) {
                            ForEach(p.devTools) { tool in
                                HStack(spacing: 10) {
                                    Image(systemName: tool.installed ? "checkmark.circle.fill" : "minus.circle")
                                        .font(.system(size: 13))
                                        .foregroundStyle(tool.installed ? T.green : T.text3)
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(tool.name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(tool.installed ? T.text1 : T.text3)
                                        Text(tool.detail)
                                            .font(.system(size: 10))
                                            .foregroundStyle(T.text2)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    if tool.installed && !tool.path.isEmpty {
                                        Button {
                                            NSPasteboard.general.clearContents()
                                            NSPasteboard.general.setString(tool.path, forType: .string)
                                            showToast("已复制路径：\(tool.path)")
                                        } label: {
                                            Image(systemName: "doc.on.doc")
                                                .font(.system(size: 10))
                                                .foregroundStyle(T.text3)
                                        }
                                        .buttonStyle(.plain)
                                        .help("复制路径 \(tool.path)")
                                    }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .background(T.layer1.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(T.border1, lineWidth: 1))
                            }
                        }
                    }
                }

                // Compact Hardware Reference Strip
                let aiTier = p.aiMemoryTierAdvice
                SurfaceCard(padding: 15) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            cardHeader("slider.horizontal.3", T.purple, "基于本机硬件的参考基准")
                            Spacer()
                            Button("前往训练模式") {
                                ui.trainingMode = true
                                ui.viewMode = .live
                            }
                            .font(.system(size: 11))
                            .buttonStyle(.plain)
                            .foregroundStyle(T.accent)
                        }
                        HStack(spacing: 12) {
                            refCell("编译推荐并发", "make -j\(p.recommendedConcurrency)", "基于 \(p.perfCores > 0 ? "\(p.perfCores) 性能核" : "\(p.totalCores) 核")")
                            refCell("DataLoader 进程", "num_workers = \(p.recommendedDataLoaderWorkers)", "平衡读盘与主线程")
                            refCell("本地模型参考", aiTier.tier, "详见「运行状态 → 训练模式」")
                        }
                    }
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(T.bgBase)
    }

    private func cardHeader(_ icon: String, _ tint: Color, _ title: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(T.text1)
        }
    }

    private func specPill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(tint.opacity(0.12), in: Capsule())
    }

    private func heroStatusBadge(title: String, value: String, color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(T.text3)
            Text(value)
                .font(.system(size: 14, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(T.layer1.opacity(0.75), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(T.border1, lineWidth: 1))
    }

    private func refCell(_ title: String, _ value: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(T.text3)
            Text(value).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(T.text1)
                .lineLimit(1)
            Text(note).font(.system(size: 10)).foregroundStyle(T.text2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(T.layer1.opacity(0.75), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(T.border1, lineWidth: 1))
    }

    private func specRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(k)
                .font(.system(size: 11))
                .foregroundStyle(T.text3)
                .frame(width: 82, alignment: .leading)
            Text(v)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(T.text1)
                .textSelection(.enabled)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
    }
}
