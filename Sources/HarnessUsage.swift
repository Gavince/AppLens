import Foundation

enum UsageTool: String, CaseIterable, Identifiable {
    case codex = "Codex", claude = "Claude Code", harness = "DeepSeek Harness", antigravity = "Antigravity", grok = "Grok Build"
    var id:Self { self }
    func roots(home: URL) -> [URL] {
        switch self {
        case .codex: return [".codex/sessions",".codex/archived_sessions"].map { home.appendingPathComponent($0) }
        case .claude: return [home.appendingPathComponent(".claude/projects")]
        case .antigravity:
            return ["antigravity","antigravity-cli"].map { home.appendingPathComponent(".gemini/" + $0 + "/conversations") }
        case .harness:
            if home == FileManager.default.homeDirectoryForCurrentUser,
               let path = ProcessInfo.processInfo.environment["DSH_HOME"], path.hasPrefix("/") {
                return [URL(fileURLWithPath:path).appendingPathComponent("sessions")]
            }
            return [home.appendingPathComponent(".dsh/sessions")]
        case .grok:
            return [home.appendingPathComponent(".grok/sessions")]
        }
    }
}

struct HarnessRecord: Decodable {
    struct Payload: Decodable {
        struct Usage: Decodable {
            let inputTokens,outputTokens:Int
            let cacheReadTokens,cacheWriteTokens,totalTokens:Int?
        }
        struct Message: Decodable {
            struct Source: Decodable { let model:String? }
            let id:String?
            let source:Source?
        }
        let message:Message?
        let usage:Usage?
    }
    let type:String
    let time:Double?
    let id,cwd:String?
    let seq:Int?
    let data:Payload?

    func event(session:String, directory:String) -> (String,TokenEvent)? {
        guard type == "assistant/message", let time, time > 0, time < 1e14,
              let usage = data?.usage else { return nil }
        let counts = TokenCounts(input:usage.inputTokens,output:usage.outputTokens,
                                 read:usage.cacheReadTokens ?? 0,write:usage.cacheWriteTokens ?? 0)
        guard [counts.input,counts.output,counts.read,counts.write].allSatisfy({ (0...1_000_000_000_000).contains($0) }),
              counts.total > 0, usage.totalTokens == nil || usage.totalTokens == counts.total else { return nil }
        let key:String
        if let id = data?.message?.id, !id.isEmpty { key = "d:message:" + id }
        else if let seq { key = "d:seq:\(session):\(seq)" }
        else { return nil }
        return (key,TokenEvent(date:Date(timeIntervalSince1970:time > 1e11 ? time/1000 : time),
                               tool:UsageTool.harness.rawValue,session:"dsh:"+session,cwd:directory,
                               model:data?.message?.source?.model ?? "未知模型",counts:counts))
    }

    static var zstd: String? {
        ["/usr/bin/zstd","/opt/homebrew/bin/zstd","/usr/local/bin/zstd"].first {
            FileManager.default.isExecutableFile(atPath:$0)
        }
    }
}
