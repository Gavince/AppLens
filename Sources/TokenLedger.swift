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

        func scan(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> TokenLedger {
            var result = TokenLedger()
            var merged: [String:TokenEvent] = [:]
            var next: [String:Cache] = [:]
            var pending: [(url: URL, tool: String, size: Int, date: Date, wal: Bool)] = []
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
                    guard grok ? (file.lastPathComponent == "usage.json" || file.lastPathComponent == "daemon.log") : (agy ? file.pathExtension == "db" : (compressed || file.pathExtension == "jsonl")) else { continue }
                    if compressed && HarnessRecord.zstd == nil { result.missingZstd = true; continue }
                    do {
                        let v = try file.resourceValues(forKeys: keys)
                        guard v.isRegularFile == true, v.isSymbolicLink != true,
                              let size = v.fileSize, let date = v.contentModificationDate else { continue }
                        let wal = agy && FileManager.default.fileExists(atPath:file.path + "-wal")
                        if !wal, let hit = cache[file.path], hit.size == size && hit.date == date {
                            next[file.path] = hit
                            absorb(hit.data, tool: tool, into: &result, merged: &merged)
                        } else {
                            pending.append((file, tool, size, date, wal))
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
            let grokLog = home.appendingPathComponent(".grok/agent-host-daemon/daemon.log")
            do {
                let values = try grokLog.resourceValues(forKeys: [.fileSizeKey,.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey])
                if values.isRegularFile == true, values.isSymbolicLink != true,
                   let size = values.fileSize, let date = values.contentModificationDate {
                    if let hit = cache[grokLog.path], hit.size == size && hit.date == date {
                        next[grokLog.path] = hit
                        absorb(hit.data, tool: UsageTool.grok.rawValue, into: &result, merged: &merged)
                    } else {
                        pending.append((grokLog, UsageTool.grok.rawValue, size, date, false))
                    }
                }
            } catch {
                if ![NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains((error as NSError).code) {
                    result.errors += 1
                    result.errorsByTool[UsageTool.grok.rawValue, default:0] += 1
                }
            }
            if !pending.isEmpty {
                let parsed = parsePending(pending)
                for item in parsed {
                    switch item.outcome {
                    case .success(let data):
                        if !item.wal { next[item.url.path] = Cache(size: item.size, date: item.date, data: data) }
                        absorb(data, tool: item.tool, into: &result, merged: &merged)
                    case .failure:
                        result.errors += 1
                        result.errorsByTool[item.tool, default:0] += 1
                    }
                }
            }
            cache = next
            result.events = Self.dedupeGrok(Array(merged.values)).sorted { $0.date < $1.date }
            result.updated = Date()
            return result
        }

        private static func dedupeGrok(_ events: [TokenEvent]) -> [TokenEvent] {
            let recorded = events.filter { $0.tool == UsageTool.grok.rawValue && !$0.session.hasPrefix("grok-desktop:") }
            return events.filter { event in
                guard event.tool == UsageTool.grok.rawValue, event.session.hasPrefix("grok-desktop:") else { return true }
                return !recorded.contains { other in
                    other.counts == event.counts && abs(other.date.timeIntervalSince(event.date)) < 1
                }
            }
        }

        private func absorb(_ data: FileData, tool: String, into result: inout TokenLedger, merged: inout [String:TokenEvent]) {
            result.files[tool, default:0] += 1
            result.skipped += data.skipped
            if data.skipped > 0 { result.skippedByTool[tool, default:0] += data.skipped }
            merged.merge(data.events) { a,b in a.counts.total >= b.counts.total ? a : b }
            if let (time, windows) = data.quota, time > (result.quotaDate ?? .distantPast) {
                result.windows = windows
                result.quotaDate = time
            }
        }

        private struct ParsedFile {
            let url: URL
            let tool: String
            let size: Int
            let date: Date
            let wal: Bool
            let outcome: Result<FileData, Error>
        }

        private func parsePending(_ pending: [(url: URL, tool: String, size: Int, date: Date, wal: Bool)]) -> [ParsedFile] {
            let lock = NSLock()
            var output = Array<ParsedFile?>(repeating: nil, count: pending.count)
            // A cold ledger can contain thousands of files. Bound simultaneous
            // decoders and drain temporary Foundation objects after each file.
            var nextIndex = 0
            DispatchQueue.concurrentPerform(iterations: min(2, pending.count)) { _ in
                while true {
                    lock.lock()
                    guard nextIndex < pending.count else { lock.unlock(); break }
                    let index = nextIndex
                    nextIndex += 1
                    lock.unlock()
                    autoreleasepool {
                        let item = pending[index]
                        let outcome: Result<FileData, Error>
                        do { outcome = .success(try parse(item.url, tool: item.tool)) }
                        catch { outcome = .failure(error) }
                        let parsed = ParsedFile(url: item.url, tool: item.tool, size: item.size, date: item.date, wal: item.wal, outcome: outcome)
                        lock.lock()
                        output[index] = parsed
                        lock.unlock()
                    }
                }
            }
            return output.compactMap { $0 }
        }

        private func parse(_ url: URL, tool: String) throws -> FileData {
            if tool == UsageTool.antigravity.rawValue {
                let result = try AntigravityUsage.read(url)
                return FileData(events:result.events,skipped:result.skipped)
            }
            if tool == UsageTool.grok.rawValue {
                let result = url.lastPathComponent == "daemon.log" ? try GrokUsage.readDaemonLog(url) : try GrokUsage.read(url)
                return FileData(events:result.events,skipped:result.skipped)
            }
            let precise = ISO8601DateFormatter()
            precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let plain = ISO8601DateFormatter()
            let decoder = JSONDecoder()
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
                chunk.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                    guard let base = bytes.baseAddress else { return }
                    var start = 0
                    while start < bytes.count {
                        let newline = memchr(base.advanced(by: start), 10, bytes.count - start)
                        let end = newline.map { base.distance(to: UnsafeRawPointer($0)) } ?? bytes.count
                        let line = chunk[(chunk.startIndex + start)..<(chunk.startIndex + end)]
                        if buffer.count + line.count > 16_777_216 { oversized = true }
                        if !oversized {
                            // Only assemble records that span multiple reads.
                            if buffer.isEmpty && newline != nil {
                                consume(line)
                            } else {
                                buffer.append(line)
                                if newline != nil { consume(buffer) }
                            }
                        }
                        if newline != nil {
                            if oversized { output.skipped += 1 }
                            if !buffer.isEmpty { buffer.removeAll(keepingCapacity: true) }
                            oversized = false
                        }
                        start = end + 1
                    }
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
            if oversized { output.skipped += 1 } else if !buffer.isEmpty { consume(buffer) }
            return output
        }
    }
}
