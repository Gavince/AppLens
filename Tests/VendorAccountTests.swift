import Foundation
private final class VendorMock: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        precondition(url.scheme == "https" && request.httpMethod == "GET")
        precondition(!url.absoluteString.contains("fixture-key"))
        let isClaude = url.host == "api.anthropic.com"
        let google = url.host == "generativelanguage.googleapis.com"
        let auth = request.value(forHTTPHeaderField:google ? "x-goog-api-key" : isClaude ? "x-api-key" : "Authorization")
        let status = auth == "Bearer denied" ? 403 : 200
        if status == 200 { precondition(auth == (google || isClaude ? "fixture-key" : "Bearer fixture-key")) }
        let body: String
        if google {
            precondition(url.path == "/v1beta/models" && request.value(forHTTPHeaderField:"Authorization") == nil)
            body = url.query == nil ? #"{"models":[{"name":"models/gemini-test"}],"nextPageToken":"next"}"# : #"{"models":[{"name":"models/gemini-test"},{"name":"models/gemini-next"}]}"#
        } else if url.path == "/user/balance" {
            precondition(url.host == "api.deepseek.com")
            body = #"{"is_available":true,"balance_infos":[{"currency":"CNY","total_balance":"10","granted_balance":"3","topped_up_balance":"7"}]}"#
        } else if isClaude && url.query == nil {
            body = #"{"data":[{"id":"first"}],"has_more":true,"last_id":"first"}"#
        } else {
            precondition(url.path == (url.host == "api.deepseek.com" ? "/models" : "/v1/models"))
            body = #"{"data":[{"id":"second"},{"id":"second"}]}"#
        }
        client!.urlProtocol(self,didReceive:HTTPURLResponse(url:url,statusCode:status,httpVersion:nil,headerFields:nil)!,cacheStoragePolicy:.notAllowed)
        client!.urlProtocol(self,didLoad:Data(body.utf8))
        client!.urlProtocolDidFinishLoading(self)
    }
}
@main struct VendorAccountTests {
    static func main() async throws {
        precondition(GrokQuota.authenticationError(["message":"Internal error","data":["reason":"Missing credentials"]]))
        precondition(!GrokQuota.authenticationError(["message":"Network connection lost"]))
        let harness = try HarnessAccount.decode(Data(#"APPLENS_ACCOUNT {"profileReady":true,"signedOut":false,"name":"test","normal":[{"currency":"CNY","balance":"12.34"}],"bonus":[{"currency":"USD","balance":"0"}]}"#.utf8))
        precondition(harness.normal?.first?.display == "CNY 12.34" && harness.bonus?.first?.display == "USD 0.00")
        let partial = try HarnessAccount.decode(Data(#"APPLENS_ACCOUNT {"profileReady":true,"signedOut":false,"name":"test"}"#.utf8))
        precondition(partial.name == "test" && partial.normal == nil)
        precondition((try? HarnessAccount.decode(Data(#"APPLENS_ACCOUNT {"profileReady":false,"signedOut":true}"#.utf8))) == nil)
        let grok = try GrokQuota.parse(["config":["creditUsagePercent":21.5,"currentPeriod":["start":"2025-01-01T00:00:00Z","end":"2025-01-08T00:00:00Z"]]])
        precondition(grok.weekly && grok.used == 21.5)
        let wallet = try GrokQuota.parse(["config":["prepaidBalance":["val":1234],"currentPeriod":["start":"2025-01-01T00:00:00Z","end":"2025-01-08T00:00:00Z"]],"subscription_tier":"test"])
        precondition(wallet.prepaidUSD == Decimal(string:"12.34") && wallet.used == nil && wallet.weekly && wallet.reset != nil)
        let zero = try GrokQuota.parse(["config":["prepaidBalance":["val":"0"]]])
        precondition(zero.prepaidUSD == 0 && zero.used == nil)
        precondition((try? GrokQuota.parse(["config":["prepaidBalance":["val":false]]])) == nil)
        let legacy = try GrokQuota.parse(["monthlyLimit":["val":200],"usage":["totalUsed":["val":80]]])
        precondition(legacy.used == 40)
        precondition((try? GrokQuota.parse(["config":["creditUsagePercent":true]])) == nil)
        precondition((try? GrokQuota.parse(["config":["creditUsagePercent":101]])) == nil)
        let account = try JSONDecoder().decode(CodexQuota.Reply.self,from:Data(#"{"id":3,"result":{"account":{"type":"chatgpt","email":"example@test.com","planType":"plus"}}}"#.utf8))
        precondition(account.result?.account?.label == "e***@test.com")
        let claude = try JSONDecoder().decode(ClaudeStatus.self,from:Data(#"{"loggedIn":true,"email":"dev@example.com","subscriptionType":"pro"}"#.utf8))
        precondition(claude.summary == "已登录 · d***@example.com · pro")
        let summary = try RechargeSummary.parse("订单号,币种,金额,状态\n1,CNY,3.20,成功\n1,CNY,3.2,成功\n2,USD,1,成功\n3,CNY,20,失败")
        precondition(summary == "成功充值 2 次 · CNY 3.2 · USD 1 · 跳过 2 条")
        let line = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":20,"windowDurationMins":300},"secondary":{"usedPercent":90,"windowDurationMins":10080}}}}"#
        let reply = try JSONDecoder().decode(CodexQuota.Reply.self,from:Data(line.utf8))
        precondition(reply.result?.rateLimits?.windows.map { $0.title } == ["5 小时","每周"])
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [VendorMock.self]
        for vendor in VendorAccount.allCases {
            let result = try await vendor.fetch(key:"fixture-key",config:config)
            precondition(result.models.count == (vendor == .claude || vendor == .gemini ? 2 : 1))
            precondition((result.balance?.balance_infos.first?.total_balance == "10") == (vendor == .deepseek))
        }
        do {
            _ = try await VendorAccount.grok.fetch(key:"denied",config:config)
            fatalError()
        } catch let issue as VendorAccount.Issue { precondition(issue.reason.contains("403")) }
        print("Vendor account fixtures passed")
    }
}
