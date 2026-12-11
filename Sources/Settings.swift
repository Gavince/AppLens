import SwiftUI

struct SettingsView: View {
    @AppStorage("treemapLimit") private var limit = 14
    @AppStorage("monitorInterval") private var interval = 2.5

    var body: some View {
        Form {
            Section("体积图") {
                Stepper(value: $limit, in: 6...24) {
                    Text("只单独显示占用最大的 \(limit) 个，其余聚合为「其他」")
                        .font(.system(size: 12))
                }
            }
            Section("运行状态") {
                Picker("刷新间隔", selection: $interval) {
                    Text("1 秒").tag(1.0)
                    Text("2.5 秒").tag(2.5)
                    Text("5 秒").tag(5.0)
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 260)
    }
}
