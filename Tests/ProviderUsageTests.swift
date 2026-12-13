import Foundation
@main struct ProviderUsageTests {
    static func main() throws {
        precondition(TokenEvent.family("openai/gpt-5") == "GPT")
        precondition(TokenEvent.family("Claude-Opus") == "Claude")
        precondition(TokenEvent.family("models/gemini-test") == "Gemini")
        precondition(TokenEvent.family("未知模型") == "未知模型")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:root) }
        let deep = #"{"id":"d","created":1700000000,"model":"deepseek-v4-flash","usage":{"prompt_tokens":100,"prompt_cache_hit_tokens":70,"prompt_cache_miss_tokens":30,"completion_tokens":50,"total_tokens":150}}"#
        let grok = #"{"id":"g","created_at":1700000000,"model":"grok-4.7","usage":{"input_tokens":80,"input_tokens_details":{"cached_tokens":10},"output_tokens":40,"output_tokens_details":{"reasoning_tokens":20},"total_tokens":120}}"#
        let other = #"{"id":"h","created":1700000000,"model":"grok-4.20","usage":{"prompt_tokens":100,"completion_tokens":30,"completion_tokens_details":{"reasoning_tokens":10},"total_tokens":140}}"#
        let a = root.appendingPathComponent("a.jsonl"), b = root.appendingPathComponent("b.json")
        try [deep,grok,"bad"].joined(separator:"\n").write(to:a,atomically:true,encoding:.utf8)
        try "[\(other),\(deep)]".write(to:b,atomically:true,encoding:.utf8)
        let result = APIUsageImport.read([a,b])
        precondition(result.events.count == 3 && result.skipped == 1 && result.errors == 0)
        precondition(result.events.reduce(0) { $0 + $1.counts.total } == 410)
        precondition(result.events.reduce(0) { $0 + $1.counts.read } == 80)
        let gemini = #"{"responseId":"g","modelVersion":"gemini-test","createTime":"2026-01-01T00:00:00.123Z","usageMetadata":{"promptTokenCount":100,"cachedContentTokenCount":20,"candidatesTokenCount":10,"thoughtsTokenCount":5,"totalTokenCount":115}}"#
        try gemini.write(to:b,atomically:true,encoding:.utf8)
        let imported = APIUsageImport.read([b,b])
        precondition(imported.events.count == 1 && imported.events.first?.counts.total == 115 && imported.events.first?.counts.read == 20)
        let c = TokenCounts(input:1000000)
        precondition(APIProvider.estimate("deepseek-v4-pro",c) == 0.66...1.32)
        precondition(APIProvider.estimate("deepseek/deepseek-v4-flash",c) == 0.15...0.3)
        precondition(APIProvider.estimate("xai/grok-4.7-latest",c) == 4...4)
        precondition(APIProvider.estimate("grok-build-0.1",TokenCounts(input:199999)) == 0.199999...0.199999)
        precondition(APIProvider.estimate("xai/grok-build-0.1",TokenCounts(input:180000,read:20000)) == 0.368...0.368)
        precondition(APIProvider.estimate("grok-custom",c) == nil)
        precondition(APIProvider.estimate("openai/gpt-6.3-astra",c) == 8...8)
        precondition(APIProvider.estimate("gpt-5.3-codex",c) == 1.75...1.75)
        precondition(APIProvider.estimate("claude-opus-4-6-20260205",c) == 5...5)
        precondition(APIProvider.estimate("claude-sonnet-5-5",TokenCounts(input:500000,write:500000)) == 2.25...2.25)
        precondition(APIProvider.estimate("models/gemini-4-carbon",c) == 4...4)
        precondition(APIProvider.estimate("gemini-3.8-flash",c) == 1.5...1.5)
        precondition(APIProvider.estimate("gemini-3.1-pro-preview",TokenCounts(input:100000)) == 0.2...0.2)
        precondition(APIProvider.estimate("gemini-3.1-pro-preview",TokenCounts(input:250000)) == 1.0...1.0)
        precondition(APIProvider.identify("deepseek-r1") == .deepseek)
        precondition(APIProvider.identify("groq") == nil)
        print("DeepSeek and Grok fixtures passed")
    }
}
