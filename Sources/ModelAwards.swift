import Foundation

struct ModelAward {
    let title, symbol, reason: String
    static let preference = "showModelAwards"

    static func known(_ name: String) -> Bool {
        let id = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !["", "未知模型", "unknown", "unknown model", "其他模型"].contains(id)
            && !id.hasPrefix("antigravity #")
    }

    struct Sample {
        let name: String
        let total, previous, records, night, projects: Int
        let cache: Double
        let cost: Double?
        var recentWeek: Int? = nil
    }

    static func displayTitles(_ samples: [Sample]) -> [String: ModelAward] {
        var titles = assign(samples)
        let active = samples.filter { $0.total > 0 && known($0.name) }
        let total = samples.reduce(0.0) { $0 + Double(max(0, $1.total)) }
        let ranked = active.sorted { $0.total > $1.total }
        for row in active where titles[row.name] == nil {
            let share = Double(row.total) / total
            let role: ModelAward
            if row.total < 10000 {
                role = .init(title: "轻量体验", symbol: "leaf.fill", reason: "本期用量不足一万 Token，暂不参与专项评选")
            } else if row.name.lowercased().split(separator: "/").last == "codex-auto-review" {
                role = .init(title: "代码判官", symbol: "checkmark.seal.fill", reason: "Codex 自动代码审查模型")
            } else if ranked.count > 1 && ranked[0].total > row.total && ranked[1].total == row.total {
                role = .init(title: "王牌副手", symbol: "medal.fill", reason: "本期已知模型中 Token 用量排名第二，含并列")
            } else if share >= 0.2 {
                role = .init(title: "核心主力", symbol: "star.fill", reason: "本期 Token 用量占比至少 20%")
            } else if share >= 0.05 {
                role = .init(title: "中坚力量", symbol: "square.stack.3d.up.fill", reason: "本期 Token 用量占比达到 5%，低于 20%")
            } else {
                role = .init(title: "潜力选手", symbol: "leaf.fill", reason: "本期已有用量，Token 占比低于 5%")
            }
            titles[row.name] = role
        }
        return titles
    }

    static func assign(_ samples: [Sample]) -> [String: ModelAward] {
        let pool = samples.filter { known($0.name) && $0.total >= 10000 }
        guard pool.count >= 2 else { return [:] }
        var result = [String: ModelAward]()
        // Compare against all eligible models, even when the winner already has a title.
        func award(_ title: String, _ icon: String, _ reason: String,
                   _ score: (Sample) -> Double?) {
            let values = pool.compactMap { s in score(s).map { (s.name, $0) } }
            guard let best = values.map(\.1).max(), best > 0 else { return }
            let winners = values.filter { $0.1 == best }
            guard winners.count == 1, let name = winners.first?.0 else { return }
            if let first = result[name] {
                result[name] = ModelAward(title:first.title, symbol:first.symbol,
                    reason:first.reason + "\n\(title) · \(reason)")
            } else {
                result[name] = ModelAward(title:title, symbol:icon, reason:reason)
            }
        }
        award("首席牛马","crown.fill","本期 Token 总量第一") { Double($0.total) }
        if pool.compactMap(\.cost).count >= 2 {
            award("性价比之王","diamond.fill","完整计价模型中，每百万 Token 估算成本上限最低") {
                let total = Double($0.total)
                return $0.cost.map { 1 / (1 + $0 / total) }
            }
            award("吞金巨兽","banknote","完整计价模型中，估算总成本上限最高") { $0.cost }
        }
        let window = pool.first?.recentWeek == nil ? "" : "近 7 天对比前 7 天同期 · "
        func current(_ sample: Sample) -> Int { sample.recentWeek ?? sample.total }
        award("当红炸子鸡","flame.fill",window + "上期至少一万 Token，且本期增幅最高") {
            $0.previous >= 10000 && current($0) >= 10000 ? Double(current($0)) / Double($0.previous) - 1 : nil
        }
        if pool.contains(where: { $0.previous > 0 }) {
            award("黑马新秀","sparkles",window + "上期无记录，本期在这类模型中用量最高") {
                $0.previous == 0 && current($0) >= 10000 ? Double(current($0)) : nil
            }
        }
        award("记忆大师","brain","缓存读取占比最高，且达到 80%") { $0.cache >= 0.8 ? $0.cache : nil }
        award("深夜搭子","moon.fill","本机时间 0–5 点用量最高，且至少一万 Token") {
            $0.night >= 10000 ? Double($0.night) : nil
        }
        award("全能搭档","folder.fill","涉及工作目录最多，至少三个") { $0.projects >= 3 ? Double($0.projects) : nil }
        award("高频选手","bolt.fill","用量记录最多，至少十条") { $0.records >= 10 ? Double($0.records) : nil }
        award("冷宫常客","snowflake",window + "上期至少十万 Token，本期降幅最大且下降至少 80%") {
            guard $0.previous >= 100000 else { return nil }
            let drop = 1 - Double(current($0)) / Double($0.previous)
            return drop >= 0.8 ? drop : nil
        }
        return result
    }
}
