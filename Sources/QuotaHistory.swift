import SwiftUI
import Charts

struct QuotaSample: Identifiable {
    let id = UUID()
    let date: Date
    let title:String
    let percent:Double
    let reset:Date?
    var series:String { title + String(reset?.timeIntervalSince1970 ?? 0) }
    init(date: Date = Date(), title: String, percent: Double, reset: Date?) {
        self.date = date
        self.title = title
        self.percent = percent
        self.reset = reset
    }
}

struct QuotaHistory:View {
    let samples:[QuotaSample]
    var body:some View {
        DisclosureGroup("本次运行的额度变化 · 按工具采样") {
            VStack(alignment:.leading,spacing:8) {
                Text("仅保留最近 288 个读数，切换账号可能影响变化。重置后重新计算消耗速度。").foregroundStyle(.secondary)
                ForEach(Set(samples.map(\.title)).sorted(),id:\.self) { title in
                    let rows = samples.filter{$0.title == title}
                    HStack {
                        Text(title).bold()
                        Spacer()
                        Text(rate(rows)).foregroundStyle(.secondary)
                    }
                    Chart(rows) { row in
                        LineMark(x:.value("采样",row.date),y:.value("剩余 %",row.percent),series:.value("周期",row.series))
                            .symbol(.circle).foregroundStyle(.indigo)
                    }.chartYScale(domain:0...100).frame(height:88)
                }
            }.padding(.vertical,8)
        }
    }
    private func rate(_ values:[QuotaSample]) -> String {
        guard let last = values.last, let reset = last.reset, reset > Date(),
              let first = values.first(where:{$0.series == last.series}),
              last.date.timeIntervalSince(first.date) >= 300, last.percent <= first.percent else { return "等待同周期采样" }
        return String(format:"平均每小时消耗 %.1f 个百分点",(first.percent-last.percent)*3600/last.date.timeIntervalSince(first.date))
    }
}

struct MenuQuota:View {
    @ObservedObject private var codex = QuotaState.shared
    @ObservedObject private var agy = AntigravityState.shared
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            if let date = codex.updated {
                line("Codex",date,codex.samples)
            }
            if let date = agy.updated {
                line("Antigravity",date,agy.samples)
            }
        }.font(.caption)
    }
    private func line(_ name:String,_ date:Date,_ samples:[QuotaSample]) -> some View {
        let lowest = samples.filter{$0.date >= date && ($0.reset ?? .distantFuture) > Date()}.min{$0.percent < $1.percent}
        return VStack(alignment:.leading) {
            if let lowest {
                Text(name + " · " + lowest.title + String(format:" 剩余 %.1f%%",lowest.percent))
                    .foregroundStyle(lowest.percent <= 10 ? Color.red : .primary)
                Text("采样 " + date.formatted()).foregroundStyle(.secondary)
            }
        }
    }
}

@MainActor final class LocalQuotaSync {
    static let shared = LocalQuotaSync()
    private var timer: Timer?
    private var lastSpikeScan = Date.distantPast

    func start() {
        guard timer == nil else { return }
        AccountSync.shared.onSettingsChanged = { [weak self] in self?.tick() }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func tick() {
        let sync = AccountSync.shared
        if sync.enabled {
            let interval = Double(sync.minutes * 60)
            QuotaState.shared.refreshIfDue(interval: interval)
            AntigravityState.shared.refreshIfDue(interval: interval)
            GrokState.shared.refreshIfDue(interval: interval)
            HarnessAccountState.shared.refreshIfDue(interval: interval)
        }
        let now = Date()
        if UserDefaults.standard.bool(forKey: "usageSpike"),
           now.timeIntervalSince(lastSpikeScan) >= 900 {
            lastSpikeScan = now
            TokenStore.shared.scanForSpikeIfNeeded()
        }
    }
}
