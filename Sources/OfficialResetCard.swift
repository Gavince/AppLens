import SwiftUI

struct ResetWatchCard: View {
    @ObservedObject private var watch = ResetWatch.shared

    var body: some View {
        SurfaceCard(padding: T.Space.card) {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader("额度重置预告", icon: "arrow.triangle.2.circlepath", color: T.blue) {
                    if watch.failures.isEmpty, let date = watch.lastSuccess.values.min() {
                        Text("检测于 " + stamp(date)).font(.caption).foregroundStyle(T.text2)
                    }
                    if watch.loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { Task { await watch.refresh(force:true) } } label: {
                            Image(systemName:"arrow.clockwise").foregroundStyle(T.text2)
                        }.buttonStyle(.borderless).help("检测官方临时重置公告")
                    }
                }
                ForEach(Array(OfficialReset.Person.watched.enumerated()),id:\.element.handle) { index, person in
                    if index > 0 { Divider() }
                    TimelineView(.periodic(from:.now,by:1)) { clock in
                        row(person,now:clock.date)
                    }
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
        }.task { await watch.refreshIfDue() }
    }

    private func stamp(_ date:Date) -> String {
        date.formatted(.dateTime.month().day().hour().minute())
    }

    private func presentation(_ status:OfficialReset.Forecast, now:Date) -> (String,Color,String) {
        switch status {
        case .idle: return ("暂无预告",.secondary,"暂无新的重置时间")
        case .pending: return ("已发预告",.blue,"具体时间待确认")
        case .completed: return ("已宣布完成",.green,"官方已确认本次重置")
        case .expired: return ("预计时间已过",.secondary,"等待官方确认")
        case .running: return ("正在重置",.purple,"官方已宣布开始重置")
        case .timed(let date,let deadline):
            let seconds = date.timeIntervalSince(now)
            let text = "预计 " + stamp(date) + (deadline ? " 前" : " 左右")
            if seconds <= 3600 { return ("临近重置",.red,text) }
            if seconds <= 10800 { return ("即将重置",.orange,text) }
            return ("已发预告",.blue,text)
        }
    }

    private func row(_ person:OfficialReset.Person, now:Date) -> some View {
        let notice = watch.latest(person,now:now)
        let status = OfficialReset.Forecast.status(notice,now:now)
        let (label,color,summary) = presentation(status,now:now)
        let identity: AccountIdentity = person.product == "Codex" ? .codex : .antigravity
        let failed = watch.failures[person.handle] != nil
        return VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                identity.icon(size:22).accessibilityHidden(true)
                Text(person.product).font(.headline)
                Text(failed ? "暂不可达" : label).font(.caption.bold())
                    .foregroundStyle(failed ? Color.orange : color)
                    .padding(.horizontal,7).padding(.vertical,3)
                    .background((failed ? Color.orange : color).opacity(0.10),in:Capsule())
                Spacer()
                if failed, let profileURL = URL(string:"https://x.com/\(person.handle)") {
                    Link("主页 ↗",destination:profileURL).font(.caption)
                }
                if let notice { Link("原文 ↗",destination:notice.link).font(.caption) }
                else if !failed, let url = URL(string:"https://x.com/\(person.handle)") { Link("主页 ↗",destination:url).font(.caption) }
            }
            HStack {
                Text(summary)
                    .font(.callout.weight(.semibold))
                Spacer()
                if case .timed(let date,let deadline) = status {
                    let s = Int(ceil(date.timeIntervalSince(now)))
                    VStack(alignment:.trailing,spacing:1) {
                        Text(String(format:"%02d:%02d:%02d",s/3600,s/60%60,s%60))
                            .font(.system(size:20,weight:.bold,design:.rounded)).monospacedDigit().foregroundStyle(color)
                        Text(deadline ? "距预计截止时间" : "距预计重置时间").font(.caption2).foregroundStyle(T.text2)
                    }
                }
            }
            if let notice {
                let quote = OfficialReset.excerpt(notice.text)
                Text(quote).font(.callout).lineLimit(2).help(quote).textSelection(.enabled)
                Text((status == .idle ? "历史公告 · " : "") + person.name + " · " + stamp(notice.date))
                    .font(.caption).foregroundStyle(T.text2)
            }
            if let reason = watch.failures[person.handle] {
                let tail = watch.lastSuccess[person.handle].map { " · 上次成功 " + stamp($0) } ?? ""
                Text(reason + tail)
                    .font(.caption).foregroundStyle(T.amber)
            }
        }
    }
}
