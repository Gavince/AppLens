import SwiftUI

struct ResetWatchCard: View {
    @ObservedObject private var watch = ResetWatch.shared

    var body: some View {
        SurfaceCard(padding: T.Space.card) {
            VStack(alignment: .leading, spacing: 14) {
                CardHeader("额度重置预告", icon: "arrow.triangle.2.circlepath", color: T.blue) {
                    Text(OfficialReset.scheduleText).font(.caption).foregroundStyle(T.text2)
                        .help("每天按本机时间检测。若错过时段，或上次失败，会在冷却后补查。")
                    if watch.loading {
                        ProgressView().controlSize(.small)
                    } else {
                        Button { Task { await watch.refresh(force:true) } } label: {
                            Image(systemName:"arrow.clockwise").foregroundStyle(T.text2)
                        }.buttonStyle(.borderless).help("手动检测重置预告")
                    }
                }
                if let shared = ResetWatchCopy.sharedFailure(watch.failures) {
                    Text("这次没读到公开主页：" + shared + "。下面是上次成功读到的内容。")
                        .font(.caption)
                        .foregroundStyle(T.amber)
                        .fixedSize(horizontal: false, vertical: true)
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

    private func tint(_ name: String) -> Color {
        switch name {
        case "blue": return .blue
        case "green": return .green
        case "purple": return .purple
        case "red": return .red
        case "orange": return .orange
        default: return .secondary
        }
    }

    private func row(_ person:OfficialReset.Person, now:Date) -> some View {
        let notice = watch.latest(person,now:now)
        let status = OfficialReset.Forecast.status(notice,now:now)
        let failed = watch.failures[person.handle] != nil
        let shared = ResetWatchCopy.sharedFailure(watch.failures) != nil
        let copy = ResetWatchCopy.row(failed: failed, reason: watch.failures[person.handle],
                                      lastSuccess: watch.lastSuccess[person.handle], notice: notice, now: now,
                                      includeReason: !shared)
        let identity: AccountIdentity = person.product == "Codex" ? .codex : .antigravity
        let color = tint(copy.tintName)
        return VStack(alignment:.leading,spacing:7) {
            HStack(spacing:8) {
                identity.icon(size:22).accessibilityHidden(true)
                Text(person.product).font(.headline)
                Text(copy.badge).font(.caption.bold())
                    .foregroundStyle(color)
                    .padding(.horizontal,7).padding(.vertical,3)
                    .background(color.opacity(0.10),in:Capsule())
                Spacer()
                if let notice { Link("原文 ↗",destination:notice.link).font(.caption) }
                else if let url = URL(string:"https://x.com/\(person.handle)") { Link("主页 ↗",destination:url).font(.caption) }
            }
            HStack {
                Text(copy.headline)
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
            if let quote = copy.quote, let notice {
                Text(quote).font(.callout).lineLimit(2).help(quote).textSelection(.enabled)
                Text(person.name + " · " + stamp(notice.date))
                    .font(.caption).foregroundStyle(T.text2)
            } else if let notice, status == .idle {
                Text("上次公告 · " + OfficialReset.excerpt(notice.text) + " · " + person.name + " · " + stamp(notice.date))
                    .font(.caption).foregroundStyle(T.text2)
                    .lineLimit(2)
            }
            if !copy.footnote.isEmpty {
                Text(copy.footnote).font(.caption).foregroundStyle(failed && !shared ? T.amber : T.text2)
            }
        }
    }
}
