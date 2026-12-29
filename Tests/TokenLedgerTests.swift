import Foundation
@main struct TokenLedgerTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        func write(_ file: String, _ text: String) throws {
            let url = root.appendingPathComponent(file)
            try fm.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(text.utf8).write(to:url)
        }
        let header = #"{"type":"session_meta","payload":{"id":"a","cwd":"/work/demo"}}"#
        func event(_ n:Int) -> String {
            #"{"timestamp":"2026-12-12T01:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(n),"cached_input_tokens":20,"output_tokens":10,"reasoning_output_tokens":2}},"rate_limits":{"primary":{"used_percent":25}}}}"#
        }
        let a = [header,event(40),event(40),event(60)].joined(separator:"\n")
        try write(".codex/sessions/a.jsonl",a)
        try write(".codex/archived_sessions/copy.jsonl",a)
        let b = #"{"timestamp":"2026-12-12T01:00:00.123Z","type":"assistant","message":{"id":"b","usage":{"input_tokens":10,"cache_read_input_tokens":2,"cache_creation_input_tokens":8,"output_tokens":5}}}"#
        try write(".claude/projects/b.jsonl",b+"\n"+b)
        var calendar = Calendar(identifier:.gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT:28800)!
        let now = ISO8601DateFormatter().date(from:"2026-12-01T00:30:00Z")!
        precondition(TokenLedger.Period.month.start(now,calendar:calendar) == TokenLedger.Period.today.start(now,calendar:calendar))
        precondition(now.timeIntervalSince(TokenLedger.Period.week.start(now,calendar:calendar)) == 6*86400+30600)
        let reader = TokenLedger.Reader()
        let ledger = reader.scan(home:root)
        let counts = ledger.events.reduce(TokenCounts()) { $0 + $1.counts }
        precondition(counts == TokenCounts(input:50,output:15,read:22,write:8))
        precondition(ledger.events.count == 3 && ledger.windows.first?.used_percent == 25)
        precondition(counts.cost([1,1,1,1]) == 0.000095)
        precondition(ledger.events.first!.belongs(to:"/work") && !ledger.events.first!.belongs(to:"/wor"))
        try write(".codex/sessions/a.jsonl",a+"\n"+event(90))
        precondition(reader.scan(home:root).events.count == 4)
        let extra = #"{"type":"session_meta","payload":{"id":"other","model":"base"}}"#
        let single = #"{"timestamp":"2026-12-12T01:01:00Z","type":"event_msg","payload":{"type":"token_count","info":{"model_name":"model-x","last_token_usage":{"input_tokens":40,"cached_input_tokens":20,"output_tokens":10}}}}"#
        let reset = #"{"timestamp":"2026-12-12T01:02:00Z","type":"event_msg","payload":{"type":"token_count","model":"model-y","info":{"total_token_usage":{"input_tokens":15,"output_tokens":4},"last_token_usage":{"input_tokens":15,"output_tokens":4}}}}"#
        try write(".codex/sessions/other.jsonl",[extra,single,single,event(60),reset,reset].joined(separator:"\n"))
        let added = reader.scan(home:root).events.filter { $0.session == "other" }
        precondition(added.count == 3)
        precondition(added.reduce(0) { $0 + $1.counts.total } == 89)
        precondition(Set(added.map(\.model)) == ["base","model-x","model-y"])
        let spanning = #"{"type":"session_meta","payload":{"id":"spanning","padding":""# + String(repeating: "a", count: 540000) + #""}}"#
        try write(".codex/sessions/boundary.jsonl", "\n" + spanning + "\n" + event(42))
        let boundary = reader.scan(home: root).events.filter { $0.session == "spanning" }
        precondition(boundary.count == 1 && boundary[0].counts.total == 52)
        print("Token ledger fixtures passed")
        if CommandLine.arguments.contains("--local-summary") {
            let local = reader.scan()
            print("Files",local.files,"events",local.events.count,"skipped",local.skipped,"errors",local.errors,"windows",local.windows.count)
        }
    }
}
