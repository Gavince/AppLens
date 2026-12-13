import SwiftUI

enum VendorAccount: String, CaseIterable, Codable {
    case deepseek = "DeepSeek", grok = "Grok · xAI", openAI = "OpenAI", claude = "Anthropic", gemini = "Gemini"

    var console: String {
        switch self {
        case .gemini: return "https://aistudio.google.com/usage"
        case .deepseek: return "https://platform.deepseek.com/"
        case .grok: return "https://console.x.ai/"
        case .openAI: return "https://platform.openai.com/usage"
        case .claude: return "https://platform.claude.com/usage"
        }
    }
    var subscription: String? {
        switch self {
        case .grok: return "https://grok.com/dashboard"
        case .openAI: return "https://chatgpt.com/codex/settings/usage"
        case .claude: return "https://claude.ai/settings/usage"
        default: return nil
        }
    }
    var host: String {
        switch self {
        case .gemini: return "generativelanguage.googleapis.com"
        case .deepseek: return "api.deepseek.com"
        case .grok: return "api.x.ai"
        case .openAI: return "api.openai.com"
        case .claude: return "api.anthropic.com"
        }
    }

    struct Model: Decodable, Identifiable {
        let id: String
        let display_name: String?
        let owned_by: String?
        let max_input_tokens, max_tokens: Int?
    }
    struct GooglePage: Decodable {
        struct Entry: Decodable {
            let name: String
            let displayName: String?
            let inputTokenLimit, outputTokenLimit: Int?
        }
        let models: [Entry]
        let nextPageToken: String?
    }
    struct Models: Decodable {
        let data: [Model]
        let has_more: Bool?
        let last_id: String?
    }
    struct Balance: Decodable {
        struct Funds: Decodable {
            let currency, total_balance, granted_balance, topped_up_balance: String
        }
        let is_available: Bool
        let balance_infos: [Funds]
    }
    struct Report {
        var metric: String?
        var models = [Model]()
        var balance: Balance?
        var warning: String?
        var date = Date()
    }
    struct Issue: LocalizedError {
        let reason: String
        var errorDescription: String? { reason }
    }

    func fetch(key: String, billing: Bool = false, team: String = "", config: URLSessionConfiguration = .ephemeral) async throws -> Report {
        guard !key.isEmpty, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw Issue(reason:"请检查密钥是否为空或含空格。")
        }
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 20
        let session = URLSession(configuration:config, delegate:NoRedirect(), delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        func get<T:Decodable>(_ path:String, after:String? = nil, query:[URLQueryItem] = []) async throws -> T {
            try Task.checkCancellation()
            var components = URLComponents()
            components.scheme = "https"
            components.host = billing && self == .grok ? "management-api.x.ai" : host
            if !query.isEmpty { components.queryItems = query }
            components.path = path
            if let after { components.queryItems = [URLQueryItem(name:"after_id",value:after)] }
            guard let url = components.url else { throw Issue(reason:"接口地址无效") }
            var req = URLRequest(url:url)
            if self == .gemini {
                req.setValue(key,forHTTPHeaderField:"x-goog-api-key")
            } else if self == .claude {
                if billing { req.setValue("analytics-usage-cost-2026-08-24",forHTTPHeaderField:"anthropic-beta") }
                req.setValue(key,forHTTPHeaderField:"x-api-key")
                req.setValue("2023-06-01",forHTTPHeaderField:"anthropic-version")
            } else { req.setValue("Bearer " + key,forHTTPHeaderField:"Authorization") }
            let (bytes,response) = try await session.bytes(for:req)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                if [401,403].contains(code) { throw Issue(reason:"密钥无效或权限不足（HTTP \(code)）") }
                throw Issue(reason:"厂商接口未返回结果（HTTP \(code)）")
            }
            var data = Data()
            for try await byte in bytes {
                guard data.count < 4194304 else { throw Issue(reason:"响应过大，已停止读取") }
                data.append(byte)
            }
            return try JSONDecoder().decode(T.self,from:data)
        }
        var result = Report()
        if billing {
            let query = try billingQuery(team: team)
            let raw: BillingResponse = try await get(query.path, query: query.items)
            result.metric = try raw.display(for: self)
            return result
        }
        var cursor: String?
        var ids = Set<String>()
        var cursors = Set<String>()
        repeat {
            if self == .gemini {
                let items = cursor.map { [URLQueryItem(name:"pageToken", value:$0)] } ?? []
                let page: GooglePage = try await get("/v1beta/models", query:items)
                for item in page.models where ids.insert(item.name).inserted {
                    result.models.append(Model(id:item.name, display_name:item.displayName, owned_by:"Google",
                                               max_input_tokens:item.inputTokenLimit, max_tokens:item.outputTokenLimit))
                }
                guard let token = page.nextPageToken, !token.isEmpty else { break }
                guard cursors.count < 50, cursors.insert(token).inserted else {
                    result.warning = "模型列表不完整，请在 AI Studio 核对。"
                    break
                }
                cursor = token
                continue
            }
            let page: Models = try await get(self == .deepseek ? "/models" : "/v1/models",after:cursor)
            result.models += page.data.filter { ids.insert($0.id).inserted }
            guard page.has_more == true else { break }
            guard self == .claude, let next = page.last_id, !next.isEmpty,
                  cursors.count < 50, cursors.insert(next).inserted else {
                result.warning = "列表未完整返回，仅展示已读取的模型。"
                break
            }
            cursor = next
        } while true
        result.models.sort { $0.id < $1.id }
        if self == .deepseek {
            do { let balance: Balance = try await get("/user/balance"); result.balance = balance }
            catch { result.warning = "未能读取账户余额，请在官网核对。" }
        }
        result.date = Date()
        return result
    }
}

extension VendorAccount {
    var billingTitle: String {
        switch self {
        case .deepseek: return "账户余额"
        case .grok: return "团队预付余额"
        default: return "组织本月费用（UTC）"
        }
    }
    func billingQuery(team: String, now: Date = Date()) throws -> (path:String,items:[URLQueryItem]) {
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:0) ?? .gmt
        let start = calendar.dateInterval(of:.month,for:now)?.start ?? calendar.startOfDay(for:now)
        switch self {
        case .grok:
            guard !team.isEmpty, team.count <= 128, team.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
                throw Issue(reason:"请填写有效的 Team ID")
            }
            return ("/v1/billing/teams/\(team)/prepaid/balance",[])
        case .openAI:
            return ("/v1/organization/costs",[URLQueryItem(name:"start_time",value:String(Int(start.timeIntervalSince1970))),
                                             URLQueryItem(name:"limit",value:"31")])
        case .claude:
            return ("/v1/organizations/analytics/cost",[URLQueryItem(name:"starting_at",value:ISO8601DateFormatter().string(from:start))])
        case .gemini: throw Issue(reason:"请在 Google AI Studio 查看费用")
        case .deepseek: throw Issue(reason:"DeepSeek 余额随模型列表一起查询")
        }
    }

    struct BillingResponse: Decodable {
        struct Cents: Decodable { let val: String }
        struct Amount: Decodable { let currency: String; let value: Decimal }
        struct Result: Decodable { let amount: Amount }
        struct Cost: Decodable { let currency, amount: String }
        struct Row: Decodable { let results: [Result]?; let cost: Cost? }
        let total: Cents?
        let data: [Row]?
        let has_more: Bool?
        func display(for vendor: VendorAccount) throws -> String {
            let invalid = Issue(reason:"费用数据不完整，未计算合计。请在官网核实。")
            guard has_more != true else { throw invalid }
            var usd: Decimal = 0
            if vendor == .grok {
                guard let val = total?.val, let cents = Decimal(string:val) else { throw invalid }
                usd = cents / 100
            } else {
                guard let data, !data.isEmpty else { throw invalid }
                for row in data {
                    if vendor == .openAI {
                        guard let results = row.results else { throw invalid }
                        for result in results {
                            guard result.amount.currency.uppercased() == "USD" else { throw invalid }
                            usd += result.amount.value
                        }
                    } else {
                        guard let cost = row.cost, cost.currency.uppercased() == "USD",
                              let cents = Decimal(string:cost.amount,locale:Locale(identifier:"en_US_POSIX")) else { throw invalid }
                        usd += cents / 100
                    }
                }
            }
            return "USD " + NSDecimalNumber(decimal:usd).stringValue
        }
    }
}
