import SwiftUI
import Security

struct LinkedAccount: Codable, Identifiable {
    let id: UUID
    let vendor: VendorAccount
    let billing: Bool
    let team: String
    let name: String
    var title: String { billing ? vendor.billingTitle : vendor == .deepseek ? "模型与余额" : "可用模型" }
    var host: String { billing && vendor == .grok ? "management-api.x.ai" : vendor.host }
    var vaultID: String { [id.uuidString,vendor.host,billing ? "billing" : "models",team].joined(separator:"/") }
}

protocol AccountSecrets {
    func add(_ key:String, account:LinkedAccount) throws
    func read(_ account:LinkedAccount) throws -> String
    func delete(_ account:LinkedAccount) throws
}

struct AccountKeychain: AccountSecrets {
    private func attributes(_ account: LinkedAccount) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:"com.gavince.applens.provider.v1",
         kSecAttrAccount as String:account.vaultID,
         kSecAttrSynchronizable as String:false]
    }
    func add(_ key:String, account:LinkedAccount) throws {
        var item = attributes(account)
        item[kSecAttrLabel as String] = "AppLens · " + account.vendor.rawValue
        item[kSecValueData as String] = Data(key.utf8)
        guard SecItemAdd(item as CFDictionary,nil) == errSecSuccess else {
            throw VendorAccount.Issue(reason:"无法保存到钥匙串，未绑定。")
        }
    }
    func read(_ account:LinkedAccount) throws -> String {
        var query = attributes(account)
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary,&value) == errSecSuccess,
              let data = value as? Data, let key = String(data:data,encoding:.utf8) else {
            throw VendorAccount.Issue(reason:"无法读取钥匙串，请解锁或重新绑定。")
        }
        return key
    }
    func delete(_ account:LinkedAccount) throws {
        let status = SecItemDelete(attributes(account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw VendorAccount.Issue(reason:"无法删除钥匙串中的密钥，请解锁后重试。")
        }
    }
}

@MainActor final class AccountSync: ObservableObject {
    static let shared = AccountSync()
    typealias Report = VendorAccount.Report
    typealias Fetch = (LinkedAccount,String) async throws -> Report
    private let defaults:UserDefaults
    private let vault:AccountSecrets
    private let fetch:Fetch
    private var timer:Timer?
    private var attempted = [UUID:Date]()
    private var low = Set<UUID>()
    private var paused = Set<UUID>()
    @Published private(set) var accounts:[LinkedAccount]
    @Published private(set) var reports = [UUID:Report]()
    @Published private(set) var failures = [UUID:String]()
    @Published private(set) var busy = Set<UUID>()
    var onSettingsChanged: (() -> Void)?
    @Published var enabled:Bool { didSet { defaults.set(enabled,forKey:"vendorSyncEnabled"); if enabled { refreshDue(); onSettingsChanged?() } } }
    @Published var minutes:Int { didSet { defaults.set(minutes,forKey:"vendorSyncMinutes"); if enabled { onSettingsChanged?() } } }
    @Published var alerts:Bool { didSet { defaults.set(alerts,forKey:"vendorBalanceAlerts"); low.removeAll() } }

    init(defaults:UserDefaults = .standard, vault:AccountSecrets = AccountKeychain(),
         fetch:@escaping Fetch = { account,key in
            try await account.vendor.fetch(key:key,billing:account.billing,team:account.team)
         }) {
        self.defaults = defaults
        self.vault = vault
        self.fetch = fetch
        accounts = (try? JSONDecoder().decode([LinkedAccount].self,from:defaults.data(forKey:"vendorLinks") ?? Data())) ?? []
        enabled = defaults.object(forKey:"vendorSyncEnabled") as? Bool ?? true
        let n = defaults.integer(forKey:"vendorSyncMinutes")
        minutes = [5,15,30,60].contains(n) ? n : 15
        alerts = defaults.bool(forKey:"vendorBalanceAlerts")
    }

    func start() {
        guard timer == nil else { return }
        refreshDue()
        timer = Timer.scheduledTimer(withTimeInterval:60,repeats:true) { [weak self] _ in
            Task { @MainActor in self?.refreshDue() }
        }
    }
    func refreshDue() {
        guard enabled else { return }
        for account in accounts where !paused.contains(account.id) && Date().timeIntervalSince(attempted[account.id] ?? .distantPast) >= Double(minutes*60) {
            refresh(account)
        }
    }
    private func persist() {
        defaults.set(try? JSONEncoder().encode(accounts),forKey:"vendorLinks")
    }
    func connect(_ account:LinkedAccount, secret:String, save:Bool) async throws -> Report {
        let value = try await fetch(account,secret)
        try Task.checkCancellation()
        if save {
            try vault.add(secret,account:account)
            accounts.append(account)
            persist()
            attempted[account.id] = Date()
            accept(value,account)
        }
        return value
    }
    func refresh(_ account:LinkedAccount) {
        let id = account.id
        guard accounts.contains(where:{$0.id == id}), busy.insert(id).inserted else { return }
        attempted[id] = Date()
        Task {
            defer { busy.remove(id) }
            do {
                let storage = vault
                let key = try await Task.detached { try storage.read(account) }.value
                let value = try await fetch(account,key)
                accept(value,account)
            } catch {
                let reason = (error as? VendorAccount.Issue)?.reason ?? "网络或接口异常，保留上次成功结果。"
                if reason.contains("HTTP 401") || reason.contains("HTTP 403") || reason.contains("钥匙串") {
                    paused.insert(id)
                    failures[id] = reason + " · 已暂停，请手动重试或解绑后重新添加。"
                } else { failures[id] = reason }
            }
        }
    }
    private func accept(_ value:Report,_ account:LinkedAccount) {
        paused.remove(account.id)
        reports[account.id] = value
        failures.removeValue(forKey:account.id)
        guard alerts else { return }
        let insufficient:Bool
        if let balance = value.balance { insufficient = !balance.is_available }
        else if account.vendor == .grok, let metric = value.metric, let amount = Decimal(string:String(metric.dropFirst(4))) {
            insufficient = amount <= 0
        } else { return }
        if !insufficient { low.remove(account.id) }
        else if low.insert(account.id).inserted {
            SystemNotifier.notify(title:"MacLens · 余额提醒",body:account.vendor.rawValue + " 账户余额不足，请在官网核对。")
        }
    }
    func unlink(_ account:LinkedAccount) {
        guard !busy.contains(account.id) else { return }
        do { try vault.delete(account) }
        catch { failures[account.id] = error.localizedDescription; return }
        accounts.removeAll { $0.id == account.id }
        persist()
        reports.removeValue(forKey:account.id)
        attempted.removeValue(forKey:account.id)
        failures.removeValue(forKey:account.id)
        low.remove(account.id)
        paused.remove(account.id)
    }
}
