import SwiftUI

struct AntigravityQuota: Decodable {
    struct Bucket: Decodable {
        let name, window: String
        let remaining_fraction: Double?
        let reset_time: String?
        var label: String {
            switch window {
            case "5h": return "5 小时"
            case "weekly": return "每周"
            default: return name
            }
        }
        var fraction: Double? {
            guard let value = remaining_fraction, (0...1).contains(value) else { return nil }
            return value
        }
        var reset: Date? {
            guard let value = reset_time else { return nil }
            let format = ISO8601DateFormatter()
            if let date = format.date(from:value) { return date }
            format.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            return format.date(from:value)
        }
    }
    struct Group: Decodable {
        let name: String
        let buckets: [Bucket]
        var title: String {
            switch name.lowercased() {
            case "gemini models": return "Gemini"
            case "claude and gpt models": return "Claude 与 GPT 共享"
            default: return name
            }
        }
    }
    let groups: [Group]
    private struct Reply: Decodable {
        struct Command: Decodable { let name: String; let data: AntigravityQuota }
        let status: String
        let command: Command
    }
    static func parse(_ data:Data) throws -> Self {
        guard let reply = try? JSONDecoder().decode(Reply.self,from:data),
              reply.status.uppercased() == "SUCCESS", reply.command.name == "usage",
              reply.command.data.groups.contains(where:{ !$0.buckets.isEmpty }) else {
            throw VendorAccount.Issue(reason:"没有可用的额度数据，请检查 agy 版本及登录状态。")
        }
        return reply.command.data
    }
    static func read() async throws -> Self {
        let paths = [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin/agy","/opt/homebrew/bin/agy","/usr/local/bin/agy"]
        guard let path = paths.first(where:FileManager.default.isExecutableFile(atPath:)) else {
            throw VendorAccount.Issue(reason:"请安装并登录 Antigravity CLI（agy）。本机用量统计无需 CLI。")
        }
        let p = Process(), output = Pipe()
        p.executableURL = URL(fileURLWithPath:path)
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.arguments = ["usage","--json"]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = output
        p.standardError = FileHandle.nullDevice
        try p.run()
        let deadline = Task {
            try await Task.sleep(for:.seconds(50))
            if p.isRunning { p.terminate() }
        }
        defer {
            deadline.cancel()
            if p.isRunning { p.terminate() }
        }
        return try await withTaskCancellationHandler {
            var data = Data()
            for try await byte in output.fileHandleForReading.bytes {
                try Task.checkCancellation()
                guard data.count < 1048576 else { throw VendorAccount.Issue(reason:"agy 返回的数据过大。") }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard !data.isEmpty else { throw VendorAccount.Issue(reason:"未取得额度，请检查网络及 agy 登录状态后重试。") }
            return try parse(data)
        } onCancel: {
            if p.isRunning { p.terminate() }
        }
    }
}

@MainActor final class AntigravityState: ObservableObject {
    static let shared = AntigravityState()
    @Published var report: AntigravityQuota?
    @Published var samples = [QuotaSample]()
    @Published var updated: Date?
    @Published var error = ""
    @Published var job: Task<Void,Never>?
    private var attempted = Date.distantPast
    @Published var enabled = UserDefaults.standard.bool(forKey:"agyEnabled") {
        didSet { UserDefaults.standard.set(enabled,forKey:"agyEnabled") }
    }
    func disconnect() {
        job?.cancel()
        enabled = false
        samples = []
        report = nil
        updated = nil
        attempted = .distantPast
        error = ""
    }
    func refreshIfDue(interval: TimeInterval) {
        guard enabled, job == nil, Date().timeIntervalSince(attempted) >= interval else { return }
        refresh()
    }
    func refresh() {
        guard job == nil else { return }
        attempted = Date()
        error = ""
        job = Task {
            defer { job = nil }
            do {
                let quota = try await AntigravityQuota.read()
                try Task.checkCancellation()
                let now = Date()
                report = quota
                updated = now
                let points = quota.groups.flatMap { group in
                    group.buckets.compactMap { b in b.fraction.map { QuotaSample(date:now, title:group.title + " · " + b.label, percent:$0*100, reset:b.reset) } }
                }
                samples = Array((samples + points).suffix(288))
                if !enabled { enabled = true }
            } catch {
                if !Task.isCancelled { self.error = (error as? VendorAccount.Issue)?.reason ?? "启动 agy 失败，请检查 CLI。" }
            }
        }
    }
}

struct AntigravityQuotaView: View {
    @ObservedObject private var state = AntigravityState.shared
    @ObservedObject private var sync = AccountSync.shared
    var overview = false
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                if overview {
                    Text("Antigravity").fontWeight(.semibold)
                } else {
                    AccountIdentity.antigravity.heading("Antigravity")
                }
                Spacer()
                if state.job != nil {
                    ProgressView().controlSize(.small)
                    if !overview { Button("取消") { state.job?.cancel() } }
                } else if overview {
                    Button { state.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(T.text2)
                    }
                    .buttonStyle(.borderless)
                    .help("刷新 Antigravity 额度")
                } else {
                    Button(state.enabled ? "刷新额度" : "接入本机 Antigravity") { state.refresh() }
                    if state.enabled { Button("断开") { state.disconnect() } }
                }
            }
            if let report = state.report {
                TimelineView(.periodic(from:.now,by:60)) { clock in
                    VStack(alignment:.leading,spacing:6) {
                        ForEach(Array(report.groups.enumerated()),id:\.offset) { _, group in
                            Text(group.title).font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(Array(group.buckets.sorted { $0.window == "5h" && $1.window != "5h" }.enumerated()),id:\.offset) { _, bucket in
                                RemainingQuota(title:bucket.label, fraction:bucket.fraction, reset:bucket.reset, now:clock.date, overview:overview)
                            }
                        }
                    }
                }
            }
            if let date = state.updated { Text("更新于 " + date.formatted()).font(.caption).foregroundStyle(T.text2) }
            if !state.error.isEmpty { Text(state.error).foregroundStyle(T.amber) }
            if !overview {
                if !state.samples.isEmpty { QuotaHistory(samples:state.samples) }
                Text("通过 agy usage 查询 CLI 当前账号的额度。桌面版与 CLI 的本机用量合并统计，不按账号拆分。")
                    .font(.caption).foregroundStyle(T.text2)
            }
        }
        .preference(key:LocalAccountLabels.self,value:[.antigravity:!state.error.isEmpty ? "同步失败" : state.report != nil ? "已连接 · CLI 额度" : state.enabled ? "等待同步" : "未接入"])
    }
}
