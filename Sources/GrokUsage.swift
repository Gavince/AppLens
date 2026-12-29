import Foundation

enum GrokUsage {
    private struct ModelCounts: Decodable {
        let inputTokens, outputTokens: Int
        let cachedReadTokens, cacheCreationTokens, totalTokens: Int?
    }

    private struct Turn: Decodable {
        let turnNumber: Int
        let endedAt: String?
        let inputTokens, outputTokens: Int
        let cachedReadTokens, cacheCreationTokens, totalTokens: Int?
        let primaryModelId: String?
        let modelUsage: [String: ModelCounts]?
    }

    private struct Summary: Decodable {
        let inputTokens, outputTokens: Int
        let cachedReadTokens, cacheCreationTokens, totalTokens: Int?
        let primaryModelId: String?
        let modelUsage: [String: ModelCounts]?
    }

    private struct Document: Decodable {
        let sessionId, updatedAt: String?
        let session: Summary?
        let turns: [Turn]?
    }

    private static func parseDate(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = precise.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        return plain.date(from: raw)
    }

    private static func makeCounts(input: Int, output: Int, read: Int, write: Int) -> TokenCounts? {
        guard [input, output, read, write].allSatisfy({ (0...1_000_000_000_000).contains($0) }),
              read <= input else { return nil }
        let counts = TokenCounts(input: input - read, output: output, read: read, write: write)
        return counts.total > 0 ? counts : nil
    }

    private static func workingDirectory(for url: URL) -> String {
        let encoded = url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        guard let decoded = encoded.removingPercentEncoding, decoded.hasPrefix("/") else { return "" }
        return decoded
    }

    static func read(_ url: URL) throws -> (events: [String: TokenEvent], skipped: Int) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 32 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        let doc = try JSONDecoder().decode(Document.self, from: data)
        let sessionID = (doc.sessionId?.isEmpty == false ? doc.sessionId! : url.deletingLastPathComponent().lastPathComponent)
        let session = "grok:" + sessionID
        let cwd = workingDirectory(for: url)
        let fallbackDate = parseDate(doc.updatedAt)
        var events = [String: TokenEvent]()
        var skipped = 0

        if let turns = doc.turns, !turns.isEmpty {
            for turn in turns {
                guard let date = parseDate(turn.endedAt) ?? fallbackDate else { skipped += 1; continue }
                if let byModel = turn.modelUsage, !byModel.isEmpty {
                    for (model, u) in byModel {
                        guard let counts = makeCounts(
                            input: u.inputTokens,
                            output: u.outputTokens,
                            read: u.cachedReadTokens ?? 0,
                            write: u.cacheCreationTokens ?? 0
                        ) else { skipped += 1; continue }
                        let name = model.isEmpty ? (turn.primaryModelId ?? "未知模型") : model
                        events["g:\(sessionID):\(turn.turnNumber):\(name)"] = TokenEvent(
                            date: date,
                            tool: UsageTool.grok.rawValue,
                            session: session,
                            cwd: cwd,
                            model: name,
                            counts: counts
                        )
                    }
                } else {
                    guard let counts = makeCounts(
                        input: turn.inputTokens,
                        output: turn.outputTokens,
                        read: turn.cachedReadTokens ?? 0,
                        write: turn.cacheCreationTokens ?? 0
                    ) else { skipped += 1; continue }
                    let name = turn.primaryModelId?.isEmpty == false ? turn.primaryModelId! : "未知模型"
                    events["g:\(sessionID):\(turn.turnNumber)"] = TokenEvent(
                        date: date,
                        tool: UsageTool.grok.rawValue,
                        session: session,
                        cwd: cwd,
                        model: name,
                        counts: counts
                    )
                }
            }
        } else if let summary = doc.session, let date = fallbackDate {
            if let byModel = summary.modelUsage, !byModel.isEmpty {
                for (model, u) in byModel {
                    guard let counts = makeCounts(
                        input: u.inputTokens,
                        output: u.outputTokens,
                        read: u.cachedReadTokens ?? 0,
                        write: u.cacheCreationTokens ?? 0
                    ) else { skipped += 1; continue }
                    let name = model.isEmpty ? (summary.primaryModelId ?? "未知模型") : model
                    events["g:\(sessionID):session:\(name)"] = TokenEvent(
                        date: date,
                        tool: UsageTool.grok.rawValue,
                        session: session,
                        cwd: cwd,
                        model: name,
                        counts: counts
                    )
                }
            } else if let counts = makeCounts(
                input: summary.inputTokens,
                output: summary.outputTokens,
                read: summary.cachedReadTokens ?? 0,
                write: summary.cacheCreationTokens ?? 0
            ) {
                let name = summary.primaryModelId?.isEmpty == false ? summary.primaryModelId! : "未知模型"
                events["g:\(sessionID):session"] = TokenEvent(
                    date: date,
                    tool: UsageTool.grok.rawValue,
                    session: session,
                    cwd: cwd,
                    model: name,
                    counts: counts
                )
            }
        }

        return (events, skipped)
    }

    static func readDaemonLog(_ url: URL) throws -> (events: [String: TokenEvent], skipped: Int) {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count <= 64 * 1024 * 1024 else { throw CocoaError(.fileReadTooLarge) }
        var events = [String: TokenEvent]()
        var skipped = 0
        let marker = "Setting token details for client token ring"
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false) {
            guard line.contains(marker) else { continue }
            guard let stampEnd = line.firstIndex(of: " "),
                  let date = parseDate(String(line[..<stampEnd])),
                  let input = intField("inputTokens", in: line),
                  let output = intField("outputTokens", in: line),
                  let counts = makeCounts(input: input, output: output,
                                          read: intField("cacheReadTokens", in: line) ?? 0,
                                          write: intField("cacheWriteTokens", in: line) ?? 0) else {
                skipped += 1
                continue
            }
            let model = quotedField("modelName", in: line) ?? "未知模型"
            let stamp = String(line[..<stampEnd])
            events["g:desktop:\(stamp):\(input):\(output):\(counts.read):\(counts.write):\(model)"] = TokenEvent(
                date: date,
                tool: UsageTool.grok.rawValue,
                session: "grok-desktop:daemon",
                cwd: "",
                model: model,
                counts: counts
            )
        }
        return (events, skipped)
    }

    private static func intField(_ name: String, in line: Substring) -> Int? {
        guard let range = line.range(of: name + ": ") else { return nil }
        let digits = line[range.upperBound...].prefix { $0.isNumber }
        return digits.isEmpty ? nil : Int(digits)
    }

    private static func quotedField(_ name: String, in line: Substring) -> String? {
        guard let range = line.range(of: name + ": \"") else { return nil }
        let rest = line[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let value = String(rest[..<end])
        return value.isEmpty ? nil : value
    }
}
