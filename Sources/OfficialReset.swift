import Foundation
import Combine

enum OfficialReset {
    struct Person: Hashable {
        let name: String
        let handle: String
        let product: String
        static let watched = [
            Person(name: "Tibo", handle: "thsottiaux", product: "Codex"),
            Person(name: "Varun Mohan", handle: "_mohansolo", product: "Antigravity"),
        ]
    }

    struct Notice: Codable, Equatable, Identifiable {
        let id: String
        let handle: String
        let text: String
        let date: Date
        var link: URL { URL(string: "https://x.com/\(handle)/status/\(id)")! }
    }

    struct Mark: Codable, Equatable, Identifiable {
        let id: String
        let handle: String
        let date: Date
    }

    static let memory: TimeInterval = 14 * 24 * 3600
    static let active: TimeInterval = 72 * 3600
    static let historyMemory: TimeInterval = 180 * 24 * 3600
    static let cluster: TimeInterval = 36 * 3600
    static let quiet: TimeInterval = 6 * 3600
    static let hot: TimeInterval = 45 * 60

    /// Verified announcement times. Posts inside one 36-hour wave count as a single reset.
    static let prior: [Mark] = [
        Mark(id: "2125851902009311306", handle: "_mohansolo", date: time("2026-11-26T07:19:24Z")),
        Mark(id: "2127648858826223888", handle: "_mohansolo", date: time("2026-12-01T06:19:52Z")),
        Mark(id: "2129336314948681895", handle: "_mohansolo", date: time("2026-12-05T22:05:13Z")),
        Mark(id: "2127647342405054646", handle: "thsottiaux", date: time("2026-12-01T06:13:50Z")),
        Mark(id: "2127987172976529572", handle: "thsottiaux", date: time("2026-12-02T04:44:12Z")),
        Mark(id: "2128395632465576043", handle: "thsottiaux", date: time("2026-12-03T07:47:17Z")),
        Mark(id: "2131494304573215049", handle: "thsottiaux", date: time("2026-12-11T21:00:18Z")),
        Mark(id: "2131602423676641488", handle: "thsottiaux", date: time("2026-12-12T04:09:55Z")),
    ]

    /// The public profile only keeps the front posts, so a reset can scroll off within a day.
    /// These verified texts stay visible until they age out of the 14-day window.
    static let known: [Notice] = [
        Notice(id: "2125851902009311306", handle: "_mohansolo", text: "Resetting Gemini quota for all Antigravity users for Thanksgiving!", date: time("2026-11-26T07:19:24Z")),
        Notice(id: "2127648858826223888", handle: "_mohansolo", text: "Resetting Gemini quota on AGY for all users", date: time("2026-12-01T06:19:52Z")),
        Notice(id: "2129336314948681895", handle: "_mohansolo", text: "Resetting Gemini quota for everyone!", date: time("2026-12-05T22:05:13Z")),
        Notice(id: "2127647342405054646", handle: "thsottiaux", text: "Global reset tomorrow around 4pm PST. We're so back", date: time("2026-12-01T06:13:50Z")),
        Notice(id: "2127987172976529572", handle: "thsottiaux", text: "Took a while longer to propagate, but all done. Tomorrow, we reset again. Will just say that it will by by EOD and not a specific time to give a little more flexibility.", date: time("2026-12-02T04:44:12Z")),
        Notice(id: "2128395632465576043", handle: "thsottiaux", text: "My dot just confirmed that the reset is done", date: time("2026-12-03T07:47:17Z")),
        Notice(id: "2131494304573215049", handle: "thsottiaux", text: "Two reasons to celebrate. Reset lands by 8pm PST. Enjoy.", date: time("2026-12-11T21:00:18Z")),
        Notice(id: "2131602423676641488", handle: "thsottiaux", text: "Happy GPT-6.3 Astra day. Reset landed.", date: time("2026-12-12T04:09:55Z")),
    ]

    /// Keeps a verified announcement after it leaves the front of the profile.
    static func retain(_ live: [Notice], now: Date = Date()) -> [Notice] {
        var merged: [String: Notice] = [:]
        for notice in live { merged[notice.id] = notice }
        for seed in known where merged[seed.id] == nil { merged[seed.id] = seed }
        return merged.values.filter { now.timeIntervalSince($0.date) <= memory && $0.date <= now.addingTimeInterval(3600) }.sorted { $0.date > $1.date }
    }

    static func isAnnouncement(_ text: String) -> Bool {
        let folded = text.lowercased()
        for phrase in ["全员重制", "全员重置", "全体重置", "重制计划",
                       "reset landed", "reset lands", "global reset", "reset is done",
                       "we reset again", "reset everyone", "resetting gemini quota"] {
            if folded.contains(phrase) { return true }
        }
        return false
    }

    /// A post that schedules a reset. "Reset landed" and "reset is done" are completions, not plans.
    static func isPlan(_ text: String) -> Bool {
        let folded = text.lowercased()
        if folded.contains("reset lands") || folded.contains("global reset") || folded.contains("we reset again") { return true }
        if folded.contains("tomorrow") || folded.contains("明天") || folded.contains("eod") { return true }
        if pacificClock(folded) != nil { return true }
        if folded.contains("resetting gemini quota") { return true }
        for phrase in ["全员重制", "全员重置", "全体重置", "重制计划"] where folded.contains(phrase) { return true }
        return false
    }

    enum Forecast: Equatable {
        case idle, pending, running, completed, expired
        case timed(Date, deadline: Bool)

        static func status(_ notice:Notice?, now:Date) -> Self {
            guard let notice, notice.date <= now else { return .idle }
            let text = notice.text.lowercased()
            let age = now.timeIntervalSince(notice.date)
            if ["reset landed","reset is done","we have reset","已刷新","已重置"].contains(where:text.contains) {
                return age < 86400 ? .completed : .idle
            }
            let moment = OfficialReset.moment(text:text, posted:notice.date)
            switch moment.kind {
            case .around, .deadline:
                guard moment.at > notice.date else { return .idle }
                if moment.at <= now { return now.timeIntervalSince(moment.at) < 86400 ? .expired : .idle }
                return .timed(moment.at,deadline:moment.kind == .deadline)
            case .started: return age < 6*3600 ? .running : .idle
            case .nextDay: return age < 48*3600 ? .pending : .idle
            case .unstated: return age < 86400 ? .pending : .idle
            }
        }
    }

    /// Newest post that states a plan. Completion posts are left out.
    static func latestPlan(_ notices: [Notice]) -> Notice? {
        notices.filter { isPlan($0.text) }.max { $0.date < $1.date }
    }

    /// The sentence that says a reset is happening, skipping the surrounding update.
    static func excerpt(_ text: String) -> String {
        let paragraphs = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let source = paragraphs.first(where: isAnnouncement) ?? text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = source.components(separatedBy: ". ")
        guard pieces.count > 1, let hit = pieces.first(where: { isAnnouncement($0) || isAnnouncement($0 + ".") }) else {
            return source
        }
        var line = hit.trimmingCharacters(in: .whitespaces)
        if line.last.map({ ".!?。".contains($0) }) != true { line += "." }
        return line
    }

    struct Moment: Equatable {
        enum Kind: Equatable { case started, deadline, around, nextDay, unstated }
        let at: Date
        let kind: Kind
    }

    /// Separates the post time from the time the post says the reset happens.
    static func moment(text: String, posted: Date) -> Moment {
        let folded = text.lowercased()
        if let clock = pacificClock(folded) {
            let tomorrow = folded.contains("tomorrow") || folded.contains("明天")
            return Moment(at: pacific(posted, days: tomorrow ? 1 : 0, clock: clock), kind: folded.contains("by ") ? .deadline : .around)
        }
        if folded.contains("tomorrow") || folded.contains("明天") || folded.contains("eod") {
            let next = Calendar.current.date(byAdding: .day, value: 1, to: posted) ?? posted
            return Moment(at: next, kind: .nextDay)
        }
        if folded.contains("landed") || folded.contains("is done") || folded.contains("resetting") || folded.contains("we have reset") {
            return Moment(at: posted, kind: .started)
        }
        return Moment(at: posted, kind: .unstated)
    }

    /// The reset clock named in a wave. A later “landed” post does not replace an earlier “by 8pm PST”.
    static func resetMoment(_ notices: [Notice]) -> Moment? {
        let sorted = notices.sorted { $0.date > $1.date }
        guard let latest = sorted.first else { return nil }
        let wave = sorted.filter { latest.date.timeIntervalSince($0.date) < cluster }
        let moments = wave.map { moment(text: $0.text, posted: $0.date) }
        if let timed = moments.first(where: { $0.kind == .deadline || $0.kind == .around }) { return timed }
        if let named = moments.first(where: { $0.kind == .nextDay }) { return named }
        return moments.first
    }

    private struct Clock {
        let hour, minute:Int
        let zone:TimeZone
    }

    private static func pacificClock(_ text:String) -> Clock? {
        guard let match = text.firstMatch(of: #/(?:^|[^\d:])(\d{1,2})(?::([0-5]\d))?\s*(am|pm)\s*(pst|pdt|pt|pacific)\b/#),
              let hour = Int(match.1), (1...12).contains(hour) else { return nil }
        let zone:TimeZone?
        switch match.4 {
        case "pst": zone = TimeZone(secondsFromGMT:-8*3600)
        case "pdt": zone = TimeZone(secondsFromGMT:-7*3600)
        default: zone = TimeZone(identifier:"America/Los_Angeles")
        }
        guard let zone else { return nil }
        return Clock(hour:hour%12 + (match.3 == "pm" ? 12 : 0),minute:Int(match.2 ?? "0") ?? 0,zone:zone)
    }

    private static func pacific(_ posted: Date, days: Int, clock: Clock) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = clock.zone
        let day = calendar.date(byAdding: .day, value: days, to: posted) ?? posted
        var parts = calendar.dateComponents([.year, .month, .day], from: day)
        parts.hour = clock.hour
        parts.minute = clock.minute
        return calendar.date(from: parts) ?? posted
    }

    static func time(_ iso: String) -> Date {
        let clock = ISO8601DateFormatter()
        clock.formatOptions = [.withInternetDateTime]
        return clock.date(from: iso) ?? .distantPast
    }

    /// Collapses follow-up posts from the same wave. The date kept is when that wave last posted.
    static func events(_ dates: [Date]) -> [Date] {
        let sorted = dates.sorted()
        guard var previous = sorted.first else { return [] }
        var latest = previous
        var out: [Date] = []
        for date in sorted.dropFirst() {
            if date.timeIntervalSince(previous) < cluster {
                previous = date
                latest = date
                continue
            }
            out.append(latest)
            previous = date
            latest = date
        }
        out.append(latest)
        return out
    }

    static func medianGap(_ events: [Date]) -> TimeInterval? {
        guard events.count >= 2 else { return nil }
        let gaps = zip(events, events.dropFirst()).map { $1.timeIntervalSince($0) }.sorted()
        let mid = gaps.count / 2
        return gaps.count.isMultiple(of: 2) ? (gaps[mid - 1] + gaps[mid]) / 2 : gaps[mid]
    }

    /// Hot polling starts at 75% of the usual gap and stops after twice that gap.
    static func spacing(for dates: [Date], now: Date) -> TimeInterval {
        let points = events(dates)
        guard let gap = medianGap(points), let last = points.last else { return quiet }
        let since = now.timeIntervalSince(last)
        return since >= gap * 0.75 && since <= gap * 2 ? hot : quiet
    }

    static func due(groups: [[Date]], now: Date, lastAttempt: Date) -> Bool {
        if lastAttempt == .distantPast { return true }
        let spacing = groups.map { Self.spacing(for: $0, now: now) }.min() ?? quiet
        return now.timeIntervalSince(lastAttempt) >= spacing
    }

    static func phrase(dates: [Date], now: Date) -> String {
        let points = events(dates)
        guard let gap = medianGap(points), let last = points.last else { return "每 6 小时自动检测" }
        let days = max(1, Int((gap / 86400).rounded()))
        let since = now.timeIntervalSince(last)
        if since >= gap * 0.75 && since <= gap * 2 { return "历史间隔约 \(days) 天，已到检测窗口" }
        if since < gap * 0.75 {
            let window = last.addingTimeInterval(gap * 0.75)
            return "历史间隔约 \(days) 天，窗口约 " + window.formatted(.dateTime.month().day())
        }
        return "历史间隔约 \(days) 天，每 6 小时自动检测"
    }

    /// Posts still present on the public profile. Quoted posts from other accounts are skipped.
    static func read(_ html: String, handle: String, now: Date = Date()) -> [Notice] {
        (try? scan(html, handle:handle, now:now)) ?? []
    }

    static func scan(_ html:String, handle:String, now:Date) throws -> [Notice] {
        let marker = #"full_text\":\""#
        var notices: [Notice] = []
        var seen = Set<String>()
        var search = html.startIndex
        while let hit = html.range(of: marker, range: search..<html.endIndex) {
            guard let text = decodeField(html, from: hit.upperBound) else {
                search = hit.upperBound
                continue
            }
            let lookback = html.index(hit.lowerBound, offsetBy: -2500, limitedBy: html.startIndex) ?? html.startIndex
            let author = lastToken(#"screen_name\":\""#, in: html, range: lookback..<hit.lowerBound)
            let stamp = lastToken(#"created_at_ms\":"#, in: html, range: lookback..<hit.lowerBound)
            let ahead = html.index(hit.upperBound, offsetBy: 600, limitedBy: html.endIndex) ?? html.endIndex
            let id = firstToken(#"edit_tweet_ids\":[\""#, in: html, range: hit.upperBound..<ahead)
            search = hit.upperBound
            guard author == handle, let id, seen.insert(id).inserted,
                  let ms = Double(stamp ?? ""), (1_577_836_800_000...4_102_444_800_000).contains(ms) else { continue }
            let date = Date(timeIntervalSince1970: ms / 1000)
            guard date <= now.addingTimeInterval(3600), now.timeIntervalSince(date) <= memory,
                  isAnnouncement(text) else { continue }
            notices.append(Notice(id: id, handle: handle, text: String(excerpt(text).prefix(180)), date: date))
        }
        guard !seen.isEmpty else { throw URLError(.cannotParseResponse) }
        return notices.sorted { $0.date > $1.date }
    }

    private static func decodeField(_ html: String, from start: String.Index) -> String? {
        var index = start
        var out = ""
        while index < html.endIndex {
            if html[index] == "\\" {
                let next = html.index(after: index)
                guard next < html.endIndex else { return nil }
                if html[next] == "\\" {
                    let third = html.index(after: next)
                    guard third < html.endIndex else { return nil }
                    if html[third] == "n" {
                        out.append("\n")
                        index = html.index(after: third)
                    } else if html[third] == "\"" {
                        out.append("\"")
                        index = html.index(after: third)
                    } else {
                        out.append("\\")
                        index = third
                    }
                } else if html[next] == "\"" {
                    let after = html.index(after: next)
                    if after < html.endIndex, html[after] == "," { return out }
                    out.append("\"")
                    index = after
                } else if html[next] == "n" {
                    out.append("\n")
                    index = html.index(after: next)
                } else {
                    out.append(html[next])
                    index = html.index(after: next)
                }
            } else {
                out.append(html[index])
                index = html.index(after: index)
            }
            if out.count > 2000 { return nil }
        }
        return nil
    }

    private static func lastToken(_ marker: String, in html: String, range: Range<String.Index>) -> String? {
        var found: String?
        var search = range.lowerBound
        while let hit = html.range(of: marker, range: search..<range.upperBound) {
            found = token(html, from: hit.upperBound)
            search = hit.upperBound
        }
        return found
    }

    private static func firstToken(_ marker: String, in html: String, range: Range<String.Index>) -> String? {
        guard let hit = html.range(of: marker, range: range) else { return nil }
        return token(html, from: hit.upperBound)
    }

    private static func token(_ html: String, from start: String.Index) -> String? {
        var index = start
        var out = ""
        while index < html.endIndex, html[index].isLetter || html[index].isNumber || html[index] == "_" {
            out.append(html[index])
            index = html.index(after: index)
        }
        return out.isEmpty ? nil : out
    }
}

@MainActor final class ResetWatch: ObservableObject {
    static let shared = ResetWatch()
    @Published private(set) var notices: [OfficialReset.Notice] = []
    @Published private(set) var failures: [String: String] = [:]
    @Published private(set) var loading = false
    @Published private(set) var lastSuccess: [String:Date] = [:]
    private var marks: [OfficialReset.Mark] = []
    private var attempted = Date.distantPast
    private var timer: Timer?
    private let defaults: UserDefaults
    private let session: URLSession
    private let redirect = StayOnX()

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        lastSuccess = defaults.dictionary(forKey:"resetLastSuccess") as? [String:Date] ?? [:]
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 20
        session = URLSession(configuration: config, delegate: redirect, delegateQueue: nil)
        let stored = defaults.data(forKey: "officialResetNotices").flatMap { try? JSONDecoder().decode([OfficialReset.Notice].self, from: $0) } ?? []
        notices = OfficialReset.retain(stored)
        var saved = (defaults.data(forKey: "officialResetMarks").flatMap { try? JSONDecoder().decode([OfficialReset.Mark].self, from: $0) }) ?? []
        for seed in OfficialReset.prior where !saved.contains(where: { $0.id == seed.id }) { saved.append(seed) }
        let cutoff = Date().addingTimeInterval(-OfficialReset.historyMemory)
        marks = saved.filter { $0.date >= cutoff }
    }

    func start() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refreshIfDue() }
        }
        Task { await refreshIfDue() }
    }

    func phrase(for handle: String, now: Date = Date()) -> String {
        OfficialReset.phrase(dates: marks.filter { $0.handle == handle }.map(\.date), now: now)
    }

    func latest(_ person:OfficialReset.Person, now:Date) -> OfficialReset.Notice? {
        notices.first { $0.handle == person.handle && $0.date <= now }
    }

    func refreshIfDue() async {
        if Date().timeIntervalSince(attempted) >= 900 { await refresh(force:true) }
        else if !loading { remind(now:Date(),newIDs:[]) }
    }

    func refresh(force: Bool = false) async {
        guard !loading, force || Date().timeIntervalSince(attempted) >= 900 else { return }
        loading = true
        attempted = Date()
        let known = Set(notices.map(\.id))
        defer { loading = false }
        var merged = Dictionary(uniqueKeysWithValues: notices.map { ($0.id, $0) })
        var errors: [String: String] = [:]
        for person in OfficialReset.Person.watched {
            do {
                let results = try OfficialReset.scan(await page(person.handle),handle:person.handle,now:Date())
                lastSuccess[person.handle] = Date()
                for notice in results {
                    merged[notice.id] = notice
                    if !marks.contains(where: { $0.id == notice.id }) {
                        marks.append(OfficialReset.Mark(id: notice.id, handle: notice.handle, date: notice.date))
                    }
                }
            } catch {
                errors[person.handle] = describe(error)
            }
        }
        let now = Date()
        notices = OfficialReset.retain(Array(merged.values), now: now)
        failures = errors
        defaults.set(try? JSONEncoder().encode(notices), forKey: "officialResetNotices")
        defaults.set(try? JSONEncoder().encode(marks), forKey: "officialResetMarks")
        defaults.set(lastSuccess,forKey:"resetLastSuccess")
        remind(now:now,newIDs:Set(notices.map(\.id)).subtracting(known))
    }

    private func remind(now:Date,newIDs:Set<String>) {
        for person in OfficialReset.Person.watched {
            guard failures[person.handle] == nil, let success = lastSuccess[person.handle],
                  now.timeIntervalSince(success) < 1800, let n = latest(person,now:now) else { continue }
            let status = OfficialReset.Forecast.status(n,now:now)
            let key = "resetReminder." + person.handle
            var stage = "new"
            var message = "已发布重置公告，具体时间未明确。"
            switch status {
            case .timed(let date,let deadline):
                let remaining = date.timeIntervalSince(now)
                if remaining <= 1800 { stage = "30" }
                else if remaining <= 3600 { stage = "60" }
                let label = deadline ? "预计截止" : "预计重置"
                message = label + " " + date.formatted() + "，还剩约 " + String(Int(ceil(remaining/60))) + " 分钟。"
            case .running: message = "已宣布开始重置。"
            case .pending: break
            default: continue
            }
            guard stage != "new" || newIDs.contains(n.id),
                  defaults.string(forKey:key) != n.id + stage else { continue }
            defaults.set(n.id + stage,forKey:key)
            ResetAlert.send("MacLens · " + person.product + " 额度重置预告",message)
        }
    }

    private func describe(_ error: Error) -> String {
        if let issue = error as? VendorAccount.Issue { return issue.reason }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorTimedOut:
                return "连接 x.com 超时（请检查系统代理）"
            case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateUntrusted,
                 NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost, NSURLErrorNotConnectedToInternet:
                return "无法连接 x.com（请检查系统代理或网络）"
            default:
                break
            }
        }
        return "暂时无法读取公开主页（请检查代理或稍后重试）"
    }

    private func page(_ handle: String) async throws -> String {
        let urls = [
            "https://x.com/\(handle)",
            "https://syndication.twitter.com/srv/timeline-profile/screen-name/\(handle)"
        ].compactMap(URL.init(string:))
        var lastError: Error = URLError(.badServerResponse)
        for url in urls {
            do {
                var request = URLRequest(url: url)
                request.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)", forHTTPHeaderField: "User-Agent")
                request.timeoutInterval = 12
                let (data, response) = try await session.data(for: request)
                let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                if code == 429 || code == 403 {
                    lastError = VendorAccount.Issue(reason: "x.com 暂时限流（HTTP \(code)），请稍后重试")
                    continue
                }
                guard code == 200,
                      data.count <= 3_000_000,
                      let html = String(data: data, encoding: .utf8),
                      html.contains("full_text") else {
                    lastError = VendorAccount.Issue(reason: "公开主页未返回推文内容，请直接打开主页查看")
                    continue
                }
                return html
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}

enum ResetAlert {
    static var send: (String, String) -> Void = { _, _ in }
}

private final class StayOnX: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        let host = request.url?.host?.lowercased() ?? ""
        completionHandler(host == "x.com" || host == "twitter.com" || host.hasSuffix(".x.com") || host.hasSuffix(".twitter.com") ? request : nil)
    }
}
