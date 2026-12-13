import SwiftUI
import UniformTypeIdentifiers

enum RechargeSummary {
    static func parse(_ csv:String) throws -> String {
        let invalid = VendorAccount.Issue(reason:"请使用四列 CSV，金额保留至多两位小数，重复订单内容须一致。")
        var lines = csv.trimmingCharacters(in:CharacterSet(charactersIn:"\u{feff}")).split(whereSeparator: \.isNewline)
        guard lines.first == "订单号,币种,金额,状态" else { throw invalid }
        lines.removeFirst()
        var orders = [String:String]()
        var sums = [String:Decimal]()
        var skipped = 0
        for line in lines {
            let fields = line.split(separator:",",omittingEmptySubsequences:false).map { $0.trimmingCharacters(in:.whitespaces) }
            guard fields.count == 4, !fields[0].isEmpty, !fields[3].isEmpty else { throw invalid }
            if fields[3] != "成功" { skipped += 1; continue }
            let currency = fields[1].uppercased()
            guard ["CNY","USD"].contains(currency),
                  fields[2].range(of:#"^[0-9]{1,12}(\.[0-9]{1,2})?$"#,options:.regularExpression) != nil,
                  let amount = Decimal(string:fields[2],locale:Locale(identifier:"en_US_POSIX")), amount > 0 else { throw invalid }
            let value = currency + amount.description
            if let previous = orders[fields[0]] {
                guard previous == value else { throw invalid }
                skipped += 1
                continue
            }
            orders[fields[0]] = value
            sums[currency,default:0] += amount
        }
        let totals = sums.keys.sorted().map { $0 + " " + sums[$0]!.description }
        return (["成功充值 \(orders.count) 次"] + totals + ["跳过 \(skipped) 条"]).joined(separator:" · ")
    }

    static func choose() -> String? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.message = "仅选择该账户的充值流水。UTF-8 CSV 表头为 订单号,币种,金额,状态，示例 A001,CNY,50.00,成功。仅统计成功充值，不扣除退款。"
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do {
            let file = try FileHandle(forReadingFrom:url)
            defer { try? file.close() }
            guard let data = try file.read(upToCount:1048577), data.count <= 1048576,
                  let text = String(data:data,encoding:.utf8) else { return "请选择 1 MiB 以内的 UTF-8 文件。" }
            return try parse(text)
        } catch { return error.localizedDescription }
    }
}
