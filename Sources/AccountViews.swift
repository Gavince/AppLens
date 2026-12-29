import SwiftUI

struct AccountSummary: View {
    @ObservedObject var sync = AccountSync.shared
    let manage: () -> Void
    var body: some View {
        if !sync.accounts.isEmpty {
            VStack(alignment:.leading,spacing:8) {
                HStack {
                    Text("已绑定账户").font(.headline)
                    Spacer()
                    Text(sync.enabled ? "每 \(sync.minutes) 分钟同步" : "手动同步").foregroundStyle(T.text2)
                    Button("管理账户",action:manage)
                }
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack {
                        ForEach(sync.accounts) { a in
                            VStack(alignment:.leading,spacing:4) {
                                Text(a.vendor.rawValue + " · " + a.name).lineLimit(1)
                                Text((a.billing ? a.title + " · " : "") + (sync.reports[a.id]?.headline ?? "等待同步")).fontWeight(.semibold)
                                Text(sync.busy.contains(a.id) ? "同步中…" : sync.failures[a.id] != nil || sync.reports[a.id]?.warning != nil ? "同步失败 · 查看详情" :
                                        sync.reports[a.id]?.date.formatted() ?? a.title).foregroundStyle(T.text2)
                            }.padding(10).frame(minWidth:180,alignment:.leading)
                            .background(T.layer1,in:RoundedRectangle(cornerRadius:9))
                        }
                    }
                }
            }.font(.caption).padding(.horizontal,14).padding(.bottom,10)
        }
    }
}

extension VendorAccount.Report {
    var headline:String {
        if let metric { return metric }
        if let balance, !balance.balance_infos.isEmpty {
            return balance.balance_infos.map { $0.currency + " " + $0.total_balance }.joined(separator:" · ")
        }
        return "\(models.count) 个可用模型"
    }
}

private final class LinkForm:ObservableObject {
    @Published var showCoverage = false
    @Published var localID = "Codex"
    @Published var apiID: String?
    @Published var labels: [AccountIdentity:String] = [:]

    @Published var key = ""
    @Published var name = ""
    @Published var team = ""
    @Published var billing = false
    @Published var issue = ""
    @Published var temporary:VendorAccount.Report?
    @Published var job:Task<Void,Never>?
    @Published var section = 0
    @Published var csvResult = ""
    @Published var recharges = [UUID:String]()
    @Published var removing:LinkedAccount?
    func reset() {
        job?.cancel()
        job = nil
        key = ""
        name = ""
        team = ""
        issue = ""
        temporary = nil
    }
}

struct AccountManagement:View {
    var query: String = ""
    let navigate: (LensPage) -> Void
    @ObservedObject var store:TokenStore
    @ObservedObject var sync = AccountSync.shared
    @StateObject private var form = LinkForm()
    private var localChoices: [AccountChoice] {
        let entries: [(AccountIdentity,String)] = [(.codex,"Codex"),(.antigravity,"Antigravity"),(.grok,"Grok Build"),(.claude,"Claude Code"),(.deepseek,"DeepSeek Harness"),(.gemini,"Gemini")]
        return entries.map { identity, name in
            AccountChoice(id:name,identity:identity,name:name,detail:form.labels[identity] ?? (identity == .gemini ? "仅官网查看" : "等待账号信息"))
        }
    }

    private var apiChoices: [AccountChoice] {
        sync.accounts.map {
            AccountChoice(id:$0.id.uuidString,identity:.vendor($0.vendor),name:$0.name,detail:accountTag($0))
        } + [AccountChoice(id:"add",identity:nil,name:"添加账户",detail:"API 密钥")]
    }

    private func accountTag(_ account:LinkedAccount) -> String {
        account.vendor.rawValue + " · #" + account.id.uuidString.prefix(8)
    }

    private var currentAPI: String {
        if let apiID = form.apiID, apiChoices.contains(where: { $0.id == apiID }) { return apiID }
        return sync.accounts.first?.id.uuidString ?? "add"
    }

    private var apiSelection: Binding<String> {
        Binding(get:{ currentAPI },set:{ id in
            if id != currentAPI { form.reset(); form.apiID = id }
        })
    }

    // Keep local account preference labels mounted while changing the visible account.
    private func localPanel<Content:View>(_ identity:AccountIdentity, @ViewBuilder content:()->Content) -> some View {
        let selected = localChoices.first(where: { $0.id == form.localID })?.identity == identity
        return AccountPanel(identity:identity, content:content)
            .frame(height:selected ? nil : 0).clipped()
            .opacity(selected ? 1 : 0).disabled(!selected).accessibilityHidden(!selected)
    }


    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            SurfaceCard(padding:10) {
                HStack(spacing:12) {
                    Picker("接入方式",selection:$form.section) {
                        Text("工具账户").tag(0)
                        Text("API 密钥").tag(1)
                        Text("导入文件").tag(2)
                        Text("可用模型").tag(3)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                    .frame(maxWidth:355)
                    Spacer()
                    Toggle("自动同步",isOn:$sync.enabled).toggleStyle(.switch).controlSize(.small)
                    Picker("间隔",selection:$sync.minutes) {
                        ForEach([5,15,30,60],id:\.self) { Text("\($0) 分钟") }
                    }.labelsHidden().frame(width:92).disabled(!sync.enabled).controlSize(.small)
                    Divider().frame(height:16)
                    Toggle("低额提醒",isOn:$sync.alerts).controlSize(.small)
                }
            }
            if form.section == 0 {
                HStack {
                    Button(AppLanguage.current.text("accounts.connectAll")) { LocalAccountConnect.connectAll() }
                        .buttonStyle(PrimaryButtonStyle())
                    Text("读取本机已登录的 Codex、Claude、Grok、Antigravity 和 Harness。")
                        .font(.caption).foregroundStyle(T.text2)
                    Spacer()
                    Button("用量覆盖") { form.showCoverage = true }
                        .popover(isPresented: $form.showCoverage) {
                            UsageCoverageCard(store: store).frame(width: 460).padding()
                        }
                }
                AccountBrowser(choices:localChoices,selection:$form.localID) {
                    VStack(alignment:.leading,spacing:0) {
                        localPanel(.codex) { CodexQuotaView(managing:true) }
                        localPanel(.antigravity) { AntigravityQuotaView() }
                        localPanel(.grok) { GrokQuotaView() }
                        localPanel(.claude) { ClaudeStatusView() }
                        localPanel(.deepseek) {
                            HarnessAccountView()
                            HStack {
                                if FileManager.default.fileExists(atPath:"/Applications/DeepSeek Harness.app") {
                                    Button("打开 DeepSeek Harness") { NSWorkspace.shared.open(URL(fileURLWithPath:"/Applications/DeepSeek Harness.app")) }
                                }
                                Button("读取本机用量") { store.tool = .harness; store.loadTools(); navigate(.tools) }.disabled(store.scanning)
                            }
                        }
                        localPanel(.gemini) {
                            VStack(alignment:.leading,spacing:12) {
                                HStack {
                                    AccountIdentity.gemini.heading("Gemini",detail:"通过 Google AI Studio 管理项目限额与 API 密钥")
                                    Spacer()
                                    Link("项目限额 ↗",destination:URL(string:"https://aistudio.google.com/rate-limit")!)
                                    Link("用量控制台 ↗",destination:URL(string:"https://aistudio.google.com/usage")!)
                                }
                                Divider()
                                HStack(spacing:16) {
                                    Label("本机 CLI 额度：暂不支持", systemImage:"minus.circle").foregroundStyle(T.text2)
                                    Label("API 密钥模型列表：支持", systemImage:"checkmark.circle.fill").foregroundStyle(T.green)
                                    Label("JSON / JSONL 导入：支持", systemImage:"checkmark.circle.fill").foregroundStyle(T.green)
                                }.font(T.Font.caption)
                                HStack(spacing:10) {
                                    Button("绑定 Gemini API 密钥") {
                                        store.vendor = .gemini
                                        form.apiID = "add"
                                        form.section = 1
                                    }.buttonStyle(PrimaryButtonStyle())
                                    Button("导入 Gemini 响应文件…") {
                                        form.section = 2
                                    }.buttonStyle(GhostButtonStyle())
                                }
                            }
                        }
                    }
                }.onPreferenceChange(LocalAccountLabels.self) { form.labels = $0 }
            } else if form.section == 3 {
                ScrollView {
                    SurfaceCard(padding:16) {
                        AvailableModels(query:query) { form.section = 1 }
                    }
                }
            } else if form.section == 2 {
                SurfaceCard(padding:18) {
                    VStack(alignment:.leading,spacing:12) {
                        CardHeader("手动导入用量与充值流水", icon:"square.and.arrow.down", color:T.blue)
                        Text("API 用量支持 DeepSeek、Grok 和 Gemini 的 JSON 或 JSONL 响应（单文件 ≤ 64 MiB）。充值流水使用单独的 CSV 文件，文件统计无需绑定密钥。")
                            .font(T.Font.caption).foregroundStyle(T.text2)
                        HStack(spacing:10) {
                            Button("导入 API 用量…") { store.chooseImports() }
                                .buttonStyle(PrimaryButtonStyle()).disabled(store.scanning)
                            Button("导入充值 CSV…") {
                                if let result = RechargeSummary.choose() { form.csvResult = result }
                            }.buttonStyle(GhostButtonStyle())
                        }
                        if !store.importStatus.isEmpty { Text(store.importStatus).font(T.Font.caption) }
                        if let ledger = store.ledger {
                            Text("数据来源与导入管理").font(.headline)
                            UsageSources(store:store,ledger:ledger)
                        }
                        if !form.csvResult.isEmpty { Text("充值文件 · " + form.csvResult).font(T.Font.caption) }
                    }
                }
                Spacer()
            } else {
                AccountBrowser(choices:apiChoices,selection:apiSelection) {
                    if let account = sync.accounts.first(where:{ $0.id.uuidString == currentAPI }) {
                        AccountPanel(identity:.vendor(account.vendor)) {
                                VStack(alignment:.leading,spacing:8) {
                                    HStack {
                                        AccountIdentity.vendor(account.vendor).heading(account.name,detail:accountTag(account))
                                        Spacer()
                                        if sync.busy.contains(account.id) { ProgressView().controlSize(.small) }
                                        Button("刷新") { sync.refresh(account) }.disabled(sync.busy.contains(account.id))
                                        Button("解绑") { form.removing = account }.disabled(sync.busy.contains(account.id))
                                    }
                                    Text(account.title).font(.caption).foregroundStyle(T.text2)
                                    HStack {
                                        Button("汇总充值 CSV") {
                                            if let result = RechargeSummary.choose() { form.recharges[account.id] = result }
                                        }
                                        Text(form.recharges[account.id] ?? "仅在本次窗口显示，支持 CNY 和 USD").font(.caption)
                                    }
                                    if let error = sync.failures[account.id] { Text(error).foregroundStyle(T.amber) }
                                    if let report = sync.reports[account.id] { AccountReportView(report:report) }
                                }
                        }.id(account.id)
                    } else {
                        connection
                    }
                }
            }
        }.padding(20).frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)

        .onDisappear { form.reset() }
        .alert(item:$form.removing) { a in
            Alert(title:Text("解除绑定并删除本机密钥？"), message:Text(accountTag(a) + " · " + a.name + " 将停止同步。厂商账户和网站上的密钥不受影响。"),
                  primaryButton:.destructive(Text("解除绑定")) { sync.unlink(a) }, secondaryButton:.cancel(Text("取消")))
        }
    }
    private var connection:some View {
        let vendor = store.vendor
        let management = vendor != .deepseek && vendor != .gemini && form.billing
        let label = management ? (vendor == .grok ? "Management Key" : vendor == .openAI ? "Admin Key" : "Analytics 或 Admin Key") : "API Key"
        return VStack(alignment:.leading,spacing:10) {
            Text("绑定 API 账户").font(.headline)
            Picker("厂商",selection:Binding(get:{store.vendor},set:{ form.reset(); form.billing = false; store.vendor = $0 })) {
                ForEach(VendorAccount.allCases,id:\.self) { Text($0.rawValue) }
            }.labelsHidden().pickerStyle(.segmented)
            HStack {
                Link(vendor == .gemini ? "官网用量 ↗" : "官网账单 ↗",destination:URL(string:vendor.console)!)
                if let link = vendor.subscription { Link(vendor == .grok ? "登录 Grok 查看订阅 ↗" : "订阅用量 ↗",destination:URL(string:link)!) }
                Spacer()
                Text("网页登录不会自动授权 MacLens").font(.caption).foregroundStyle(T.text2)
            }
            if vendor == .deepseek {
                Text("DeepSeek Harness 登录不会自动绑定开放平台。查看本机用量无需 API Key。")
                    .font(.caption).foregroundStyle(T.text2)
                Button("读取本机开发工具用量") { store.tool = .harness; store.loadTools(); navigate(.tools) }.disabled(store.scanning)
            }
            if vendor == .grok {
                Text("在 Grok 官网打开 Usage 查看订阅额度。下方密钥用于 xAI API，团队余额与个人订阅分开统计。")
                    .font(.caption).foregroundStyle(T.text2)
            }
            if vendor == .gemini {
                Link("登录 Google AI Studio 查看项目限额 ↗",destination:URL(string:"https://aistudio.google.com/rate-limit")!)
                Text("API Key 仅同步模型列表。项目限额和费用请在官网查看。").font(.caption)
            } else if vendor != .deepseek {
                Picker("同步内容",selection:Binding(get:{form.billing}, set:{ form.reset(); form.billing = $0 })) {
                    Text("可用模型").tag(false)
                    Text(vendor.billingTitle).tag(true)
                }
            } else { Text("同步可用模型和账户余额") }
            TextField("账户备注（选填）",text:$form.name)
            if management && vendor == .grok { TextField("Team ID",text:$form.team) }
            SecureField(vendor.rawValue + " " + label,text:$form.key).id(vendor.rawValue + label)
            Text("仅请求 " + (management && vendor == .grok ? "management-api.x.ai" : vendor.host) + "。绑定后密钥保存在本机钥匙串。仅查询一次不会保存密钥。")
                .font(.caption).foregroundStyle(T.text2)
            if management { Text("仅使用有相应权限的凭据。组织或团队数据不等于个人订阅用量。").font(.caption).foregroundStyle(T.amber) }
            HStack {
                if form.job != nil {
                    ProgressView().controlSize(.small)
                    Button("取消") { form.reset() }
                } else {
                    Button("验证并绑定") { connect(save:true) }.buttonStyle(PrimaryButtonStyle()).disabled(form.key.isEmpty)
                    Button("仅查询一次") { connect(save:false) }.disabled(form.key.isEmpty)
                }
            }
            if !form.issue.isEmpty { Text(form.issue).foregroundStyle(T.amber) }
            if let value = form.temporary { AccountReportView(report:value) }
        }
    }
    private func connect(save:Bool) {
        let secret = form.key.trimmingCharacters(in:.whitespacesAndNewlines)
        let vendor = store.vendor
        let billing = vendor != .deepseek && vendor != .gemini && form.billing
        let team = billing && vendor == .grok ? form.team.trimmingCharacters(in:.whitespacesAndNewlines) : ""
        let name = form.name.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !secret.isEmpty, !name.contains(secret), !team.contains(secret) else {
            form.issue = "请检查密钥、账户备注和团队标识。"; return
        }
        let a = LinkedAccount(id:UUID(),vendor:vendor,billing:billing,team:team,
                              name:name.isEmpty ? "账户 " + String(sync.accounts.count + 1) : name)
        form.key = ""
        form.issue = ""
        form.temporary = nil
        form.job = Task { @MainActor in
            defer { if !Task.isCancelled { form.job = nil } }
            do {
                let report = try await sync.connect(a,secret:secret,save:save)
                if save { form.name = ""; form.team = ""; form.apiID = a.id.uuidString }
                else { form.temporary = report }
            } catch {
                if !Task.isCancelled { form.issue = (error as? VendorAccount.Issue)?.reason ?? "查询失败，请核实网络或接口权限。" }
            }
        }
    }
}

private struct AccountReportView:View {
    let report:VendorAccount.Report
    @StateObject private var filter = ModelFilter()
    private final class ModelFilter:ObservableObject { @Published var query = "" }
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            Text(report.headline).font(.headline).monospacedDigit()
            Text("上次成功查询 " + report.date.formatted()).font(.caption).foregroundStyle(T.text2)
            if let funds = report.balance {
                ForEach(funds.balance_infos.indices,id:\.self) { i in
                    let row = funds.balance_infos[i]
                    Text("\(row.currency) · 充值 \(row.topped_up_balance) · 赠送 \(row.granted_balance)")
                }
            }
            if let warning = report.warning { Text(warning).foregroundStyle(T.amber) }
            if !report.models.isEmpty {
                DisclosureGroup("查看模型（\(report.models.count)）") {
                    TextField("搜索模型",text:$filter.query)
                    LazyVStack(alignment:.leading) {
                        ForEach(report.models.filter { filter.query.isEmpty || $0.id.localizedCaseInsensitiveContains(filter.query) }) { model in
                            Text(model.id).textSelection(.enabled).font(.system(.body,design:.monospaced))
                            if let name = model.display_name ?? model.owned_by { Text(name).foregroundStyle(T.text2) }
                            if let n = model.max_input_tokens { Text("最大输入 \(n) tokens") }
                            if let n = model.max_tokens { Text("最大输出 \(n) tokens") }
                        }
                    }
                }
            }
        }
    }
}
