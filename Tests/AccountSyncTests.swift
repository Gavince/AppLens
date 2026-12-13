import Foundation

private final class FixtureSecrets:AccountSecrets {
    var items = [String:String]()
    func add(_ key:String,account:LinkedAccount) { items[account.vaultID] = key }
    func read(_ account:LinkedAccount) throws -> String {
        guard let key = items[account.vaultID] else { throw VendorAccount.Issue(reason:"missing") }
        return key
    }
    func delete(_ account:LinkedAccount) { items.removeValue(forKey:account.vaultID) }
}
@main struct AccountSyncTests {
    @MainActor static func main() async throws {
        let suite = "test." + UUID().uuidString
        let defaults = UserDefaults(suiteName:suite)!
        defer { defaults.removePersistentDomain(forName:suite) }
        let vault = FixtureSecrets()
        var fail = false
        let fetch:AccountSync.Fetch = { _,key in
            if fail || key == "bad" { throw VendorAccount.Issue(reason:"HTTP 403") }
            var report = VendorAccount.Report()
            report.metric = "USD 1"
            return report
        }
        let sync = AccountSync(defaults:defaults,vault:vault,fetch:fetch)
        func account() -> LinkedAccount {
            LinkedAccount(id:UUID(),vendor:.openAI,billing:true,team:"",name:"demo")
        }
        let a = account(), b = account()
        _ = try await sync.connect(a,secret:"temporary",save:false)
        precondition(vault.items.isEmpty && sync.accounts.isEmpty)
        do { _ = try await sync.connect(a,secret:"bad",save:true); fatalError() } catch {}
        precondition(vault.items.isEmpty)
        _ = try await sync.connect(a,secret:"test-secret",save:true)
        _ = try await sync.connect(b,secret:"test-secret-2",save:true)
        precondition(vault.items.count == 2)
        precondition(!String(decoding:defaults.data(forKey:"vendorLinks")!,as:UTF8.self).contains("test-secret"))
        sync.refreshDue()
        precondition(sync.busy.isEmpty)
        let reload = AccountSync(defaults:defaults,vault:vault,fetch:fetch)
        reload.enabled = false
        reload.refreshDue()
        precondition(reload.accounts.count == 2 && reload.busy.isEmpty)
        reload.enabled = true
        while !reload.busy.isEmpty { try await Task.sleep(nanoseconds:1000000) }
        precondition(reload.reports.count == 2)
        fail = true
        reload.refresh(a)
        while !reload.busy.isEmpty { try await Task.sleep(nanoseconds:1000000) }
        precondition(reload.reports[a.id]?.metric == "USD 1" && reload.failures[a.id] != nil)
        reload.unlink(a)
        precondition(vault.items.count == 1 && reload.accounts.count == 1)
        func metric(_ text:String,_ vendor:VendorAccount) throws -> String {
            try JSONDecoder().decode(VendorAccount.BillingResponse.self,from:Data(text.utf8)).display(for:vendor)
        }
        let open = try metric(#"{"data":[{"results":[{"amount":{"value":1.25,"currency":"usd"}}]}]}"#,.openAI)
        let claude = try metric(#"{"data":[{"cost":{"amount":"41280.000000","currency":"USD"}}]}"#,.claude)
        let grok = try metric(#"{"total":{"val":"1234"}}"#,.grok)
        precondition(open == "USD 1.25" && claude == "USD 412.8" && grok == "USD 12.34")
        do { _ = try VendorAccount.grok.billingQuery(team:"../"); fatalError() } catch {}
        print("Account binding, automatic refresh, failure recovery and billing fixtures passed")
    }
}
