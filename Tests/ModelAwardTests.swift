import Foundation

@main struct ModelAwardTests {
    static func main() {
        func sample(_ name: String, _ total: Int, previous: Int = 0, cost: Double? = nil,
                    cache: Double = 0, night: Int = 0, projects: Int = 0, records: Int = 1) -> ModelAward.Sample {
            .init(name: name, total: total, previous: previous, records: records,
                  night: night, projects: projects, cache: cache, cost: cost)
        }
        let top = sample("A", 500000)
        let other = sample("B", 100000)
        precondition(ModelAward.assign([top, sample("B", 9999)]).isEmpty)
        precondition(ModelAward.assign([top, sample("未知模型", 600000)]).isEmpty)
        precondition(ModelAward.assign([top, sample("B", 500000)]).isEmpty)
        precondition(ModelAward.assign([top, sample("B", 100000, cost: 1)])["B"] == nil)
        let cases: [(ModelAward.Sample, String)] = [
            (sample("B", 100000, previous: 20000), "当红炸子鸡"),
            (sample("B", 100000, previous: 600000), "冷宫常客"),
            (sample("B", 100000, cache: 0.91), "记忆大师"),
            (sample("B", 100000, night: 12000), "深夜搭子"),
            (sample("B", 100000, projects: 4), "全能搭档"),
            (sample("B", 100000, records: 15), "高频选手")
        ]
        for (entry, title) in cases {
            precondition(ModelAward.assign([entry, top])["B"]?.title == title)
        }
        let priced = [top, sample("B", 100000, cost: 1), sample("C", 50000, cost: 5)]
        let titles = ModelAward.assign(priced)
        precondition(titles["A"]?.title == "首席牛马")
        precondition(titles["B"]?.title == "性价比之王")
        precondition(titles["C"]?.title == "吞金巨兽")
        precondition(titles.mapValues(\.title) == ModelAward.assign(priced.reversed()).mapValues(\.title))
        precondition(ModelAward.assign([sample("A",500000,previous:500000),other])["B"]?.title == "黑马新秀")
        let examples = [top, sample("gemini-4-neon", 210000), sample("codex-auto-review", 60000),
                        sample("gemini-4-hydrogen-tiered-high", 57000), sample("small", 1), sample("zero", 0)]
        let roles = ModelAward.displayTitles(examples)
        precondition(roles["A"]?.title == "首席牛马")
        precondition(roles["gemini-4-neon"]?.title == "王牌副手")
        precondition(roles["codex-auto-review"]?.title == "代码判官")
        precondition(roles["gemini-4-hydrogen-tiered-high"]?.title == "中坚力量")
        precondition(roles["small"]?.title == "轻量体验" && roles["zero"] == nil)
        precondition(roles.mapValues(\.title) == ModelAward.displayTitles(examples.reversed()).mapValues(\.title))
        let hidden = ModelAward.displayTitles([top, other, sample("Antigravity #1427", 900000)])
        precondition(hidden["Antigravity #1427"] == nil && hidden["A"]?.title == "首席牛马")
        precondition(ModelAward.displayTitles([top, sample("tiny", 1)])["tiny"]?.title == "轻量体验")
        let multi = ModelAward.assign([sample("A",500000,cache:0.97),other])
        precondition(multi["A"]?.reason.contains("记忆大师") == true)
        print("ModelAwardTests passed")
    }
}
