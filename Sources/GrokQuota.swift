import SwiftUI

struct GrokQuota {
    let plan: String?
    let used: Double?
    let reset: Date?
    let weekly: Bool
    let prepaidUSD: Decimal?
    let updated = Date()

    // Grok CLI uses USD cents. Missing and zero balances have different meanings.
    private static func amount(_ value: Any?) -> Decimal? {
        let raw: String
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            raw = n.stringValue
        } else if let s = value as? String { raw = s }
        else { return nil }
        guard let cents = Int64(raw) else { return nil }
        return Decimal(cents) / 100
    }

    // Grok Build ACP _x.ai/billing. Only accept explicit usage or a complete legacy ratio.
    static func parse(_ result: [String:Any]) throws -> Self {
        func number(_ value: Any?) -> Double? {
            guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
            return n.doubleValue
        }
        func date(_ value: Any?) -> Date? {
            guard let raw = value as? String else { return nil }
            let fmt = ISO8601DateFormatter()
            fmt.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
            return fmt.date(from:raw) ?? ISO8601DateFormatter().date(from:raw)
        }
        let config = result["config"] as? [String:Any]
        let period = config?["currentPeriod"] as? [String:Any]
        let cycle = config ?? result["billingCycle"] as? [String:Any]
        let end = date(period?["end"])
        let reset = end ?? date(cycle?["billingPeriodEnd"])
        let start = end == nil ? date(cycle?["billingPeriodStart"]) : date(period?["start"])
        var weekly = false
        if let start, let reset, start <= Date() {
            weekly = abs(reset.timeIntervalSince(start) - 604800) < 3601
        }
        var percent = number(config?["creditUsagePercent"])
        if config == nil, let usage = result["usage"] as? [String:Any],
           let used = number((usage["totalUsed"] as? [String:Any])?["val"]),
           let limit = number((result["monthlyLimit"] as? [String:Any])?["val"]), limit > 0 {
            percent = used / limit * 100
        }
        if let p = percent, !(0...100).contains(p) { percent = nil }
        let plan = result["subscription_tier"] as? String
        let balance = amount((config?["prepaidBalance"] as? [String:Any])?["val"])
        guard percent != nil || plan?.isEmpty == false || balance != nil else {
            throw VendorAccount.Issue(reason:"Grok 未返回可用的个人套餐或额度，请在官网核对。")
        }
        return Self(plan:plan,used:percent,reset:reset,weekly:weekly,prepaidUSD:balance)
    }

    static func authenticationError(_ error:[String:Any]) -> Bool {
        // Some builds put the reason in error.data. Never log the raw response.
        let details = String(describing:error).lowercased()
        return ["authentication required","unauthorized","credentials","not logged in","grok login","invalid token","expired token"].contains { details.contains($0) }
    }

    static func read(login:Bool) async throws -> Self {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = [home + "/.grok/bin/grok", home + "/.local/bin/grok", "/opt/homebrew/bin/grok", "/usr/local/bin/grok"]
        guard let path = paths.first(where:FileManager.default.isExecutableFile(atPath:)) else {
            throw VendorAccount.Issue(reason:"未找到 Grok CLI，请先安装 Grok Build。")
        }
        func command(_ args:[String]) -> Process {
            let p = Process()
            p.executableURL = URL(fileURLWithPath:path)
            p.currentDirectoryURL = FileManager.default.temporaryDirectory
            p.arguments = args
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            return p
        }
        if login {
            let auth = command(["login","--oauth"])
            try auth.run()
            defer { if auth.isRunning { auth.terminate() } }
            for _ in 0..<600 where auth.isRunning { try await Task.sleep(for:.milliseconds(500)) }
            guard !auth.isRunning, auth.terminationStatus == 0 else {
                throw VendorAccount.Issue(reason:"登录未完成，可在终端执行 grok login --oauth 后重新接入。")
            }
        }
        try Task.checkCancellation()
        let p = command(["agent","stdio"]), input = Pipe(), output = Pipe()
        p.standardInput = input
        p.standardOutput = output
        try p.run()
        let timeout = Task {
            try await Task.sleep(for:.seconds(20))
            if p.isRunning { p.terminate() }
        }
        defer {
            timeout.cancel()
            try? input.fileHandleForWriting.close()
            if p.isRunning { p.terminate() }
        }
        func send(_ request:String) throws {
            try input.fileHandleForWriting.write(contentsOf:Data((request+"\n").utf8))
        }
        try send(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"1","clientCapabilities":{"fs":{"readTextFile":false,"writeTextFile":false},"terminal":false}}}"#)
        var expected = 1
        for try await line in output.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            guard let reply = try? JSONSerialization.jsonObject(with:Data(line.utf8)) as? [String:Any],
                  reply["method"] == nil, reply["id"] as? Int == expected else { continue }
            if let error = reply["error"] as? [String:Any] {
                if error["code"] as? Int == -32601 { throw VendorAccount.Issue(reason:"当前 Grok CLI 不支持账单查询，请更新后重试。") }
                if authenticationError(error) {
                    throw VendorAccount.Issue(reason:"Grok CLI 认证失败，请通过浏览器登录后重试。")
                }
                break
            }
            guard let result = reply["result"] as? [String:Any] else { break }
            if expected == 2 { return try parse(result) }
            expected = 2
            try send(#"{"jsonrpc":"2.0","id":2,"method":"_x.ai/billing","params":{}}"#)
        }
        throw VendorAccount.Issue(reason:"Grok 查询失败，请检查网络和 CLI 登录状态。")
    }
}

@MainActor final class GrokState: ObservableObject {
    static let shared = GrokState()
    @Published var loggingIn = false
    @Published var report: GrokQuota?
    @Published var error = ""
    @Published var job: Task<Void,Never>?
    private var attempted = Date.distantPast
    @Published var enabled = UserDefaults.standard.bool(forKey:"grokQuotaEnabled") {
        didSet { UserDefaults.standard.set(enabled,forKey:"grokQuotaEnabled") }
    }
    func disconnect() {
        job?.cancel()
        enabled = false
        report = nil
        attempted = .distantPast
        error = ""
    }
    func refreshIfDue(interval: TimeInterval) {
        guard enabled, job == nil, Date().timeIntervalSince(attempted) >= interval else { return }
        refresh(false)
    }
    func refresh(_ login:Bool) {
        guard job == nil else { return }
        attempted = Date()
        error = ""
        loggingIn = login
        if login { report = nil }
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let result = try await GrokQuota.read(login:login)
                try Task.checkCancellation()
                report = result
                if !enabled { enabled = true }
            } catch {
                if !Task.isCancelled {
                    self.error = (error as? VendorAccount.Issue)?.reason ?? "无法查询 Grok CLI。"
                }
            }
        }
    }
}

struct GrokQuotaView: View {
    @ObservedObject private var state = GrokState.shared
    var overview = false
    var body: some View {
        if !overview || state.enabled {
            content
        }
    }
    private var content: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                if overview {
                    Circle().fill(Color.indigo).frame(width:7,height:7)
                    Text("Grok Build").fontWeight(.semibold)
                } else {
                    AccountIdentity.grok.heading("Grok Build")
                }
                Link("官网 ↗",destination:URL(string:"https://grok.com/dashboard")!)
                Spacer()
                if state.job != nil {
                    if !overview { Text(state.loggingIn ? "等待浏览器授权…" : "查询中…").font(.caption) }
                    ProgressView().controlSize(.small)
                    if !overview { Button("取消") { state.job?.cancel() } }
                } else if overview {
                    Button { state.refresh(false) } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(T.text2)
                    }
                    .buttonStyle(.borderless)
                    .help("刷新 Grok 额度")
                } else {
                    Button("浏览器登录") { state.refresh(true) }
                    Button(state.enabled ? "刷新 Grok" : "接入本机 Grok") { state.refresh(false) }
                    if state.enabled { Button("断开") { state.disconnect() } }
                }
            }
            if let q = state.report {
                HStack {
                    Text(q.plan ?? "Grok")
                    if let balance = q.prepaidUSD {
                        Text("预付余额 " + balance.formatted(.currency(code:"USD").precision(.fractionLength(2))))
                            .monospacedDigit()
                    }
                    Spacer()
                    Text("更新于 " + q.updated.formatted(date:.omitted,time:.shortened)).foregroundStyle(T.text2)
                }
                HStack {
                    if let reset = q.reset, reset <= Date() {
                        Text("账期已结束，请刷新")
                    } else {
                        if let used = q.used {
                            Text((q.weekly ? "本周" : "本周期") + "剩余 " + (100-used).formatted() + "%")
                        } else {
                            Text("CLI 未提供用量百分比").foregroundStyle(T.text2)
                        }
                        if let end = q.reset {
                            Text((q.weekly ? "本周额度周期截至 " : "本期截至 ") + end.formatted())
                        }
                    }
                }.font(.caption)
            }
            if !state.error.isEmpty { Text(state.error).foregroundStyle(T.amber) }
            if !overview {
                Text("支持 ~/.grok/bin/grok（桌面版内置）及常见 CLI 路径。浏览器登录会更新当前账号；桌面版订阅剩余额度可在此同步。逐轮 Token 统计来自 Grok CLI 会话日志和桌面版 daemon.log。").font(.caption).foregroundStyle(T.text2)
            }
        }
        .preference(key:LocalAccountLabels.self,value:[.grok:!state.error.isEmpty ? "同步失败" : state.report != nil ? "已连接 · CLI 余额" : state.enabled ? "等待同步" : "未接入"])
    }
}
