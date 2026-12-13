import SwiftUI

struct HarnessAccount: Decodable {
    struct Wallet: Decodable {
        let currency, balance: String
        private var parsedAmount: Decimal? {
            guard ["CNY","USD"].contains(currency),
                  balance.range(of:#"^-?[0-9]+(\.[0-9]+)?([eE][+-]?[0-9]+)?$"#,options:.regularExpression) != nil else { return nil }
            return Decimal(string:balance,locale:Locale(identifier:"en_US_POSIX"))
        }
        var display: String {
            guard let amount = parsedAmount else { return "金额不可用" }
            return currency + " " + amount.formatted(.number.precision(.fractionLength(2)))
        }
        var exactDisplay: String {
            guard let amount = parsedAmount else { return "金额不可用" }
            return currency + " " + amount.formatted(.number.precision(.fractionLength(2...8)))
        }
    }
    let name: String?
    let profileReady: Bool
    let signedOut: Bool
    let normal, bonus: [Wallet]?

    // One isolated Harness profile per request. Only Harness handles authentication.
    private static let files = [
        "package.json": #"{"name":"dsh-profile-applens","private":true,"type":"module","dsh":{"profile":{"bundles":[]}}}"#,
        "cordis.yml": "[]",
        "cordis.patch.yml": """
        - insert:
            - id: credentials
              name: '@deepseek-ai/dsh-credentials-local'
            - id: authorization
              name: '@deepseek-ai/dsh-authorization'
            - id: deepseek-account
              name: '@deepseek-ai/dsh-deepseek-account'
            - id: applens
              name: './report.mjs'
              inject: [deepseekAccount]
        """,
        "report.mjs": """
        export default function apply(ctx) {
          const account = ctx.get('deepseekAccount')
          const client = {version:'1.0.0',locale:'zh-CN',timezoneOffsetSeconds:-new Date().getTimezoneOffset()*60}
          const wallets = xs => xs?.slice(0,8).map(({currency,balance}) => ({currency,balance}))
          async function report() {
            const [profile,balance] = await Promise.allSettled([account.getProfile(client),account.getBalance(client)])
            const p = profile.value, b = balance.value
            const result = {
              name:p?.status === 'ready' ? p.value.name?.slice(0,64) : null,
              profileReady:p?.status === 'ready', signedOut:p === null && b === null,
              normal:b?.status === 'ready' ? wallets(b.value) : null,
              bonus:b?.status === 'ready' ? wallets(b.bonusWallets) : null
            }
            process.stdout.write('APPLENS_ACCOUNT ' + JSON.stringify(result) + '\\n', () => process.exit(0))
          }
          report().catch(() => process.exit(1))
        }
        """
    ]

    static func decode(_ data:Data) throws -> Self {
        let prefix = "APPLENS_ACCOUNT "
        guard let line = String(decoding:data,as:UTF8.self).split(separator:"\n").last(where: { $0.hasPrefix(prefix) }),
              let account = try? JSONDecoder().decode(Self.self,from:Data(line.dropFirst(prefix.count).utf8)) else {
            throw VendorAccount.Issue(reason:"无法读取 Harness 账号，请检查客户端版本。")
        }
        if account.signedOut { throw VendorAccount.Issue(reason:"请在 DeepSeek Harness 登录后重新接入。") }
        guard account.profileReady || account.normal != nil || account.bonus != nil else {
            throw VendorAccount.Issue(reason:"账号和余额查询失败，请检查 Harness 登录状态和网络。")
        }
        return account
    }

    static let app = URL(fileURLWithPath:"/Applications/DeepSeek Harness.app")
    static func read() async throws -> Self {
        let fm = FileManager.default
        let cli = app.appendingPathComponent("Contents/Resources/runtime/cli/bin/dsh")
        guard fm.isExecutableFile(atPath:cli.path) else {
            throw VendorAccount.Issue(reason:"未找到 DeepSeek Harness 桌面版内置的 dsh。")
        }
        let home = UsageTool.harness.roots(home:fm.homeDirectoryForCurrentUser)[0].deletingLastPathComponent()
        let profiles = home.appendingPathComponent("profiles",isDirectory:true)
        guard fm.fileExists(atPath:profiles.path) else {
            throw VendorAccount.Issue(reason:"请先打开 DeepSeek Harness 并登录。")
        }
        let dir = profiles.appendingPathComponent("applens-" + UUID().uuidString.lowercased(),isDirectory:true)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:dir) }
        for (file,content) in files {
            try Data(content.utf8).write(to:dir.appendingPathComponent(file),options:.withoutOverwriting)
        }
        let process = Process(), output = Pipe()
        process.executableURL = cli
        process.currentDirectoryURL = dir
        process.arguments = ["--profile",dir.lastPathComponent]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = output
        try Task.checkCancellation()
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        for _ in 0..<400 where process.isRunning { try await Task.sleep(for:.milliseconds(100)) }
        guard !process.isRunning else { throw VendorAccount.Issue(reason:"Harness 查询超时，请稍后刷新。") }
        return try decode(output.fileHandleForReading.readDataToEndOfFile())
    }
}

@MainActor
final class HarnessAccountState: ObservableObject {
    static let shared = HarnessAccountState()
    @Published var report: HarnessAccount?
    @Published var updated: Date?
    @Published var error = ""
    @Published var job: Task<Void,Never>?
    private var attempted = Date.distantPast
    @Published var enabled = UserDefaults.standard.bool(forKey:"harnessAccountEnabled") {
        didSet { UserDefaults.standard.set(enabled,forKey:"harnessAccountEnabled") }
    }
    func disconnect() {
        job?.cancel()
        enabled = false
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
                let account = try await HarnessAccount.read()
                try Task.checkCancellation()
                report = account
                updated = Date()
                if !enabled { enabled = true }
            } catch {
                guard !Task.isCancelled else { return }
                self.error = (error as? VendorAccount.Issue)?.reason ?? "读取失败，请检查 Harness 配置目录权限。"
            }
        }
    }
}

struct HarnessAccountView: View {
    @ObservedObject private var state = HarnessAccountState.shared
    var overview = false

    var body: some View {
        if !overview || state.enabled {
            VStack(alignment:.leading,spacing:6) {
                HStack {
                    if overview {
                        Circle().fill(Color.teal).frame(width:7,height:7)
                        Text("DeepSeek Harness").fontWeight(.semibold)
                        if let name = state.report?.name { Text(name).lineLimit(1).truncationMode(.middle) }
                    } else {
                        AccountIdentity.deepseek.heading("DeepSeek Harness",detail:state.report?.name)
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
                        .help("刷新 DeepSeek 余额")
                    } else {
                        Button(state.enabled ? "刷新余额" : "接入本机 DeepSeek") { state.refresh() }
                        if state.enabled { Button("断开") { state.disconnect() } }
                    }
                }
                if let report = state.report {
                    if let normal = report.normal, let bonus = report.bonus {
                        Text("充值余额 " + normal.map(\.display).joined(separator:" / ").orDash +
                             "   ·   赠金 " + bonus.map(\.display).joined(separator:" / ").orDash)
                            .monospacedDigit()
                            .help("精确余额：" + normal.map(\.exactDisplay).joined(separator:" / ").orDash +
                                  " · 赠金：" + bonus.map(\.exactDisplay).joined(separator:" / ").orDash)
                    } else { Text("本次未取得余额").foregroundStyle(T.amber) }
                    if !report.profileReady { Text("本次未取得账号资料").foregroundStyle(T.amber) }
                    if let date = state.updated { Text("更新于 " + date.formatted()).font(.caption).foregroundStyle(T.text2) }
                }
                if !state.error.isEmpty { Text(state.error).foregroundStyle(T.amber) }
                if !overview {
                    Text("通过 Harness 内置账号服务查询昵称、充值余额和赠金。断开不会退出 Harness。")
                        .font(.caption).foregroundStyle(T.text2)
                }
            }
            .preference(key:LocalAccountLabels.self,value:[.deepseek:state.report?.name ?? (state.enabled ? "未提供昵称" : "未接入")])
        }
    }
}

private extension String {
    var orDash: String { isEmpty ? "—" : self }
}
