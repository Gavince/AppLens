import SwiftUI
import AppKit

private final class FirstRunProgress: ObservableObject {
    @Published var step = FirstRun.Step.disk
}

struct FirstRunSheet: View {
    @ObservedObject var inv: Inventory
    @ObservedObject var store: TokenStore
    let language: AppLanguage
    let finish: () -> Void
    @StateObject private var progress = FirstRunProgress()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(language.text("firstRun.title"))
                .font(.system(size: 22, weight: .bold))
            Text(ProductLimits.fdaIncomplete + " " + ProductLimits.quotaVsTokens)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            stepRow(.disk, title: language.text("firstRun.disk"),
                    detail: inv.fullDiskAccess ? "已获得完全磁盘访问" : "授权后可完整统计沙盒应用体积与缓存") {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                    NSWorkspace.shared.open(url)
                }
                inv.recheckFullDiskAccess()
            }

            stepRow(.usage, title: language.text("firstRun.usage"),
                    detail: store.ledger == nil ? "读取 Codex、Claude Code、Harness、Antigravity 和 Grok 的本机日志" : "已读取本机用量") {
                store.ensureLoaded()
            }

            stepRow(.accounts, title: language.text("firstRun.accounts"),
                    detail: "接入本机已登录的 Codex、Claude、Grok、Antigravity 和 Harness") {
                LocalAccountConnect.connectAll()
            }

            HStack {
                Button(language.text("firstRun.skip")) {
                    FirstRun.markCompleted()
                    finish()
                }
                Spacer()
                Button(language.text("firstRun.done")) {
                    store.ensureLoaded()
                    FirstRun.markCompleted()
                    finish()
                }
                .buttonStyle(PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
    }

    private func stepRow(_ value: FirstRun.Step, title: String, detail: String, action: @escaping () -> Void) -> some View {
        let index = (FirstRun.steps.firstIndex(of: value) ?? 0) + 1
        return HStack(alignment: .top, spacing: 12) {
            Text("\(index)")
                .font(.headline)
                .frame(width: 24, height: 24)
                .background(progress.step == value ? Color.accentColor.opacity(0.16) : Color.primary.opacity(0.06), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(title, action: {
                progress.step = value
                action()
            })
            .buttonStyle(GhostButtonStyle())
        }
        .padding(12)
        .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct CleanupDiscoveryBanner: View {
    let language: AppLanguage
    let open: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
            Text(language.text("cleanup.banner"))
                .font(.caption)
            Spacer()
            Button(language.page(.smartClean), action: open)
                .buttonStyle(GhostButtonStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.04))
    }
}

struct ProductLimitNotes: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ProductLimits.estimateNotBill)
            Text(ProductLimits.quotaVsTokens)
            Text(ProductLimits.trashNotFreed)
            Text(ProductLimits.fdaIncomplete)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}
