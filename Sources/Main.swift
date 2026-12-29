import SwiftUI
import AppKit

@main
struct MacLensApp: App {
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @AppStorage("showMenuBarStats") private var showMenuBarStats = false
    @StateObject private var menuMonitor = SystemMonitor()
    @ObservedObject private var codexQuota = QuotaState.shared

    var body: some Scene {
        Window("MacLens", id: "maclens-main") {
            ContentView()
                .background(MainWindowAnchor())
                .appAppearance()
                .onAppear {
                    AccountSync.shared.start()
                    LocalQuotaSync.shared.start()
                    ResetAlert.send = { SystemNotifier.notify(title: $0, body: $1) }
                    ResetWatch.shared.start()
                }
        }
        .defaultSize(width: 1240, height: 800)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .appInfo) {
                Button("检查更新…") {
                    AppUpdater.shared.check(userInitiated: true)
                }
            }
        }

        Settings {
            SettingsView()
        }

        MenuBarExtra(isInserted: $showMenuBarExtra) {
            MenuBarPanel(monitor: menuMonitor)
                .appAppearance()
        } label: {
            let alert = menuMonitor.memoryAssessment.level >= 2 || codexQuota.low
            let icon = alert ? "exclamationmark.triangle.fill" : "gauge.with.dots.needle.33percent"
            MenuStatusLabel(icon:icon,legacyStats:showMenuBarStats)
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MainWindowAnchor: NSViewRepresentable {
    @MainActor static weak var mainWindow: NSWindow?

    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { MainWindowAnchor.mainWindow = window }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ nsView: Anchor, context: Context) {}
}

private final class InitialCPU: ObservableObject {
    @Published var fraction: Double?
    @Published var disk = DiskSpace(total:0,available:0)
}

private struct MenuBarPanel: View {
    @StateObject private var initial = InitialCPU()
    @ObservedObject var usage = TokenStore.shared
    @ObservedObject private var quota = QuotaState.shared
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.openWindow) private var openWindow

    private func show(_ page: LensPage? = nil, group: String? = nil) {
        if let page { MenuDestination.pending = (page, group) }
        NSApp.activate()
        if let window = MainWindowAnchor.mainWindow, window.isMiniaturized || window.isVisible {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            NotificationCenter.default.post(name: MenuDestination.changed, object: nil)
        } else {
            openWindow(id: "maclens-main")
        }
    }

    var glass = LensGlass()
    @Environment(\.colorScheme) private var scheme

    private func metric(_ label:String,_ value:String,_ samples:[Double],_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:3) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(size:15,weight:.semibold)).monospacedDigit()
            Canvas { context,size in
                let points = samples.suffix(24)
                let step = size.width / 23
                var line = Path()
                for (i,value) in points.enumerated() {
                    let x = size.width - CGFloat(points.count-1-i)*step
                    let y = 2 + (size.height-4)*(1-CGFloat(min(1,max(0,value))))
                    let point = CGPoint(x:x,y:y)
                    if i == 0 { line.move(to:point) } else { line.addLine(to:point) }
                    if i == points.count-1 {
                        context.fill(Path(ellipseIn:CGRect(x:x-3,y:y-1.5,width:3,height:3)),with:.color(color))
                    }
                }
                context.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:1.6,lineCap:.round,lineJoin:.round))
            }.frame(height:16).accessibilityHidden(true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }

    var body: some View {
        let disk = initial.disk
        let memory = monitor.memoryAssessment
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("MacLens", systemImage: "gauge.with.dots.needle.33percent").font(.headline)
                Spacer()
                if memory.level > 0 {
                    Text("内存压力" + memory.title).font(.caption).foregroundStyle(memory.level == 2 ? Color.red : .orange)
                }
                SettingsLink { Image(systemName: "gearshape") }.help("设置")
            }
            Button { show(.processes) } label: {
                HStack(spacing:14) {
                    metric("CPU", (monitor.cpuFraction ?? initial.fraction).map { String(format:"%.0f%%",$0*100) } ?? "采样中",monitor.cpuTrend,.blue)
                    metric("GPU", monitor.gpu.available ? "\(monitor.gpu.deviceUtilization)%" : "—",monitor.gpuHistory,.purple)
                    metric("内存", monitor.memBreakdown.sampled ? String(format:"%.0f%%",Double(monitor.memUsed)*100/Double(max(1,monitor.memTotal))) : "—",monitor.memHistory,memory.level >= 2 ? .red : memory.level == 1 ? .orange : .teal)
                        .help(liveBytes(monitor.memUsed) + " / " + liveBytes(monitor.memTotal))
                }.contentShape(Rectangle())
            }
            Button { show(.overview) } label: {
                VStack(spacing: 5) {
                    HStack {
                        Text("磁盘").foregroundStyle(.secondary)
                        Spacer()
                        Text(disk.total > 0 ? "可用 " + humanSize(disk.available) : "—")
                    }.font(.callout)
                    ProgressView(value: disk.usedRatio).tint(disk.usedRatio > 0.9 ? Color.orange : .blue)
                    if disk.total > 0 && Double(disk.available) / Double(disk.total) < 0.18 {
                        Text("空间偏低，点此查看").font(.caption).foregroundStyle(.orange)
                    }
                }.contentShape(Rectangle())
            }
            Divider()
            Button {
                if usage.ledger == nil { usage.ensureLoaded() }
                show(.usage)
            } label: {
                HStack {
                    Text("今日 Token").font(.callout).foregroundStyle(.secondary)
                    if usage.ledger != nil {
                        let total = usage.today
                        Text(TokenNotation.compact.display(total)).font(.system(size: 17, weight: .bold)).help(total.formatted() + " tokens")
                    } else { Text(MenuBarAction.tokenLabel(hasLedger: false, today: 0)).foregroundStyle(T.blue) }
                    Spacer()
                    if let date = usage.ledger?.updated {
                        Text(date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.contentShape(Rectangle())
            }
            MenuQuota().contentShape(Rectangle()).onTapGesture { show(.accounts) }
            if quota.low {
                Button("额度偏低，查看账户") { show(.accounts) }
                    .font(.caption).foregroundStyle(.orange)
            }
            if !monitor.groups.isEmpty {
                Divider()
                VStack(spacing: 6) {
                    HStack {
                        Text("活跃任务")
                        Spacer()
                        Text("CPU").frame(width: 55, alignment: .trailing)
                        Text("内存").frame(width: 72, alignment: .trailing)
                    }.foregroundStyle(.secondary).font(.caption)
                    ForEach(Array(monitor.groups.prefix(3))) { g in
                        Button { show(.processes, group: g.id) } label: {
                            HStack {
                                if g.individual {
                                    Image(systemName: "terminal").frame(width: 16, height: 16)
                                } else {
                                    Image(nsImage: IconCache.icon(forPath: g.path)).resizable().frame(width: 16, height: 16)
                                }
                                Text(g.name).lineLimit(1)
                                Spacer()
                                Text(String(format: "%.0f%%", g.cpu)).frame(width: 55, alignment: .trailing)
                                Text(liveBytes(g.rss)).frame(width: 72, alignment: .trailing)
                            }.monospacedDigit().font(.callout).contentShape(Rectangle())
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button("打开 MacLens") { show() }.buttonStyle(.bordered).controlSize(.small)
                Spacer()
                Button("退出") { NSApp.terminate(nil) }.foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .padding(14)
        .frame(width: 300)
        .background {
            if glass.active {
                Rectangle().fill(.regularMaterial)
                    .overlay(T.cardFill.opacity(scheme == .dark ? 0.44 : 0.66))
            } else { T.cardFill }
        }
        .onAppear {
            monitor.start(menuPanel:true)
            if let ledger = usage.ledger, Date().timeIntervalSince(ledger.updated) >= 60 ||
                !Calendar.current.isDateInToday(ledger.updated) { usage.scan() }
        }
        .task {
            initial.disk = await Task.detached(priority:.utility) { DiskSpace.current() }.value
        }
        .task {
            initial.fraction = nil
            guard let ticks = HostTicks.read() else { return }
            do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
            initial.fraction = HostTicks.read()?.utilization(since: ticks)
        }
        .onDisappear { monitor.stop() }
    }
}

@MainActor enum MenuDestination {
    static let changed = Notification.Name("MacLensMenuDestination")
    static var pending: (LensPage, String?)?
}

extension ContentView {
    func applyMenuDestination() {
        guard let (page, group) = MenuDestination.pending else { return }
        MenuDestination.pending = nil
        navigate(page)
        if page == .processes {
            ui.query = ""
            ui.individualProcesses = false
            ui.liveFilter = .all
            ui.selectedRunningID = group
        }
    }
}

private final class MenuReading: ObservableObject {
    @Published var text = "—"
}

private struct MenuStatusLabel: View {
    let icon: String
    let legacyStats: Bool
    @AppStorage("menuIndicator") private var indicator = ""
    @StateObject private var reading = MenuReading()
    @ObservedObject private var quota = QuotaState.shared
    @ObservedObject private var usage = TokenStore.shared

    var body: some View {
        let mode = indicator.isEmpty ? (legacyStats ? "内存与 CPU" : "仅图标") : indicator
        HStack(spacing:4) {
            Image(systemName:icon).accessibilityLabel("MacLens")
            if mode == "今日 Token" {
                Text(MenuBarAction.tokenLabel(hasLedger: usage.ledger != nil, today: usage.today))
            } else if mode == "Codex 额度" {
                TimelineView(.periodic(from:.now,by:60)) { clock in
                    Text(["5 小时","每周"].map { title -> String in
                        guard let window = quota.quota?.windows.first(where:{ $0.title == title }),
                              (window.resetsAt ?? .infinity) > clock.date.timeIntervalSince1970 else { return "—" }
                        return String(format:"%.0f%%",100-window.usedPercent)
                    }.joined(separator:" · "))
                }
            } else if mode != "仅图标" {
                Text(reading.text)
            }
        }.monospacedDigit().task(id:mode) {
            guard ["内存","CPU","内存与 CPU"].contains(mode) else { return }
            var previous: HostTicks?
            while !Task.isCancelled {
                var parts: [String] = []
                if mode != "CPU" {
                    let memory = SystemMonitor.sampleMemory()
                    if memory.sampled { parts.append(String(format:"%.0f%%",100*Double(memory.used)/Double(max(1,memory.total)))) }
                }
                if mode != "内存" {
                    let ticks = HostTicks.read()
                    if let previous, let fraction = ticks?.utilization(since:previous) {
                        parts.append(String(format:"%.0f%%",100*fraction))
                    } else { parts.append("—") }
                    previous = ticks
                }
                let value = parts.isEmpty ? "—" : parts.joined(separator:" · ")
                if reading.text != value { reading.text = value }
                do { try await Task.sleep(for:.seconds(3)) } catch { return }
            }
        }
    }
}
