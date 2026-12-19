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

struct QuotaBurnForecast {
    let ratePerHour: Double
    let hoursUntilEmpty: Double
    let willExhaustBeforeReset: Bool

    var durationText: String {
        if hoursUntilEmpty < 1 {
            return "\(max(1, Int(round(hoursUntilEmpty * 60)))) 分钟"
        }
        return String(format: "%.1f 小时", hoursUntilEmpty)
    }

    var summary: String {
        if willExhaustBeforeReset {
            return "每小时 \(String(format: "%.1f", ratePerHour))% · 预计 \(durationText)后耗尽（早于重置）"
        }
        return "每小时消耗 \(String(format: "%.1f", ratePerHour)) 个百分点 · 预计可撑到重置"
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
                    let forecast = QuotaSample.forecast(rows)
                    HStack {
                        Text(title).bold()
                        Spacer()
                        Text(forecast?.summary ?? "等待同周期采样")
                            .foregroundStyle(forecast?.willExhaustBeforeReset == true ? T.amber : .secondary)
                    }
                    Chart(rows) { row in
                        LineMark(x:.value("采样",row.date),y:.value("剩余 %",row.percent),series:.value("周期",row.series))
                            .symbol(.circle).foregroundStyle(.indigo)
                    }.chartYScale(domain:0...100).frame(height:88)
                }
            }.padding(.vertical,8)
        }
    }
}

extension QuotaSample {
    static func forecast(_ values: [QuotaSample], now: Date = Date()) -> QuotaBurnForecast? {
        guard let last = values.last, let reset = last.reset, reset > now,
              (0...1800).contains(now.timeIntervalSince(last.date)),
              (0...100).contains(last.percent),
              let first = values.first(where: { $0.series == last.series }),
              (0...100).contains(first.percent) else { return nil }
        let elapsed = last.date.timeIntervalSince(first.date)
        let consumed = first.percent - last.percent
        guard elapsed >= 300, consumed > 0.05 else { return nil }
        let ratePerHour = consumed * 3600 / elapsed
        guard ratePerHour > 0 else { return nil }
        let hoursUntilEmpty = max(0, last.percent) / ratePerHour
        let hoursUntilReset = reset.timeIntervalSince(now) / 3600
        return QuotaBurnForecast(
            ratePerHour: ratePerHour,
            hoursUntilEmpty: hoursUntilEmpty,
            willExhaustBeforeReset: hoursUntilEmpty < hoursUntilReset
        )
    }

    static func lowest(_ samples:[QuotaSample],now:Date) -> QuotaSample? {
        samples.filter { (0..<20).contains($0.percent) && ($0.reset ?? .distantFuture) > now &&
            ($0.title.hasSuffix("每周") || $0.title.hasSuffix("5 小时")) }
            .min { $0.percent < $1.percent }
    }
}

struct MenuQuota:View {
    @ObservedObject private var codex = QuotaState.shared
    @ObservedObject private var agy = AntigravityState.shared
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let c = latest(codex.samples, codex.updated)
            let a = latest(agy.samples, agy.updated)
            if !c.isEmpty || !a.isEmpty {
                VStack(spacing: 7) {
                    HStack {
                        Text("剩余额度")
                        Spacer()
                        Text("5 小时").frame(width: 56, alignment: .trailing)
                        Text("每周").frame(width: 56, alignment: .trailing)
                    }.font(.caption).foregroundStyle(.secondary)
                    if !c.isEmpty { row("Codex", c, clock.date) }
                    ForEach(orderedGroups(a), id: \.self) { key in
                        let label = key.replacingOccurrences(of: "Claude 与 GPT 共享", with: "Claude/GPT")
                        let samples = a.filter { group($0) == key }
                        row("AG · " + label, samples, clock.date)
                    }
                    if let low = QuotaSample.lowest(c+a,now:clock.date) {
                        let name = c.contains(where:{ $0.id == low.id }) ? "Codex" : group(low).replacingOccurrences(of:"Claude 与 GPT 共享",with:"Claude/GPT")
                        let window = low.title.hasSuffix("每周") ? "每周" : "5 小时"
                        let reset = low.reset.map { $0.formatted(.dateTime.month().day().hour().minute()) + " 重置" } ?? "重置时间未知"
                        Label(name + " " + window + "偏低 · " + reset,systemImage:"exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(low.percent <= 10 ? Color.red : .orange)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    } else if let risk = urgentBurn(codex.samples + agy.samples, now: clock.date) {
                        Label(risk, systemImage: "flame.fill")
                            .font(.caption).foregroundStyle(Color.orange)
                            .frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }
        }
    }

    private func orderedGroups(_ samples: [QuotaSample]) -> [String] {
        let names = Set(samples.map { group($0) })
        return names.sorted { lhs, rhs in
            let left = lhs.hasPrefix("Gemini")
            let right = rhs.hasPrefix("Gemini")
            return left == right ? lhs < rhs : left
        }
    }

    private func urgentBurn(_ all: [QuotaSample], now: Date) -> String? {
        let grouped = Dictionary(grouping: all, by: \.title)
        let risks: [(String, QuotaBurnForecast)] = grouped.compactMap { title, rows in
            guard let f = QuotaSample.forecast(rows, now: now), f.willExhaustBeforeReset else { return nil }
            return (title, f)
        }.sorted { $0.1.hoursUntilEmpty < $1.1.hoursUntilEmpty }
        guard let top = risks.first else { return nil }
        let label = top.0.replacingOccurrences(of: "Claude 与 GPT 共享", with: "Claude/GPT")
        return "\(label) 按当前流速约 \(top.1.durationText)后耗尽"
    }

    private func group(_ sample: QuotaSample) -> String {
        sample.title.components(separatedBy: " · ").first ?? sample.title
    }

    private func latest(_ samples: [QuotaSample], _ date: Date?) -> [QuotaSample] {
        guard let date else { return [] }
        return samples.filter { $0.date >= date && (0...100).contains($0.percent) }
    }

    private func row(_ name: String, _ samples: [QuotaSample], _ now: Date) -> some View {
        HStack {
            (name == "Codex" ? AccountIdentity.codex : .antigravity).icon(size:16)
            Text(name.replacingOccurrences(of:"AG · ",with:"")).lineLimit(1).help(name)
            Spacer()
            ForEach(["5 小时", "每周"], id: \.self) { label in
                let sample = samples.last { $0.title.hasSuffix(label) }
                let value = sample?.percent ?? 0
                let valid = sample != nil && (sample?.reset ?? .distantFuture) > now
                Text(valid ? value.formatted(.number.precision(.fractionLength(0...1))) + "%" : "—")
                    .fontWeight(.semibold).monospacedDigit()
                    .foregroundStyle(!valid ? Color.secondary : value <= 10 ? .red : value <= 30 ? .orange : .green)
                    .frame(width: 56, alignment: .trailing)
                    .help(sample.map { $0.title + " · " + ($0.reset.map { "重置 " + $0.formatted() } ?? "未提供重置时间") } ?? "暂无数据")
            }
        }.font(.system(size: 12))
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
