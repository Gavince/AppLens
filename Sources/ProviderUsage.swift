import Foundation

enum APIProvider: String {
    case deepseek = "DeepSeek", grok = "Grok", gemini = "Gemini"

    static func identify(_ model: String) -> Self? {
        let name = model.lowercased().split(separator: "/").last.map(String.init) ?? ""
        if name == "deepseek" || name.hasPrefix("deepseek-") { return .deepseek }
        if name == "gemini" || name.hasPrefix("gemini-") { return .gemini }
        if name == "grok" || name.hasPrefix("grok-") { return .grok }
        return nil
    }

    // USD per million tokens, checked 2026-12-13. Match explicit official IDs only.
    // Sources: OpenAI, Anthropic, Google Gemini, DeepSeek, xAI official API pricing pages.
    static func estimate(_ model: String, _ counts: TokenCounts) -> ClosedRange<Double>? {
        estimate(model,counts,tierPrompt:counts.input + counts.read + counts.write)
    }
    static func estimate(_ model: String, _ counts: TokenCounts, tierPrompt: Int) -> ClosedRange<Double>? {
        var id = model.lowercased()
        for prefix in ["deepseek/","xai/","openai/","anthropic/","google/","models/"] where id.hasPrefix(prefix) {
            id.removeFirst(prefix.count)
            break
        }
        // Strip standard dated snapshot suffixes (e.g. -20260205 or -2026-03-05) while preserving explicit IDs.
        let baseID = id.replacingOccurrences(of: #"-(?:20\d{2}-?\d{2}-?\d{2})$"#, with: "", options: .regularExpression)
        let promptTokens = tierPrompt
        let rates: [Double]
        switch baseID {
        // DeepSeek (base = off-peak, upper = 2x peak)
        case "deepseek-flash","deepseek-v4-flash","deepseek-v4-flash-vision-exp","deepseek-v4.1-flash-1017":
            rates = [0.15,0.6,0.003,0.15]
        case "deepseek-v4-pro","deepseek-v4-pro-0813":
            rates = [0.66,1.98,0.022,0.66]
        // Grok / xAI (2x when prompt >= 200k for applicable models)
        case "grok-build-0.1":
            rates = [1,2,0.2,1]
        case "grok-4.5","grok-4.5-build":
            rates = [2,6,0.3,2]
        case "grok-4.3":
            rates = [1.25,2.5,0.2,1.25]
        case "grok-4.6","grok-4.6-build","grok-4.7","grok-4.7-build","grok-4.7-latest":
            rates = [2,6,0.5,2]
        case "grok-4.20","grok-4.20-0309","grok-4.20-reasoning","grok-4.20-reasoning-latest":
            rates = [1.25,2.5,0.20,1.25]
        // OpenAI / Codex
        case "gpt-6.3-astra":
            rates = [8,40,0.4,8]
        case "gpt-6.2-sol":
            rates = [2,10,0.1,2]
        case "gpt-6.1-terra":
            rates = [1,5,0.05,1]
        case "gpt-6-luna":
            rates = [0.1,0.5,0.01,0.1]
        case "gpt-5.4":
            rates = [2.5,15,0.25,2.5]
        case "gpt-5.4-mini":
            rates = [1.5,6,0.15,1.5]
        case "gpt-5.3-codex","gpt-5.2","gpt-5.2-codex":
            rates = [1.75,14,0.175,1.75]
        case "gpt-5","gpt-5.1","gpt-5-codex","gpt-5.1-codex","gpt-5.1-codex-max":
            rates = [1.25,10,0.125,1.25]
        case "gpt-5-mini","gpt-5.1-codex-mini":
            rates = [0.25,2,0.025,0.25]
        case "gpt-4.1":
            rates = [2,8,0.5,2]
        case "gpt-4.1-mini":
            rates = [0.4,1.6,0.1,0.4]
        case "gpt-4o":
            rates = [2.5,10,1.25,2.5]
        // Anthropic / Claude (5-min cache write = 1.25x base input)
        case "claude-opus-5-5","claude-opus-5.5":
            rates = [4,20,0.2,5]
        case "claude-sonnet-5-5","claude-sonnet-5.5":
            rates = [2,10,0.1,2.5]
        case "claude-haiku-5-5","claude-haiku-5.5":
            rates = promptTokens > 100_000 ? [0.5,2.5,0.05,0.625] : [0.1,0.5,0.01,0.125]
        case "claude-opus-4-6","claude-opus-4.6","claude-opus-4-5","claude-opus-4.5":
            rates = [5,25,0.5,6.25]
        case "claude-sonnet-4-6","claude-sonnet-4.6","claude-sonnet-4-5","claude-sonnet-4.5","claude-sonnet-4-0","claude-sonnet-4":
            rates = [3,15,0.3,3.75]
        case "claude-haiku-4-5","claude-haiku-4.5":
            rates = [1,5,0.1,1.25]
        // Google / Gemini (Standard paid tier)
        case "gemini-4-carbon","gemini-4-argon":
            rates = [4,20,0.2,4]
        case "gemini-4-neon":
            rates = [3,15,0.15,3]
        case "gemini-4-hydrogen":
            rates = [1.5,7.5,0.075,1.5]
        case "gemini-3.8-flash","gemini-3.7-flash","gemini-3.6-flash":
            rates = [1.5,7.5,0.15,1.5]
        case "gemini-3.5-flash-lite":
            rates = [0.3,2.5,0.03,0.3]
        case "gemini-3.1-pro-preview","gemini-3.1-pro-preview-customtools","gemini-3.1-pro":
            rates = promptTokens > 200_000 ? [4,18,0.4,4] : [2,12,0.2,2]
        case "gemini-2.5-pro":
            rates = promptTokens > 200_000 ? [2.5,15,0.25,2.5] : [1.25,10,0.125,1.25]
        case "gemini-2.5-flash":
            rates = [0.3,2.5,0.03,0.3]
        default: return nil
        }
        guard let base = counts.cost(rates) else { return nil }
        if ["grok-build-0.1","grok-4.3","grok-4.5","grok-4.5-build","grok-4.6","grok-4.6-build","grok-4.7","grok-4.7-build","grok-4.7-latest"].contains(baseID),
           promptTokens >= 200_000 {
            return (2 * base)...(2 * base)
        }
        return base...(baseID.hasPrefix("deepseek-") ? 2 * base : base)
    }
}

enum APIUsageImport {
    private struct Details: Decodable {
        let cached_tokens, reasoning_tokens: Int?
    }
    private struct Usage: Decodable {
        let prompt_tokens, completion_tokens, input_tokens, output_tokens, total_tokens: Int?
        let prompt_cache_hit_tokens, prompt_cache_miss_tokens: Int?
        let prompt_tokens_details, input_tokens_details, completion_tokens_details, output_tokens_details: Details?
    }
    private struct Response: Decodable {
        let id, model, responseId, modelVersion, createTime: String?
        struct Metadata: Decodable {
            let promptTokenCount, totalTokenCount: Int
            let cachedContentTokenCount, candidatesTokenCount, thoughtsTokenCount, toolUsePromptTokenCount: Int?
        }
        let usageMetadata: Metadata?
        let created, created_at: Double?
        let usage: Usage?
        let cwd: String?
    }

    static func read(_ urls: [URL]) -> (events:[TokenEvent], skipped:Int, errors:Int) {
        var unique = [String:TokenEvent]()
        var skipped = 0, errors = 0
        let decoder = JSONDecoder()
        func consume(_ r: Response) {
            if let u = r.usageMetadata, let model = r.modelVersion, APIProvider.identify(model) == .gemini,
               let id = r.responseId, !id.isEmpty, let timestamp = r.createTime {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
                let cache = u.cachedContentTokenCount ?? 0, tools = u.toolUsePromptTokenCount ?? 0
                let visible = u.candidatesTokenCount ?? 0, thoughts = u.thoughtsTokenCount ?? 0
                guard let date = formatter.date(from:timestamp) ?? ISO8601DateFormatter().date(from:timestamp),
                      date.timeIntervalSince1970 > 0, date <= Date().addingTimeInterval(300),
                      [cache,tools,visible,thoughts,u.promptTokenCount].allSatisfy({ (0...1_000_000_000_000).contains($0) }),
                      cache <= u.promptTokenCount, u.totalTokenCount == u.promptTokenCount + tools + visible + thoughts else {
                    skipped += 1; return
                }
                let key = "Gemini:" + id
                let counts = TokenCounts(input:u.promptTokenCount-cache+tools,output:visible+thoughts,read:cache)
                if counts.total > (unique[key]?.counts.total ?? 0) {
                    unique[key] = TokenEvent(date:date,tool:"Gemini API",session:key,cwd:r.cwd ?? "",model:model,counts:counts)
                }
                return
            }
            guard let model = r.model, let id = r.id, let provider = APIProvider.identify(model), !id.isEmpty,
                  let time = r.created ?? r.created_at, time > 0, time <= Date().timeIntervalSince1970 + 300,
                  let u = r.usage, let input = u.prompt_tokens ?? u.input_tokens,
                  var output = u.completion_tokens ?? u.output_tokens else { skipped += 1; return }
            let cached = u.prompt_cache_hit_tokens ?? u.prompt_tokens_details?.cached_tokens ?? u.input_tokens_details?.cached_tokens ?? 0
            let reasoning = u.completion_tokens_details?.reasoning_tokens ?? u.output_tokens_details?.reasoning_tokens ?? 0
            guard [input,output,cached,reasoning].allSatisfy({ (0...1_000_000_000_000).contains($0) }),
                  cached <= input, u.prompt_cache_miss_tokens == nil || u.prompt_cache_miss_tokens == input-cached else {
                skipped += 1; return
            }
            if let total = u.total_tokens, total != input + output {
                guard total == input + output + reasoning else { skipped += 1; return }
                output += reasoning
            }
            let key = provider.rawValue + ":" + id
            let counts = TokenCounts(input:input-cached,output:output,read:cached)
            guard counts.total > (unique[key]?.counts.total ?? 0) else { return }
            unique[key] = TokenEvent(date:Date(timeIntervalSince1970:time),tool:provider.rawValue + " API",
                                     session:key,cwd:r.cwd ?? "",model:model,counts:counts)
        }
        for url in urls {
            do {
                let values = try url.resourceValues(forKeys:[.isRegularFileKey,.fileSizeKey])
                guard values.isRegularFile == true, let size = values.fileSize, size <= 64*1024*1024 else { errors += 1; continue }
                let data = try Data(contentsOf:url,options:.mappedIfSafe)
                if url.pathExtension.lowercased() == "jsonl" {
                    for line in data.split(separator:10) {
                        if let r = try? decoder.decode(Response.self,from:line) { consume(r) }
                        else { skipped += 1 }
                    }
                } else if let response = try? decoder.decode(Response.self,from:data) { consume(response) }
                else { try decoder.decode([Response].self,from:data).forEach(consume) }
            } catch { errors += 1 }
        }
        return (Array(unique.values),skipped,errors)
    }
}
