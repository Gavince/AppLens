import SwiftUI

struct CodexQuota: Decodable {
    struct Window: Decodable {
        let usedPercent: Double
        let windowDurationMins: Int?
        let resetsAt: TimeInterval?
        var title: String {
            switch windowDurationMins {
            case 10080: return "每周"
            case 300: return "5 小时"
            case let n?: return "\(n) 分钟"
            default: return "额度"
            }
        }
    }
    let primary, secondary: Window?
    let planType: String?
    var accountLabel: String?
    struct Account: Decodable {
        let type: String
        let email, planType: String?
        var label: String {
            let name = type == "apiKey" ? "API Key" : "ChatGPT"
            guard let email, let split = email.firstIndex(of:"@"), split != email.startIndex else { return name }
            return String(email.prefix(1)) + "***" + String(email[split...])
        }
    }
    var windows: [Window] {
        [primary,secondary].compactMap { $0 }.filter { (0...100).contains($0.usedPercent) }
    }
    struct Reply: Decodable {
        struct Result: Decodable { let rateLimits: CodexQuota?; let account: Account? }
        struct RPCError: Decodable { let code: Int?; let message: String? }
        let id: Int
        let result: Result?
        let error: RPCError?
    }

    static var executable: URL? {
        #if arch(arm64)
        let arch = "arm64", target = "aarch64"
        #else
        let arch = "x64", target = "x86_64"
        #endif
        let paths = ["/Applications/Codex.app/Contents/Resources/codex"] + ["/opt/homebrew","/usr/local"].flatMap { root in
            [root + "/lib/node_modules/@openai/codex/node_modules/@openai/codex-darwin-\(arch)/vendor/\(target)-apple-darwin/bin/codex", root + "/bin/codex"]
        }
        return paths.first(where:FileManager.default.isExecutableFile(atPath:)).map { URL(fileURLWithPath:$0) }
    }

    static func read(login: Bool) async throws -> CodexQuota {
        guard let url = executable else { throw VendorAccount.Issue(reason:"未找到 Codex CLI，请安装后重试。") }
        if login {
            let auth = Process()
            auth.executableURL = url
            auth.arguments = ["login"]
            auth.standardInput = FileHandle.nullDevice
            auth.standardOutput = FileHandle.nullDevice
            auth.standardError = FileHandle.nullDevice
            try auth.run()
            defer { if auth.isRunning { auth.terminate() } }
            for _ in 0..<600 where auth.isRunning { try await Task.sleep(for:.milliseconds(500)) }
            guard !auth.isRunning, auth.terminationStatus == 0 else {
                throw VendorAccount.Issue(reason:"登录未完成，请在终端执行 codex login 后刷新。")
            }
        }
        try Task.checkCancellation()
        let server = Process(), input = Pipe(), output = Pipe()
        server.executableURL = url
        server.arguments = ["app-server"]
        server.standardInput = input
        server.standardOutput = output
        server.standardError = FileHandle.nullDevice
        try server.run()
        let timeout = Task {
            try await Task.sleep(for:.seconds(25))
            if server.isRunning { server.terminate() }
        }
        defer {
            timeout.cancel()
            try? input.fileHandleForWriting.close()
            if server.isRunning { server.terminate() }
        }
        func send(_ line:String) throws {
            try input.fileHandleForWriting.write(contentsOf:Data((line + "\n").utf8))
        }
        try send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"applens","title":"AppLens","version":"1.0"}}}"#)
        var current: Account?
        for try await line in output.fileHandleForReading.bytes.lines {
            try Task.checkCancellation()
            guard let reply = try? JSONDecoder().decode(Reply.self,from:Data(line.utf8)) else { continue }
            if reply.id == 1 {
                try send(#"{"method":"initialized"}"#)
                try send(#"{"id":3,"method":"account/read","params":{"refreshToken":true}}"#)
            } else if reply.id == 3 {
                if let err = reply.error {
                    let msg = err.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    throw VendorAccount.Issue(reason: msg.isEmpty ? "Codex 无法读取账号，请检查登录状态或更新 CLI。" : "Codex 账号读取失败：\(msg)")
                }
                guard let result = reply.result else { throw VendorAccount.Issue(reason:"Codex 无法读取账号，请更新 CLI。") }
                guard let account = result.account else { throw VendorAccount.Issue(reason:"Codex CLI 尚未登录，请使用浏览器登录。") }
                current = account
                if account.type == "apiKey" {
                    return CodexQuota(primary:nil,secondary:nil,planType:nil,accountLabel:account.label)
                }
                try send(#"{"id":2,"method":"account/rateLimits/read","params":null}"#)
            } else if reply.id == 2 {
                if let err = reply.error {
                    let msg = err.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    throw VendorAccount.Issue(reason: msg.isEmpty ? "Codex 额度查询失败，请检查网络或重新登录。" : "Codex 额度查询失败：\(msg)")
                }
                if let current {
                    guard let q = reply.result?.rateLimits, !q.windows.isEmpty else {
                        throw VendorAccount.Issue(reason:"暂未取得 Codex 订阅额度（已保留上次有效读数），请检查网络或稍后重试。")
                    }
                    return CodexQuota(primary:q.primary,secondary:q.secondary,planType:q.planType ?? current.planType,accountLabel:current.label)
                }
                break
            }
        }
        throw VendorAccount.Issue(reason:"未获得额度，请检查 ChatGPT 登录状态、套餐或网络。")
    }
}

struct CodexQuotaView: View {
    @ObservedObject private var sync = AccountSync.shared
    @ObservedObject private var state = QuotaState.shared
    var managing = false
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                if !managing {
                    Text("Codex · " + (state.quota?.planType ?? "ChatGPT")).font(.headline)
                } else {
                    AccountIdentity.codex.heading("Codex · " + (state.quota?.planType ?? "ChatGPT"), detail:state.quota?.accountLabel)
                }
                Spacer()
                if state.job != nil {
                    ProgressView().controlSize(.small)
                    if managing { Button("取消") { state.job?.cancel() } }
                } else if managing {
                    Button("浏览器登录") { state.refresh(login:true) }.help("通过 codex login 登录，会更新本机 Codex CLI 的账户")
                    Button(state.enabled ? "刷新账号" : "接入已登录账号") { state.refresh() }
                    if state.enabled { Button("停止同步") { state.disconnect() } }
                } else {
                    Button { state.refresh() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(T.text2)
                    }
                    .buttonStyle(.borderless)
                    .help("刷新 Codex 额度")
                }
            }
            if let quota = state.quota, let updated = state.updated {
                if quota.windows.isEmpty { Text("已识别账号，未取得订阅额度。").foregroundStyle(T.amber) }
                TimelineView(.periodic(from:.now,by:30)) { clock in
                    ForEach(Array(quota.windows.enumerated()),id:\.offset) { _, w in
                        RemainingQuota(title:w.title, fraction:(100-w.usedPercent)/100,
                                       reset:w.resetsAt.map { Date(timeIntervalSince1970:$0) }, now:clock.date, overview:!managing)
                    }
                }
                if managing && !state.samples.isEmpty { QuotaHistory(samples:state.samples) }
                Text("更新于 " + updated.formatted() + (sync.enabled ? " · 每 \(sync.minutes) 分钟后台刷新" : " · 手动刷新")).foregroundStyle(T.text2)
            } else if managing {
                Text("使用本机 Codex CLI 查询订阅额度。浏览器登录会更新 CLI 账户。").foregroundStyle(T.text2)
            }
            if !state.issue.isEmpty { Text(state.issue).foregroundStyle(T.amber) }
        }.font(.caption)
        .preference(key:LocalAccountLabels.self,value:[.codex:state.quota?.accountLabel ?? (state.enabled ? "等待账号信息" : "未接入")])
    }
}

@MainActor final class QuotaState: ObservableObject {
    static let shared = QuotaState()
    @Published var quota: CodexQuota?
    @Published var samples = [QuotaSample]()
    @Published var updated: Date?
    @Published var issue = ""
    @Published var job: Task<Void,Never>?
    @Published var low = false
    private var attempted = Date.distantPast
    @Published var enabled = UserDefaults.standard.bool(forKey:"codexQuotaEnabled") {
        didSet { UserDefaults.standard.set(enabled,forKey:"codexQuotaEnabled") }
    }
    func disconnect() {
        job?.cancel()
        enabled = false
        samples = []
        quota = nil
        updated = nil
        attempted = .distantPast
        issue = ""
        low = false
    }
    func refreshIfDue(interval: TimeInterval) {
        guard enabled, job == nil, Date().timeIntervalSince(attempted) >= interval else { return }
        refresh()
    }
    func refresh(login:Bool = false) {
        guard job == nil else { return }
        attempted = Date()
        issue = ""
        if login { samples = []; quota = nil; updated = nil; low = false }
        job = Task { @MainActor in
            defer { job = nil }
            do {
                let value = try await CodexQuota.read(login:login)
                try Task.checkCancellation()
                let now = Date()
                if quota?.accountLabel != value.accountLabel { samples = [] }
                quota = value
                updated = now
                samples = Array((samples + value.windows.map {
                    QuotaSample(date:now, title:$0.title, percent:100-$0.usedPercent, reset:$0.resetsAt.map(Date.init(timeIntervalSince1970:)))
                }).suffix(288))
                if !enabled { enabled = true }
                let nowLow = value.windows.contains { $0.usedPercent >= 90 && ($0.resetsAt ?? .infinity) > now.timeIntervalSince1970 }
                if AccountSync.shared.alerts && nowLow && !low {
                    SystemNotifier.notify(title:"MacLens · Codex",body:"订阅额度剩余不超过 10%。")
                }
                low = nowLow
            } catch {
                if !Task.isCancelled {
                    issue = (error as? VendorAccount.Issue)?.reason ?? "查询失败，请检查 Codex CLI 和网络。"
                }
            }
        }
    }
}
