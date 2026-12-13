import SwiftUI
import AppKit

@main
struct AppLensApp: App {
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = false
    @StateObject private var menuMonitor = SystemMonitor()

    var body: some Scene {
        WindowGroup("MacLens") {
            ContentView()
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
        }

        Settings {
            SettingsView()
        }

        MenuBarExtra(isInserted: $showMenuBarExtra) {
            MenuBarPanel(monitor: menuMonitor)
                .appAppearance()
        } label: {
            Label("MacLens", systemImage: "gauge.with.dots.needle.33percent")
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MenuBarPanel: View {
    @ObservedObject var usage = TokenStore.shared
    @ObservedObject var monitor: SystemMonitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let disk = DiskSpace.current()
        let loadA = monitor.loadAssessment
        let memA = monitor.memoryAssessment

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("MacLens", systemImage: "gauge.with.dots.needle.33percent")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text(loadA.title)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(loadA.level >= 2 ? T.red : (loadA.level == 1 ? T.amber : T.green))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background((loadA.level >= 2 ? T.red : (loadA.level == 1 ? T.amber : T.green)).opacity(0.14), in: Capsule())
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Macintosh HD")
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(T.text2)
                    Spacer()
                    Text("可用 \(humanSize(disk.available)) / \(humanSize(disk.total))")
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(T.layer3).frame(height: 6)
                        Capsule().fill(disk.usedRatio > 0.88 ? T.red : (disk.usedRatio > 0.75 ? T.amber : T.blue))
                            .frame(width: max(6, g.size.width * CGFloat(min(disk.usedRatio, 1))), height: 6)
                    }
                }
                .frame(height: 6)
            }

            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("内存").font(.system(size: 10)).foregroundStyle(T.text3)
                    Text("\(humanSize(monitor.memUsed)) · \(memA.title)")
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("处理器负载").font(.system(size: 10)).foregroundStyle(T.text3)
                    Text(String(format: "%.1f / %d 核", monitor.load1, monitor.cpuCores))
                        .font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
            }

            if let ledger = usage.ledger {
                Divider()
                Text("今日 Token 用量 · " + usage.today.formatted() + " tokens")
                Text("更新于 " + ledger.updated.formatted()).font(.caption).foregroundStyle(T.text2)
            }
            MenuQuota()
            if !monitor.groups.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Text("当前活跃应用")
                        .font(.system(size: 10.5, weight: .medium)).foregroundStyle(T.text3)
                    ForEach(Array(monitor.groups.prefix(3))) { g in
                        HStack(spacing: 8) {
                            Image(nsImage: IconCache.icon(forPath: g.path))
                                .resizable().frame(width: 16, height: 16)
                            Text(g.name).font(.system(size: 11.5)).lineLimit(1)
                            Spacer()
                            Text(String(format: "%.0f%%", g.cpu))
                                .font(.system(size: 10.5, weight: .medium)).monospacedDigit().foregroundStyle(T.text2)
                            Text(humanSize(g.rss))
                                .font(.system(size: 10.5)).monospacedDigit().foregroundStyle(T.text3)
                                .frame(width: 52, alignment: .trailing)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("打开主窗口") {
                    NSApp.activate(ignoringOtherApps: true)
                    if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
                        win.makeKeyAndOrderFront(nil)
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                Spacer()
                Button("打开废纸篓") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 290)
        .onAppear {
            if usage.ledger != nil { usage.scan() }
            monitor.start()
        }
        .onDisappear {
            monitor.stop()
        }
    }
}
