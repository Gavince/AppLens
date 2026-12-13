import Foundation
import SQLite3

// Antigravity stores step accounting in protobuf metadata. The schema is
// version-dependent. Only decode the required fields, never step_payload.
// Field reference: github.com/volobado/antigravity-gemini-usage-widget/blob/main/docs/ARCHITECTURE.md
enum AntigravityUsage {
    enum Invalid: Error { case database, field }
    struct Fields {
        var numbers = [Int:Int]()
        var blobs = [Int:ArraySlice<UInt8>]()
        init(_ bytes:ArraySlice<UInt8>, keep:Set<Int>) throws {
            var i = bytes.startIndex
            func integer() throws -> Int {
                var n = 0
                for shift in stride(from:0,through:56,by:7) {
                    guard i < bytes.endIndex else { throw Invalid.field }
                    let b = bytes[i]
                    i += 1
                    n |= Int(b & 127) << shift
                    if b < 128 { return n }
                }
                throw Invalid.field
            }
            while i < bytes.endIndex {
                let tag = try integer(), key = tag >> 3
                guard key > 0 else { throw Invalid.field }
                switch tag & 7 {
                case 0:
                    let n = try integer()
                    if keep.contains(key) { numbers[key] = n }
                case 1: i += 8
                case 2:
                    let length = try integer()
                    guard length <= bytes.endIndex-i else { throw Invalid.field }
                    if keep.contains(key) { blobs[key] = bytes[i..<(i+length)] }
                    i += length
                case 5: i += 4
                default: throw Invalid.field
                }
                guard i <= bytes.endIndex else { throw Invalid.field }
            }
        }
    }
    static func event(_ data:[UInt8], session:String, names:[Int:String]) throws -> TokenEvent? {
        let step = try Fields(data[...],keep:[1,9])
        guard let raw = step.blobs[9] else { return nil }
        guard let clock = step.blobs[1], let seconds = try Fields(clock,keep:[1]).numbers[1],
              seconds > 0, Double(seconds) < Date().timeIntervalSince1970 + 300 else { throw Invalid.field }
        let u = try Fields(raw,keep:[1,2,3,5,9,10]).numbers
        let input = u[2] ?? 0, output = u[3] ?? 0, cache = u[5] ?? 0
        guard u.values.allSatisfy({ $0 <= 1_000_000_000_000 }) else { throw Invalid.field }
        if let thinking = u[9], let visible = u[10], thinking + visible != output { throw Invalid.field }
        let counts = TokenCounts(input:input,output:output,read:cache)
        guard counts.total > 0 else { return nil }
        let model = u[1].map { names[$0] ?? "Antigravity #\($0)" } ?? "未知模型"
        return TokenEvent(date:Date(timeIntervalSince1970:Double(seconds)),tool:UsageTool.antigravity.rawValue,
                          session:session,cwd:"",model:model,counts:counts)
    }
    static func read(_ url:URL) throws -> (events:[String:TokenEvent],skipped:Int) {
        var db:OpaquePointer?
        let wal = url.path + "-wal"
        let active = ((try? FileManager.default.attributesOfItem(atPath:wal)[.size] as? NSNumber)?.intValue ?? 0) > 0
        let uri = url.absoluteString + (active ? "?mode=ro" : "?mode=ro&immutable=1")
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(uri,&db,SQLITE_OPEN_READONLY | SQLITE_OPEN_URI,nil) == SQLITE_OK else { throw Invalid.database }
        sqlite3_busy_timeout(db,150)
        sqlite3_exec(db,"PRAGMA trusted_schema=OFF",nil,nil,nil)
        func rows(_ sql:String, _ visit:(Int64,[UInt8])->Void) throws {
            var stmt:OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK else { throw Invalid.database }
            while true {
                let code = sqlite3_step(stmt)
                if code == SQLITE_DONE { return }
                guard code == SQLITE_ROW else { throw Invalid.database }
                let size = Int(sqlite3_column_bytes(stmt,1))
                guard size > 0, size <= 2_000_000, let ptr = sqlite3_column_blob(stmt,1) else { continue }
                visit(sqlite3_column_int64(stmt,0), Array(UnsafeRawBufferPointer(start:ptr,count:size)))
            }
        }
        var labels = [Int:Set<String>]()
        try? rows("SELECT idx, data FROM gen_metadata WHERE length(data) <= 2000000 ORDER BY idx DESC LIMIT 64") { _,data in
            guard let outer = try? Fields(data[...],keep:[1]), let raw = outer.blobs[1],
                  let model = try? Fields(raw,keep:[3,19]), let id = model.numbers[3],
                  let bytes = model.blobs[19], bytes.count <= 120, let label = String(bytes:bytes,encoding:.utf8),
                  label.range(of:#"^[a-zA-Z0-9._/()-]+$"#,options:.regularExpression) != nil else { return }
            labels[id,default:[]].insert(label)
        }
        let names = labels.compactMapValues { $0.count == 1 ? $0.first : nil }
        let session = "agy:" + url.deletingPathExtension().lastPathComponent
        var events = [String:TokenEvent](), skipped = 0
        try rows("SELECT idx, metadata FROM steps WHERE length(metadata) BETWEEN 1 AND 2000000") { index,data in
            do {
                if let event = try event(data,session:session,names:names) { events[session + ":" + String(index)] = event }
            } catch { skipped += 1 }
        }
        return (events,skipped)
    }
}
