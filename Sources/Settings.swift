import SwiftUI

extension Notification.Name {
    static let ignoreListsDidChange = Notification.Name("AppLensIgnoreListsDidChange")
}

private final class IgnoreCounts: ObservableObject {
    @Published var orphans = IgnoreStore.ignoredOrphans().count
    @Published var suggestions = IgnoreStore.ignoredSuggestions().count

    func refresh() {
        orphans = IgnoreStore.ignoredOrphans().count
        suggestions = IgnoreStore.ignoredSuggestions().count
    }
}

struct SettingsView: View {
    @AppStorage("treemapLimit") private var limit = 14
    @AppStorage("monitorInterval") private var interval = 2.5
    @AppStorage("suggestionStaleDays") private var staleDays = 90
    @AppStorage("suggestionMinMB") private var suggestionMinMB = 300
    @AppStorage("orphanMinMB") private var orphanMinMB = 20
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = false

    @StateObject private var counts = IgnoreCounts()

    var body: some View {
        Form {
            Section("体积图") {
                Stepper(value: $limit, in: 6...24) {
                    Text("只单独显示占用最大的 \(limit) 个，其余聚合为「其他」")
                        .font(.system(size: 12))
                }
            }

            Section("运行状态与菜单栏") {
                Picker("刷新间隔", selection: $interval) {
                    Text("1 秒").tag(1.0)
                    Text("2.5 秒").tag(2.5)
                    Text("5 秒").tag(5.0)
                }
                .pickerStyle(.segmented)
                Toggle("在顶部菜单栏显示轻量状态图标", isOn: $showMenuBarExtra)
                    .font(.system(size: 12))
            }

            Section("建议清理阈值") {
                Picker("未用天数超过", selection: $staleDays) {
                    Text("30 天").tag(30)
                    Text("60 天").tag(60)
                    Text("90 天").tag(90)
                    Text("180 天").tag(180)
                }
                Picker("最小体积超过", selection: $suggestionMinMB) {
                    Text("100 MB").tag(100)
                    Text("300 MB").tag(300)
                    Text("500 MB").tag(500)
                    Text("1 GB").tag(1024)
                }
            }

            Section("残留扫描") {
                Picker("最小显示体积", selection: $orphanMinMB) {
                    Text("10 MB").tag(10)
                    Text("20 MB").tag(20)
                    Text("50 MB").tag(50)
                    Text("100 MB").tag(100)
                }
            }

            Section("忽略白名单") {
                HStack {
                    Text("已忽略的残留目录：\(counts.orphans) 项")
                        .font(.system(size: 12))
                    Spacer()
                    Button("清空") {
                        IgnoreStore.clearIgnoredOrphans()
                        counts.orphans = 0
                        NotificationCenter.default.post(name: .ignoreListsDidChange, object: nil)
                    }
                    .disabled(counts.orphans == 0)
                }
                HStack {
                    Text("已忽略的清理建议：\(counts.suggestions) 项")
                        .font(.system(size: 12))
                    Spacer()
                    Button("清空") {
                        IgnoreStore.clearIgnoredSuggestions()
                        counts.suggestions = 0
                        NotificationCenter.default.post(name: .ignoreListsDidChange, object: nil)
                    }
                    .disabled(counts.suggestions == 0)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 450, height: 460)
        .onAppear {
            counts.refresh()
        }
    }
}
