import Foundation
import SQLite3
@main struct HarnessUsageTests {
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let dir = root.appendingPathComponent(".dsh/sessions/project")
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:root) }
        let header = #"{"type":"session","id":"s","cwd":"/work/example"}"#
        let row = #"{"type":"assistant/message","time":1735689600000,"seq":1,"data":{"message":{"id":"abc","source":{"model":"deepseek-flash"}},"usage":{"inputTokens":2,"outputTokens":3,"cacheReadTokens":40,"cacheWriteTokens":1,"totalTokens":46}}}"#
        let invalid = row.replacingOccurrences(of:"46",with:"47")
        let a = dir.appendingPathComponent("a.jsonl")
        try [header,row,row,invalid].joined(separator:"\n").write(to:a,atomically:true,encoding:.utf8)
        let reader = TokenLedger.Reader()
        let before = reader.scan(home:root)
        precondition(before.events.count == 1 && before.skipped == 1)
        let event = before.events[0]
        precondition(event.model == "deepseek-flash" && event.belongs(to:"/work"))
        precondition(event.tool == "DeepSeek Harness" && event.counts.total == 46 && event.counts.read == 40)
        precondition(event.date.timeIntervalSince1970 == 1735689600)
        if let zstd = HarnessRecord.zstd {
            let b = dir.appendingPathComponent("b.v4.jsonl.zstd")
            let task = Process()
            task.executableURL = URL(fileURLWithPath:zstd)
            task.arguments = ["-q",a.path,"-o",b.path]
            try task.run()
            task.waitUntilExit()
            precondition(task.terminationStatus == 0)
            let after = reader.scan(home:root)
            precondition(after.files["DeepSeek Harness"] == 2 && after.events.count == 1 && after.skipped == 2)
        }
        let roots = UsageTool.antigravity.roots(home:root)
        for folder in roots {
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            var db:OpaquePointer?
            let path = folder.appendingPathComponent("same.db").path
            precondition(sqlite3_open(path,&db) == SQLITE_OK)
            let sql = """
                CREATE TABLE steps(idx INTEGER,metadata BLOB);
                INSERT INTO steps VALUES (1,x'0A060880E2CFAA064A0C080110021807281448035004');
                INSERT INTO steps VALUES (2,x'4AFF');
                """
            precondition(sqlite3_exec(db,sql,nil,nil,nil) == SQLITE_OK)
            sqlite3_close(db)
        }
        let agy = reader.scan(home:root).events.filter { $0.tool == "Antigravity" }
        precondition(agy.count == 1 && agy[0].counts == TokenCounts(input:2,output:7,read:20))
        let quota = try AntigravityQuota.parse(Data(#"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"name":"Weekly","window":"weekly","remaining_fraction":0.8,"reset_time":"2026-01-01T00:00:00Z"},{"name":"Short","window":"5h","remaining_fraction":2}]}]}}}"#.utf8))
        let buckets = quota.groups[0].buckets
        precondition(buckets[0].fraction == 0.8 && buckets[0].reset != nil && buckets[1].fraction == nil)
        precondition((try? AntigravityQuota.parse(Data("{}".utf8))) == nil)
        let grokDir = root.appendingPathComponent(".grok/sessions/%2Fwork%2Fdemo/sess-1")
        try FileManager.default.createDirectory(at:grokDir,withIntermediateDirectories:true)
        let grokJSON = #"{"sessionId":"sess-1","updatedAt":"2026-12-13T03:52:22.395527+00:00","turns":[{"turnNumber":1,"endedAt":"2026-12-13T02:19:00.401191+00:00","inputTokens":188088,"outputTokens":1067,"cachedReadTokens":1664,"cacheCreationTokens":0,"totalTokens":189155,"primaryModelId":"grok-4.7-build","modelUsage":{"grok-4.7-build":{"inputTokens":188088,"outputTokens":1067,"cachedReadTokens":1664,"cacheCreationTokens":0,"totalTokens":189155}}}]}"#
        try grokJSON.write(to:grokDir.appendingPathComponent("usage.json"),atomically:true,encoding:.utf8)
        let grokEvents = reader.scan(home:root).events.filter { $0.tool == "Grok Build" }
        precondition(grokEvents.count == 1 && grokEvents[0].model == "grok-4.7-build")
        precondition(grokEvents[0].cwd == "/work/demo" && grokEvents[0].counts == TokenCounts(input:186424,output:1067,read:1664))
        let grokQuote = APIProvider.estimate(grokEvents[0].model, grokEvents[0].counts)
        precondition(grokQuote != nil && abs(grokQuote!.lowerBound - 0.380082) < 0.000001)
        print("Harness, Antigravity, and Grok Build usage fixtures passed")
    }
}
