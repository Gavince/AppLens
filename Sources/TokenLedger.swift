import Foundation

struct TokenCounts: Equatable {
    var input = 0, output = 0, read = 0, write = 0
    var total: Int { input + output + read + write }
    static func + (a: Self, b: Self) -> Self {
        Self(input:a.input+b.input, output:a.output+b.output, read:a.read+b.read, write:a.write+b.write)
    }
    func cost(_ prices: [Double]) -> Double? {
        guard prices.count == 4, prices.allSatisfy({ $0.isFinite && $0 >= 0 }) else { return nil }
        return zip([input, output, read, write], prices).reduce(0.0) { $0 + Double($1.0) * $1.1 } / 1e6
    }
}

struct TokenEvent {
    let date: Date
    let tool: String
    let session: String
    let cwd: String
    let model: String
    let counts: TokenCounts
    static func family(_ model:String) -> String {
        if let provider = APIProvider.identify(model) { return provider.rawValue }
        let id = model.lowercased().split(separator:"/").last.map(String.init) ?? ""
        for (prefix,label) in [("gpt","GPT"),("claude","Claude"),("codex","Codex"),("qwen","Qwen"),("kimi","Kimi"),("llama","Llama"),("mistral","Mistral")] {
            if id == prefix || id.hasPrefix(prefix + "-") { return label }
        }
        if id.range(of:#"^o[1-9](-|$)"#,options:.regularExpression) != nil { return "OpenAI o 系列" }
        return model == "未知模型" ? model : "其他模型"
    }
    var priceKey: String { tool + " · " + model }
    func belongs(to path: String) -> Bool { cwd == path || cwd.hasPrefix(path + "/") }
}

struct TokenWindow: Decodable {
    let used_percent: Double
    let window_minutes: Int?
    let resets_at: Double?
}

struct TokenLedger {
    var events: [TokenEvent] = []
    var windows: [TokenWindow] = []
    var quotaDate: Date?
    var files: [String:Int] = [:]
    var skippedByTool: [String:Int] = [:]
    var errorsByTool: [String:Int] = [:]
    var missingZstd = false
    var skipped = 0
    var errors = 0
    var updated = Date()

    enum Period: String, CaseIterable {
        case today = "今日", week = "近 7 天", month = "本月", all = "全部"
        func start(_ now: Date = Date(), calendar: Calendar = .current) -> Date {
            let today = calendar.startOfDay(for: now)
            switch self {
            case .all: return .distantPast
            case .today: return today
            case .week: return calendar.date(byAdding: .day, value: -6, to: today) ?? today
            case .month: return calendar.dateInterval(of: .month, for: now)?.start ?? today
            }
        }
    }

    // Decode only accounting fields. Never keep prompt, response or command text.
    private struct Usage: Decodable {
        let input_tokens, output_tokens, cached_input_tokens, cache_read_input_tokens, cache_creation_input_tokens: Int?
        var valid: Bool {
            guard input_tokens != nil, output_tokens != nil else { return false }
            return [input_tokens,output_tokens,cached_input_tokens,cache_read_input_tokens,cache_creation_input_tokens]
                .compactMap { $0 }.allSatisfy { (0...1_000_000_000_000).contains($0) }
        }
    }
    private struct Info: Decodable {
        let total_token_usage, last_token_usage: Usage?
        let model, model_name: String?
    }
    private struct Limits: Decodable {
        let primary, secondary: TokenWindow?
        let limit_id: String?
    }
    private struct Payload: Decodable {
        let type, id, session_id, cwd, model, model_name: String?
        let info: Info?
        let rate_limits: Limits?
    }
    private struct Message: Decodable {
        let id, model: String?
        let usage: Usage?
    }
    private struct Row: Decodable {
        let timestamp, type, cwd, sessionId, uuid, model: String?
        let payload: Payload?
        let message: Message?
    }
    private struct FileData {
        var events: [String:TokenEvent] = [:]
        var quota: (Date,[TokenWindow])?
        var skipped = 0
    }
    private struct Cache {
        let size: Int
        let date: Date
        let data: FileData
    }
    final class Reader {
        private var cache: [String:Cache] = [:]
        private let precise = ISO8601DateFormatter()
        private let plain = ISO8601DateFormatter()
        private let decoder = JSONDecoder()
        init() { precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds] }

        func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> TokenLedger {
            var result = TokenLedger()
            var merged: [String:TokenEvent] = [:]
            var next: [String:Cache] = [:]
            let sources = UsageTool.allCases.flatMap { tool in tool.roots(home:home).map { (tool.rawValue,$0) } }
            for (tool,root) in sources {
                let keys: Set<URLResourceKey> = [.fileSizeKey,.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]
                do {
                    let values = try root.resourceValues(forKeys: [.isDirectoryKey])
                    guard values.isDirectory == true else { result.errors += 1; result.errorsByTool[tool, default:0] += 1; continue }
                } catch {
                    if ![NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains((error as NSError).code) {
                        result.errors += 1
                        result.errorsByTool[tool, default:0] += 1
                    }
                    continue
                }
                var failures = 0
                guard let urls = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys),
                    options: [.skipsHiddenFiles], errorHandler: { _,_ in failures += 1; return true }) else {
                    result.errors += 1; result.errorsByTool[tool, default:0] += 1; continue
                }
                for case let file as URL in urls {
                    let compressed = tool == UsageTool.harness.rawValue && file.lastPathComponent.hasSuffix(".jsonl.zstd")
                    let agy = tool == UsageTool.antigravity.rawValue
                    let grok = tool == UsageTool.grok.rawValue
                    guard grok ? file.lastPathComponent == "usage.json" : (agy ? file.pathExtension == "db" : (compressed || file.pathExtension == "jsonl")) else { continue }
                    if compressed && HarnessRecord.zstd == nil { result.missingZstd = true; continue }
                    do {
                        let v = try file.resourceValues(forKeys: keys)
                        guard v.isRegularFile == true, v.isSymbolicLink != true,
                              let size = v.fileSize, let date = v.contentModificationDate else { continue }
                        let data: FileData
                        let wal = agy && FileManager.default.fileExists(atPath:file.path + "-wal")
                        if !wal, let hit = cache[file.path], hit.size == size && hit.date == date { data = hit.data }
                        else { data = try parse(file, tool: tool) }
                        if !wal { next[file.path] = Cache(size:size, date:date, data:data) }
                        result.files[tool, default:0] += 1
                        result.skipped += data.skipped
                        if data.skipped > 0 { result.skippedByTool[tool, default:0] += data.skipped }
                        merged.merge(data.events) { a,b in a.counts.total >= b.counts.total ? a : b }
                        if let (time, windows) = data.quota, time > (result.quotaDate ?? .distantPast) {
                            result.windows = windows
                            result.quotaDate = time
                        }
                    } catch {
                        result.errors += 1
                        result.errorsByTool[tool, default:0] += 1
                    }
                }
                if failures > 0 {
                    result.errors += failures
                    result.errorsByTool[tool, default:0] += failures
                }
            }
            cache = next
            result.events = merged.values.sorted { $0.date < $1.date }
            result.updated = Date()
            return result
        }

        private func parse(_ url: URL, tool: String) throws -> FileData {
            if tool == UsageTool.antigravity.rawValue {
                let result = try AntigravityUsage.read(url)
                return FileData(events:result.events,skipped:result.skipped)
            }
            if tool == UsageTool.grok.rawValue {
                let result = try GrokUsage.read(url)
                return FileData(events:result.events,skipped:result.skipped)
            }
            let harness = tool == UsageTool.harness.rawValue
            let file:FileHandle
            var process:Process?
            if harness && url.pathExtension == "zstd" {
                guard let path = HarnessRecord.zstd else { throw CocoaError(.fileReadUnsupportedScheme) }
                let pipe = Pipe()
                let task = Process()
                task.executableURL = URL(fileURLWithPath:path)
                task.arguments = ["-q","-d","-c","--",url.path]
                task.environment = [:]
                task.standardOutput = pipe
                task.standardError = FileHandle.nullDevice
                task.standardInput = FileHandle.nullDevice
                try task.run()
                process = task
                file = pipe.fileHandleForReading
            } else { file = try FileHandle(forReadingFrom:url) }
            defer { try? file.close() }
            var output = FileData()
            let codex = tool == "Codex"
            var session = url.path, cwd = "", model = "未知模型"
            var last = TokenCounts()
            var segment = 0

            func modelLabel(_ names: String?...) -> String? {
                for name in names {
                    if let text = name?.trimmingCharacters(in:.whitespacesAndNewlines), !text.isEmpty,
                       text != "<synthetic>", text != "unknown" { return text }
                }
                return nil
            }
            let needles = (codex ? ["session_meta","turn_context","token_count"] : ["assistant"]).map { Data($0.utf8) }
            let harnessNeedles = ["assistant/message","assistant\\/message","session"].map { Data($0.utf8) }
            func consume(_ line: Data) {
                if harness {
                    guard harnessNeedles.contains(where:{ line.range(of:$0) != nil }) else { return }
                    guard let row = try? decoder.decode(HarnessRecord.self,from:line) else { output.skipped += 1; return }
                    if row.type == "session" { session = row.id ?? session; cwd = row.cwd ?? ""; return }
                    guard row.type == "assistant/message" else { return }
                    guard let (key,event) = row.event(session:session,directory:cwd) else { output.skipped += 1; return }
                    if event.counts.total > (output.events[key]?.counts.total ?? 0) { output.events[key] = event }
                    return
                }
                guard needles.contains(where: { line.range(of: $0) != nil }) else { return }
                guard let row = try? decoder.decode(Row.self, from: line) else { output.skipped += 1; return }
                if codex, let p = row.payload, row.type == "session_meta" || row.type == "turn_context" {
                    if row.type == "session_meta" { session = p.id ?? p.session_id ?? session }
                    cwd = p.cwd ?? cwd
                    model = modelLabel(p.model, p.model_name, row.model) ?? model
                    return
                }
                guard codex ? (row.type == "event_msg" && row.payload?.type == "token_count") : row.type == "assistant" else { return }
                guard let stamp = row.timestamp, let date = precise.date(from: stamp) ?? plain.date(from: stamp) else {
                    output.skipped += 1; return
                }
                if codex, let limits = row.payload?.rate_limits, limits.limit_id == nil || limits.limit_id == "codex" {
                    let windows = [limits.primary,limits.secondary].compactMap { $0 }.filter { (0...100).contains($0.used_percent) }
                    if !windows.isEmpty { output.quota = (date,windows) }
                }
                let eventModel: String
                let counts: TokenCounts
                let key: String
                if codex {
                    let info = row.payload?.info
                    eventModel = modelLabel(info?.model, info?.model_name, row.payload?.model,
                                            row.payload?.model_name, row.model) ?? model
                    let total = info?.total_token_usage
                    let single = info?.last_token_usage
                    let cumulative = total?.valid == true ? total : nil
                    if let cumulative, cumulative.input_tokens == last.input,
                       cumulative.output_tokens == last.output { return }
                    let reset = (cumulative?.input_tokens ?? last.input) < last.input
                        || (cumulative?.output_tokens ?? last.output) < last.output
                    if reset { segment += 1 }
                    let useSingle = single?.valid == true
                    guard let u = useSingle ? single : cumulative,
                          let input = u.input_tokens, let generated = u.output_tokens else {
                        output.skipped += 1; return
                    }
                    let previous = last
                    let cached = u.cached_input_tokens ?? u.cache_read_input_tokens ?? 0
                    if cumulative == nil {
                        key = "s:\(session):\(stamp):\(input):\(generated):\(cached)"
                        if output.events[key] != nil { return }
                    } else {
                        key = "c:\(session):\(segment):\(cumulative?.input_tokens ?? 0):\(cumulative?.output_tokens ?? 0)"
                    }
                    if let cumulative {
                        last = TokenCounts(input:cumulative.input_tokens ?? 0, output:cumulative.output_tokens ?? 0,
                                           read:cumulative.cached_input_tokens ?? cumulative.cache_read_input_tokens ?? 0)
                    } else {
                        last = last + TokenCounts(input:input,output:generated,read:cached)
                    }
                    guard cached <= input, useSingle || !reset else { output.skipped += 1; return }
                    let delta = useSingle ? input : input - previous.input
                    let hit = min(delta, useSingle ? cached : max(0,cached - previous.read))
                    counts = TokenCounts(input:delta-hit, output:useSingle ? generated : generated-previous.output, read:hit)
                } else {
                    guard let u = row.message?.usage, u.valid, let input = u.input_tokens,
                          let generated = u.output_tokens else { output.skipped += 1; return }
                    guard let id = row.message?.id ?? row.uuid else { output.skipped += 1; return }
                    session = row.sessionId ?? session
                    cwd = row.cwd ?? cwd
                    eventModel = modelLabel(row.message?.model,row.model) ?? "未知模型"
                    counts = TokenCounts(input:input, output:generated, read:u.cache_read_input_tokens ?? 0,
                                         write:u.cache_creation_input_tokens ?? 0)
                    key = "a:" + id
                }
                guard counts.total > (output.events[key]?.counts.total ?? 0) else { return }
                output.events[key] = TokenEvent(date:date,tool:tool,session:session,cwd:cwd,model:eventModel,counts:counts)
            }
            var buffer = Data()
            var oversized = false
            while let chunk = try file.read(upToCount: 262144), !chunk.isEmpty {
                var start = chunk.startIndex
                while start < chunk.endIndex {
                    let end = chunk[start...].firstIndex(of: 10) ?? chunk.endIndex
                    if buffer.count + end - start > 16777216 { oversized = true }
                    if !oversized { buffer.append(chunk[start..<end]) }
                    if end < chunk.endIndex {
                        if oversized { output.skipped += 1 } else { consume(buffer) }
                        buffer.removeAll(keepingCapacity: true)
                        oversized = false
                    }
                    start = end + 1
                }
            }
            if let process {
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    if output.events.isEmpty { throw CocoaError(.fileReadCorruptFile) }
                    output.skipped += 1
                    return output
                }
            }
            if !oversized && !buffer.isEmpty { consume(buffer) }
            return output
        }
    }
}
