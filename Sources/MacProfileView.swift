import SwiftUI
import AppKit

extension ContentView {
    var macProfileArea: some View {
        let p = inv.macProfile
        let memGB = Int(round(Double(p.memoryBytes) / (1024 * 1024 * 1024)))

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                machineIdentity(p, memory:memGB)
                ProfileActions(
                    fullAccess: inv.fullDiskAccess, available: inv.disk.available, total: inv.disk.total,
                    swap: monitor.swapUsed,
                    reclaim: inv.orphans.reduce(Int64(0)) { $0 + $1.size } + inv.projectArtifacts.reduce(Int64(0)) { $0 + $1.size },
                    ports: inv.ports.filter { $0.kind != .system }.count,
                    privacy: ui.overviewPrivacy
                ) { page in
                    if page == .processes { ui.trainingMode = false }
                    if page == .mac { ui.fdaBannerDismissed = false; navigate(.overview) }
                    else { navigate(page) }
                }

                HStack {
                    Picker("本机视图",selection:$ui.machineTab) {
                        Text("硬件概览").tag(0)
                        Text("AI 开发能力").tag(1)
                        Text("显示与连接").tag(2)
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth:390)
                    Spacer()
                    if inv.scanningHardware || inv.loadingMacProfile {
                        ProgressView().controlSize(.small)
                        Text("读取硬件中").foregroundStyle(T.text2)
                    }
                    Button {
                        let md = p.markdownReport(hardware:inv.hardware,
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
                    .buttonStyle(GhostButtonStyle()).disabled(inv.loadingMacProfile || inv.scanningHardware)

                    Button { inv.loadMacProfile() } label: {
                        Image(systemName: "arrow.clockwise").font(T.Font.caption.weight(.medium))
                    }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(inv.loadingMacProfile)
                    .help("重新读取本机信息")
                }

                if ui.machineTab == 1 {
                    MacInferenceView(monitor:monitor)
                    HStack {
                        Button("模型管理",systemImage:"brain.head.profile") { ui.viewMode = .models }
                        Button("开发环境",systemImage:"terminal") { navigate(.environment) }
                    }.buttonStyle(GhostButtonStyle())
                } else if ui.machineTab == 2 {
                    connections
                } else {
                // 2x2 Hardware & System Grid
                HStack(alignment: .top, spacing: 14) {
                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            cardHeader("cpu", T.blue, "处理器与图形")
                            specRow("芯片型号", p.chipName)
                            specRow("核心拓扑", p.totalCores == 0 ? "未读取" : p.perfCores > 0
                                    ? "\(p.totalCores) 核（\(p.perfCores) 性能核 + \(p.effCores) 能效核）"
                                    : "\(p.totalCores) 核")
                            specRow("指令架构", p.arch)
                            specRow("图形处理器", inv.hardware.gpu == "—" ? p.gpuName : inv.hardware.gpu)
                            specRow("Metal 设备", inv.hardware.metal)
                            specRow("内存规格", inv.hardware.memory)
                            specRow("内存页大小", "\(p.pageSizeBytes / 1024) KiB")
                            if p.chipName == "Apple M2 Pro" || p.chipName == "Apple M2 Max" {
                                specRow("神经网络引擎","16 核 · 15.8 TOPS（标称）")
                                specRow("内存带宽",p.chipName == "Apple M2 Pro" ? "200 GB/s（标称）" : "400 GB/s（标称）")
                                Link("Apple 芯片规格 ↗",destination:URL(string:"https://www.apple.com/newsroom/2023/01/apple-unveils-m2-pro-and-m2-max-next-generation-chips-for-next-level-workflows/")!).font(.caption)
                            }
                            specRow("当前散热", monitor.thermalAssessment.title)
                        }
                    }

                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                cardHeader("memorychip", T.purple, "内存与 SSD 健康")
                                Spacer()
                                if !p.ssd.hasSmartctl {
                                    Button {
                                        let cmd = "brew install smartmontools"
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(cmd, forType: .string)
                                        showToast("已复制：\(cmd)，安装后可查看终身 TBW 写入量")
                                    } label: {
                                        Text("启用 TBW 寿命检测")
                                            .font(.system(size: 9.5, weight: .medium))
                                            .foregroundStyle(T.accent)
                                    }
                                    .buttonStyle(.plain)
                                    .help("复制 brew install smartmontools 以读取 NVMe 终身累计写入量与磨损度")
                                }
                            }
                            specRow("物理内存", "\(memGB) GB（已用 \(humanSize(monitor.memUsed)) · Swap \(humanSize(monitor.swapUsed))）")
                            specRow("NVMe 设备", inv.hardware.drives)
                            specRow("系统盘", "\(p.ssd.mediaName) · \(p.ssd.smartStatus)")
                            specRow("各盘累计最大", p.ssd.sessionBytesRead == 0 && p.ssd.sessionBytesWritten == 0 ? "未读取" : "读 \(humanSize(p.ssd.sessionBytesRead)) · 写 \(humanSize(p.ssd.sessionBytesWritten))")
                            if let tbw = p.ssd.lifetimeTBW {
                                let wearStr = p.ssd.wearPercentUsed.map { " · 磨损 \($0)%" } ?? ""
                                specRow("终身累计写入", "\(tbw)\(wearStr)")
                            }
                            if let hours = p.ssd.powerOnHours { specRow("通电时间","\(hours) 小时") }
                            specRow("卷空间", "可用 \(humanSize(inv.disk.available)) / 共 \(humanSize(inv.disk.total))")
                        }
                    }
                }

                HStack(alignment: .top, spacing: 14) {
                    SurfaceCard(padding: 15) {
                        VStack(alignment: .leading, spacing: 9) {
                            cardHeader("apple.terminal", T.teal, "系统与运行环境")
                            specRow("macOS 版本", "\(p.osVersion) (Build \(p.osBuild))")
                            specRow("Rosetta 2",p.arch == "arm64" ? (p.rosettaInstalled ? "已检测到" : "未检测到") : "—")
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
                                specRow("当前电量", p.battery.percent < 0 ? "—" : "\(p.battery.percent)%\(p.battery.charging ? "（充电中）" : "")")
                                specRow("循环次数", p.battery.cycleCount.map { "\($0) 次" } ?? "—")
                                specRow("满充 / 设计", [p.battery.fullCapacity,p.battery.designCapacity].map { $0.map { "\($0) mAh" } ?? "—" }.joined(separator:" / "))
                                specRow("估算健康度", p.battery.maxCapacityPct.map { "\($0)%" } ?? "—")
                                specRow("防休眠守护", monitor.preventSleep ? "已开启 (caffeinate)" : "未开启")
                            } else {
                                specRow("电池", "未检测到内置电池")
                                specRow("防休眠守护", monitor.preventSleep ? "已开启 (caffeinate)" : "未开启")

                            }
                        }
                    }
                }

                DisclosureGroup("开发工具快检") {
                // Developer & AI Toolchain Grid
                SurfaceCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            cardHeader("wrench.and.screwdriver.fill", T.amber, "本地开发与 AI 工具链快检")
                            Spacer()
                            let installedCount = p.devTools.filter { $0.installed }.count
                            Text("已检测到 \(installedCount) / \(p.devTools.count) 项")
                                .font(T.Font.caption).foregroundStyle(T.text2)
                        }

                        let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10),
                                    GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                        LazyVGrid(columns: cols, spacing: 10) {
                            ForEach(p.devTools) { tool in
                                HStack(spacing: 10) {
                                    Image(systemName: tool.installed ? "checkmark.circle.fill" : "minus.circle")
                                        .font(T.Font.body)
                                        .foregroundStyle(tool.installed ? T.green : T.text2)
                                    VStack(alignment: .leading, spacing: 1.5) {
                                        Text(tool.name)
                                            .font(T.Font.bodyMedium.weight(.semibold))
                                            .foregroundStyle(tool.installed ? T.text1 : T.text2)
                                        Text(tool.detail)
                                            .font(T.Font.micro)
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
                                                .font(T.Font.micro)
                                                .foregroundStyle(T.text2)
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

                }
                }
            }
            .padding(T.Space.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(T.canvas)
    }

    private func machineIdentity(_ p:MacProfile,memory:Int) -> some View {
        SurfaceCard(padding:18,tint:T.blue) {
            VStack(alignment:.leading,spacing:16) {
                HStack(spacing:14) {
                    Image(systemName:p.friendlyModel.contains("MacBook") || p.battery.present ? "laptopcomputer" : p.friendlyModel.contains("mini") ? "macmini" : p.friendlyModel.contains("Studio") ? "macstudio" : "desktopcomputer")
                        .font(.system(size:39,weight:.light)).foregroundStyle(T.blue).frame(width:64)
                    VStack(alignment:.leading,spacing:5) {
                        Text(p.friendlyModel).font(.title2.bold())
                        Text(p.chipName + "  ·  macOS " + p.osVersion + "  ·  " + p.modelID).foregroundStyle(T.text2)
                    }
                    Spacer()
                    Button("运行状态",systemImage:"waveform.path.ecg") { navigate(.processes) }
                    Button("存储空间",systemImage:"internaldrive") { ui.viewMode = .overview }
                }.buttonStyle(GhostButtonStyle())
                Divider()
                HStack(spacing:16) {
                    keyMetric("CPU","cpu",p.totalCores > 0 ? "\(p.totalCores) 核" : "—",T.blue)
                    keyMetric("GPU","square.stack.3d.up",inv.hardware.cores == "—" ? "—" : inv.hardware.cores + " 核",T.purple)
                    keyMetric(p.arch == "arm64" ? "统一内存" : "物理内存","memorychip","\(memory) GB",T.teal)
                    keyMetric("卷可用空间","internaldrive",inv.disk.total > 0 ? humanSize(inv.disk.available) : "—",T.amber)
                }
            }
        }
    }

    private func keyMetric(_ name:String,_ icon:String,_ value:String,_ tint:Color) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Label(name,systemImage:icon).font(.callout).foregroundStyle(tint)
            Text(value).font(.system(size:21,weight:.semibold,design:.rounded)).monospacedDigit()
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    private var connections:some View {
        let h = inv.hardware
        let screens = NSScreen.screens.map { screen in
            let hz = screen.maximumFramesPerSecond
            let size = screen.frame.size
            let name = screen.localizedName
            let hdr = screen.maximumPotentialExtendedDynamicRangeColorComponentValue > 1 ? " · 支持 EDR" : ""
            return name + " · \(Int(size.width)) × \(Int(size.height)) pt" + (hz > 0 ? " · 最高 \(hz) Hz" : "") + hdr
        }
        return VStack(alignment:.leading,spacing:14) {
            SurfaceCard(padding:16) {
                VStack(alignment:.leading,spacing:12) {
                    cardHeader("display",T.blue,"显示器与网络")
                    specRow("显示器",screens.isEmpty ? "未读取" : screens.joined(separator:"\n"))
                    if !h.displays.isEmpty { specRow("系统报告",h.displays.joined(separator:"\n")) }
                    specRow("Wi-Fi",h.wifi)
                    specRow("以太网",h.ethernet.isEmpty ? "未读取" : h.ethernet.joined(separator:" · "))
                }
            }
            SurfaceCard(padding:16) {
                VStack(alignment:.leading,spacing:12) {
                    cardHeader("cable.connector",T.teal,"连接设备")
                    specRow("USB",h.usb.isEmpty ? "—" : h.usb.joined(separator:" · "))
                    specRow("Thunderbolt",h.thunderbolt.isEmpty ? "—" : h.thunderbolt.joined(separator:" · "))
                    specRow("蓝牙",h.bluetooth.isEmpty ? "—" : h.bluetooth.joined(separator:" · "))
                }
            }
            Text(h.failed ? "读取系统报告失败，请刷新重试。" : "— 表示未检测到设备或系统未返回信息。外设名称仅在本页显示。").font(.caption).foregroundStyle(T.text2)
        }
    }

    private func cardHeader(_ icon: String, _ tint: Color, _ title: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: icon)
                .font(T.Font.caption.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            Text(title)
                .font(T.Font.cardTitle)
                .foregroundStyle(T.text1)
        }
    }

    private func specRow(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(k)
                .font(T.Font.caption)
                .foregroundStyle(T.text2)
                .frame(width: 82, alignment: .leading)
            Text(v)
                .font(T.Font.bodyMedium)
                .foregroundStyle(T.text1)
                .textSelection(.enabled)
                .fixedSize(horizontal:false,vertical:true)
            Spacer(minLength: 0)
        }
    }
}

private struct ProfileActions: View {
    @ObservedObject private var usage = TokenStore.shared
    @ObservedObject private var quota = QuotaState.shared
    let fullAccess: Bool
    let available: Int64
    let total: Int64
    let swap: Int64
    let reclaim: Int64
    let ports: Int
    let privacy: Bool
    let open: (LensPage) -> Void

    private func icon(for id: String) -> String {
        switch id {
        case "ports": return "network"
        case "space": return "internaldrive"
        case "fda": return "lock.shield"
        default: return "chart.bar.fill"
        }
    }

    private var actions: [TodayTodo] {
        let low = privacy ? nil : quota.quota?.windows.first {
            $0.usedPercent >= 80 && ($0.resetsAt ?? .infinity) > Date().timeIntervalSince1970
        }
        var tasks = TodayTodos.items(fullDiskAccess: fullAccess, usageLoaded: usage.ledger != nil,
            diskAvailable: available, diskTotal: total, swapUsed: swap, reclaimBytes: reclaim,
            quotaLow: !privacy && quota.low && low == nil)
        if usage.ledger != nil {
            tasks.insert(TodayTodo(id: "tokens", title: "今日 Token",
                detail: TokenNotation.compact.display(usage.today), page: .usage), at: 0)
        }
        if let low {
            tasks.append(TodayTodo(id: "quota", title: "Codex " + low.title,
                detail: "剩余 " + String(Int(max(0, 100 - low.usedPercent))) + "% · 查看重置时间", page: .usage))
        }
        if ports > 0 {
            tasks.append(TodayTodo(id: "ports", title: "开发与 AI 服务",
                detail: String(ports) + " 个监听端口", page: .services))
        }
        return tasks
    }

    var body: some View {
        let items = actions
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: T.Space.section)], spacing: T.Space.section) {
            ForEach(items, id: \.id) { item in
                let warning = ["disk", "swap", "quota"].contains(item.id)
                Button { open(item.page) } label: {
                    SurfaceCard(padding: T.Space.compactCard) {
                        HStack(spacing: 10) {
                            Image(systemName: warning ? "exclamationmark.triangle.fill" : icon(for: item.id))
                                .foregroundStyle(warning ? T.amber : T.blue)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(T.Font.bodyMedium)
                                Text(item.detail)
                                    .font(item.id == "tokens" ? .title3.bold() : T.Font.caption)
                                    .foregroundStyle(item.id == "tokens" ? T.blue : T.text2)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(T.Font.micro).foregroundStyle(T.text2)
                        }.frame(minHeight: 46)
                    }
                }.buttonStyle(.plain).help(item.detail)
            }
        }
    }
}
