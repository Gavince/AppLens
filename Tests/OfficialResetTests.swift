import Foundation

@main struct OfficialResetTests {
    static func main() {
        for phrase in [
            "Happy GPT-6.3 Astra day. Reset landed.",
            "Reset lands by 8pm PST. Enjoy.",
            "Global reset tomorrow around 4pm PST. We're so back",
            "My dot just confirmed that the reset is done",
            "Tomorrow, we reset again.",
            "We have reset everyone's limits for gpt-5-codex",
            "Resetting Gemini quota for everyone!",
            "Resetting Gemini quota on AGY for all users",
            "Resetting Gemini quota for all Antigravity users for Thanksgiving!",
            "全员重制，额度已刷新",
        ] {
            precondition(OfficialReset.isAnnouncement(phrase), phrase)
        }
        for phrase in [
            "Speeds are back within target. Go wild.",
            "Increased limits by 50% across the board",
            "the resets hit 3X harder",
            "you can now see your quota remaining in settings",
        ] {
            precondition(!OfficialReset.isAnnouncement(phrase), phrase)
        }

        let landed = #"screen_name\":\"thsottiaux\",\"created_at_ms\":1797034195000,\"display_text_range\":[0,13],\"full_text\":\"Reset landed.\",\"hashtag_entities\":[],\"edit_control\":{\"edit_tweet_ids\":[\"2131602423676641488\"]}"#
        let quoted = #"screen_name\":\"someone\",\"created_at_ms\":1797034195000,\"full_text\":\"Reset landed.\",\"edit_tweet_ids\":[\"9\"]"#
        let other = #"screen_name\":\"thsottiaux\",\"created_at_ms\":1797112208000,\"full_text\":\"Speeds are back within target. Go wild.\",\"edit_tweet_ids\":[\"2131869234397696476\"]"#
        let wrapped = #"screen_name\":\"thsottiaux\",\"created_at_ms\":1797023561000,\"full_text\":\"Global reset tomorrow.\\nWe're so back\",\"edit_tweet_ids\":[\"2127647342405054646\"]"#
        let html = landed + quoted + other + wrapped
        let now = Date(timeIntervalSince1970: 1797129196)
        let notices = OfficialReset.read(html, handle: "thsottiaux", now: now)
        precondition(notices.map(\.id) == ["2131602423676641488", "2127647342405054646"], notices.map(\.id).description)
        precondition(notices[1].text == "Global reset tomorrow.")
        let buried = "Antigravity is growing quickly, just hit 5 million weekly active users\n\nResetting Gemini quota for everyone!\n\nOnce again, thank you"
        precondition(OfficialReset.excerpt(buried) == "Resetting Gemini quota for everyone!")
        precondition(OfficialReset.excerpt("Happy GPT-6.3 Astra day. Reset landed.") == "Reset landed.")
        precondition(OfficialReset.read(html, handle: "_mohansolo", now: now).isEmpty)

        let later = OfficialReset.time("2026-12-13T02:40:00Z")
        let tibo = OfficialReset.prior.filter { $0.handle == "thsottiaux" }.map(\.date)
        let varun = OfficialReset.prior.filter { $0.handle == "_mohansolo" }.map(\.date)
        precondition(OfficialReset.events(tibo).count == 2)
        precondition(OfficialReset.events(varun).count == 3)
        let tiboGap = OfficialReset.medianGap(OfficialReset.events(tibo))!
        let varunGap = OfficialReset.medianGap(OfficialReset.events(varun))!
        precondition(tiboGap > 8 * 86400 && tiboGap < 10 * 86400)
        precondition(varunGap > 4 * 86400 && varunGap < 6 * 86400)
        let suite = "ResetScheduleTests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        var local = Calendar(identifier: .gregorian)
        local.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        func claim(_ iso: String, manual: Bool = false) -> Bool {
            OfficialReset.claimCheck(now: OfficialReset.time(iso), manual: manual,
                                     defaults: prefs, calendar: local)
        }
        precondition(!claim("2026-12-11T23:59:59Z"))
        precondition(claim("2026-12-12T00:00:00Z"))
        precondition(!claim("2026-12-12T00:00:58Z"))
        precondition(claim("2026-12-12T04:00:10Z"))
        precondition(!claim("2026-12-12T05:30:00Z"))
        precondition(claim("2026-12-12T05:30:00Z", manual: true))
        precondition(claim("2026-12-12T09:00:59Z"))
        precondition(!claim("2026-12-12T09:01:00Z"))
        precondition(claim("2026-12-13T00:00:01Z"))
        precondition(claim("2026-12-13T04:00:01Z", manual: true))
        precondition(!claim("2026-12-13T04:00:02Z"))
        precondition(!claim("2026-12-13T10:00:00Z"))

        let landsAt = OfficialReset.time("2026-12-11T21:00:18Z")
        let lands = OfficialReset.moment(text: "Reset lands by 8pm PST. Enjoy.", posted: landsAt)
        precondition(lands.kind == .deadline)
        precondition(abs(lands.at.timeIntervalSince(OfficialReset.time("2026-12-12T04:00:00Z"))) < 60)
        let tomorrow = OfficialReset.moment(text: "Global reset tomorrow around 4pm PST.", posted: OfficialReset.time("2026-12-01T06:13:50Z"))
        precondition(tomorrow.kind == .around)
        precondition(abs(tomorrow.at.timeIntervalSince(OfficialReset.time("2026-12-02T00:00:00Z"))) < 60)
        let started = OfficialReset.moment(text: "Resetting Gemini quota for everyone!", posted: OfficialReset.time("2026-12-05T22:05:13Z"))
        precondition(started.kind == .started && started.at == OfficialReset.time("2026-12-05T22:05:13Z"))

        let kept = OfficialReset.retain([], now: later)
        let tiboNotice = kept.first { $0.handle == "thsottiaux" }
        precondition(tiboNotice?.id == "2131602423676641488")
        precondition(OfficialReset.excerpt(tiboNotice?.text ?? "") == "Reset landed.")
        precondition(OfficialReset.moment(text: tiboNotice?.text ?? "", posted: tiboNotice?.date ?? .distantPast).kind == .started)
        let frontOnly = OfficialReset.read(other, handle: "thsottiaux", now: later)
        precondition(frontOnly.isEmpty)
        precondition(OfficialReset.retain(frontOnly, now: later).contains { $0.id == "2131602423676641488" })
        precondition(!OfficialReset.isPlan("Happy GPT-6.3 Astra day. Reset landed."))
        precondition(!OfficialReset.isPlan("My dot just confirmed that the reset is done"))
        precondition(!OfficialReset.isPlan("We have reset everyone's limits for gpt-5-codex"))
        let tiboPlans = OfficialReset.known.filter { $0.handle == "thsottiaux" }
        let plan = OfficialReset.latestPlan(tiboPlans)
        precondition(plan?.id == "2131494304573215049")
        precondition(OfficialReset.excerpt(plan?.text ?? "") == "Reset lands by 8pm PST.")
        let tiboWave = tiboPlans
        let reset = OfficialReset.resetMoment(tiboWave)
        precondition(reset?.kind == .deadline)
        precondition(abs((reset?.at ?? .distantPast).timeIntervalSince(OfficialReset.time("2026-12-12T04:00:00Z"))) < 60)
        let half = OfficialReset.moment(text:"Reset lands by 8:30pm PST",posted:landsAt)
        precondition(half.at.timeIntervalSince(lands.at) == 1800)
        typealias Forecast = OfficialReset.Forecast
        precondition(Forecast.status(plan,now:landsAt) == .timed(lands.at,deadline:true))
        precondition(Forecast.status(plan,now:lands.at) == .expired)
        precondition(Forecast.status(tiboNotice,now:lands.at.addingTimeInterval(600)) == .completed)
        precondition(Forecast.status(tiboNotice,now:lands.at.addingTimeInterval(90000)) == .idle)
        precondition(Forecast.status(nil,now:landsAt) == .idle)
        precondition((try? OfficialReset.scan("full_text",handle:"thsottiaux",now:landsAt)) == nil)

        let staleNow = OfficialReset.time("2026-12-25T00:13:00Z")
        let landedNotice = OfficialReset.Notice(id:"2131602423676641488", handle:"thsottiaux",
                                                text:"Reset landed.", date:OfficialReset.time("2026-12-12T04:09:55Z"))
        let idleFailed = ResetWatchCopy.row(failed:true, reason:"x.com 暂时限流（HTTP 429），请稍后重试",
                                            lastSuccess:OfficialReset.time("2026-12-18T00:49:44Z"),
                                            notice:landedNotice, now:staleNow)
        precondition(idleFailed.badge == "暂未更新")
        precondition(idleFailed.headline == "暂无新的重置预告")
        precondition(idleFailed.quote == nil)
        precondition(idleFailed.footnote.contains("限流"))
        precondition(idleFailed.footnote.contains("上次成功"))
        let quietFailed = ResetWatchCopy.row(failed:true, reason:"x.com 暂时限流（HTTP 429），请稍后重试",
                                             lastSuccess:OfficialReset.time("2026-12-18T00:49:44Z"),
                                             notice:landedNotice, now:staleNow, includeReason:false)
        precondition(!quietFailed.footnote.contains("限流"))
        precondition(quietFailed.footnote.contains("上次成功"))
        precondition(quietFailed.headline == "暂无新的重置预告")

        let planNotice = OfficialReset.Notice(id:"2131494304573215049", handle:"thsottiaux",
                                              text:"Reset lands by 8pm PST. Enjoy.", date:landsAt)
        let liveFailed = ResetWatchCopy.row(failed:true, reason:"x.com 暂时限流（HTTP 429），请稍后重试",
                                            lastSuccess:landsAt, notice:planNotice, now:landsAt)
        precondition(liveFailed.headline.contains("预计"))
        precondition(liveFailed.quote == "Reset lands by 8pm PST.")
        precondition(liveFailed.footnote.contains("限流"))

        let shared = ResetWatchCopy.sharedFailure([
            "thsottiaux":"x.com 暂时限流（HTTP 429），请稍后重试",
            "_mohansolo":"x.com 暂时限流（HTTP 429），请稍后重试"
        ])
        precondition(shared?.contains("限流") == true)
        precondition(ResetWatchCopy.sharedFailure(["thsottiaux":"超时","_mohansolo":"限流"]) == nil)

        let lastSuccess = OfficialReset.time("2026-12-18T00:49:44Z")
        precondition(ResetWatchCopy.shouldCatchUp(now:staleNow, lastSuccess:lastSuccess, failed:true,
                                                  lastAttempt:nil, cooldown:900))
        precondition(!ResetWatchCopy.shouldCatchUp(now:staleNow, lastSuccess:staleNow.addingTimeInterval(-600),
                                                   failed:false, lastAttempt:nil, cooldown:900))
        precondition(!ResetWatchCopy.shouldCatchUp(now:staleNow, lastSuccess:lastSuccess, failed:true,
                                                   lastAttempt:staleNow.addingTimeInterval(-60), cooldown:900))
        print("Official reset fixtures passed")
    }
}
