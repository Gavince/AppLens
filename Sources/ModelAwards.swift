import Foundation

struct ModelAward {
    let title, symbol, reason: String
    static let preference = "showModelAwards"

    struct Sample {
        let name: String
        let total, previous, records, night, projects: Int
        let cache: Double
        let cost: Double?
    }

    static func assign(_ samples: [Sample]) -> [String: ModelAward] {
        let pool = samples.filter { !$0.name.isEmpty && $0.name != "未知模型" && $0.total >= 10000 }
        guard pool.count >= 2 else { return [:] }
        var result = [String: ModelAward]()
        // Compare against all eligible models, even when the winner already has a title.
        func award(_ title: String, _ icon: String, _ reason: String,
                   _ score: (Sample) -> Double?) {
            let values = pool.compactMap { s in score(s).map { (s.name, $0) } }
            guard let best = values.map(\.1).max(), best > 0 else { return }
            let winners = values.filter { $0.1 == best }
            guard winners.count == 1, let name = winners.first?.0, result[name] == nil else { return }
            result[name] = ModelAward(title: title, symbol: icon, reason: reason)
        }
        award("首席牛马","crown.fill","本期 Token 总量第一") { Double($0.total) }
        if pool.compactMap(\.cost).count >= 2 {
            award("性价比之王","diamond.fill","完整计价模型中，每百万 Token 估算成本上限最低") {
                let total = Double($0.total)
                return $0.cost.map { 1 / (1 + $0 / total) }
            }
            award("吞金巨兽","banknote","完整计价模型中，估算总成本上限最高") { $0.cost }
        }
        award("当红炸子鸡","flame.fill","上期至少一万 Token，且本期增幅最高") {
            $0.previous >= 10000 ? Double($0.total) / Double($0.previous) - 1 : nil
        }
        if pool.contains(where: { $0.previous > 0 }) {
            award("黑马新秀","sparkles","上期无记录，本期在这类模型中用量最高") {
                $0.previous == 0 ? Double($0.total) : nil
            }
        }
        award("记忆大师","brain","缓存读取占比最高，且达到 80%") { $0.cache >= 0.8 ? $0.cache : nil }
        award("深夜搭子","moon.fill","本机时间 0–5 点用量最高，且至少一万 Token") {
            $0.night >= 10000 ? Double($0.night) : nil
        }
        award("全能搭档","folder.fill","涉及工作目录最多，至少三个") { $0.projects >= 3 ? Double($0.projects) : nil }
        award("高频选手","bolt.fill","用量记录最多，至少十条") { $0.records >= 10 ? Double($0.records) : nil }
        award("冷宫常客","snowflake","上期至少十万 Token，本期降幅最大且下降至少 80%") {
            guard $0.previous >= 100000 else { return nil }
            let drop = 1 - Double($0.total) / Double($0.previous)
            return drop >= 0.8 ? drop : nil
        }
        return result
    }
}
