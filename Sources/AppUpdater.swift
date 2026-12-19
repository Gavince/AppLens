import SwiftUI
import AppKit

// MARK: - MacLens Self-Update Checker (GitHub Releases)

struct AppReleaseInfo: Equatable {
    let version: String
    let title: String
    let notes: String
    let pageURL: URL
    let downloadURL: URL?
    let publishedAt: Date?
}

@MainActor
final class AppUpdater: ObservableObject {
    static let shared = AppUpdater()

    @Published var checking = false
    @Published var available: AppReleaseInfo?
    @Published var status = ""
    @Published var lastChecked: Date?
    @Published var showSheet = false

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.2.0"
    }

    private struct GitHubRelease: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: String
        }
        let tag_name: String
        let name: String?
        let body: String?
        let html_url: String
        let published_at: String?
        let assets: [Asset]?
    }

    static func compareVersions(_ a: String, _ b: String) -> Int {
        func parts(_ v: String) -> [Int] {
            v.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: #"^[vV]"#, with: "", options: .regularExpression)
                .split(separator: "-")
                .first
                .map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        }
        let pa = parts(a), pb = parts(b)
        let n = max(pa.count, pb.count)
        for i in 0..<n {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va < vb ? -1 : 1 }
        }
        return 0
    }

    func check(userInitiated: Bool) {
        guard !checking else { return }
        checking = true
        status = "正在检查新版本…"
        Task {
            defer { checking = false }
            do {
                let release = try await fetchLatest()
                lastChecked = Date()
                let clean = release.tag_name.replacingOccurrences(of: #"^[vV]"#, with: "", options: .regularExpression)
                if Self.compareVersions(clean, currentVersion) > 0 {
                    let dmg = release.assets?.first(where: { $0.name.lowercased().hasSuffix(".dmg") })
                        .flatMap { URL(string: $0.browser_download_url) }
                    let published = release.published_at.flatMap { ISO8601DateFormatter().date(from: $0) }
                    available = AppReleaseInfo(
                        version: clean,
                        title: release.name?.isEmpty == false ? release.name! : "MacLens v\(clean)",
                        notes: release.body?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                        pageURL: URL(string: release.html_url) ?? URL(string: "https://github.com/Gavince/AppLens/releases")!,
                        downloadURL: dmg,
                        publishedAt: published
                    )
                    status = "发现新版本 v\(clean)"
                    if userInitiated { showSheet = true }
                } else {
                    available = nil
                    status = "当前已是最新版本（v\(currentVersion)）"
                    if userInitiated { showSheet = true }
                }
            } catch {
                status = "检查更新失败，请检查网络或前往 GitHub 查看"
                if userInitiated { showSheet = true }
            }
        }
    }

    private func fetchLatest() async throws -> GitHubRelease {
        let url = URL(string: "https://api.github.com/repos/Gavince/AppLens/releases/latest")!
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 15
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("MacLens/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try JSONDecoder().decode(GitHubRelease.self, from: data)
    }
}

struct AppUpdateSheet: View {
    @ObservedObject var updater = AppUpdater.shared
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                if let icon = NSApp.applicationIconImage {
                    Image(nsImage: icon).resizable().frame(width: 48, height: 48)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(updater.available != nil ? "发现 MacLens 新版本" : "MacLens 软件更新")
                        .font(.headline)
                    Text("当前版本：v\(updater.currentVersion)" + (updater.available.map { "  →  最新：v\($0.version)" } ?? ""))
                        .font(T.Font.caption).foregroundStyle(T.text2).monospacedDigit()
                }
                Spacer()
            }

            if updater.checking {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在连接 GitHub Releases 检查更新…").font(T.Font.bodyMedium).foregroundStyle(T.text2)
                }
                .padding(.vertical, 12)
            } else if let rel = updater.available {
                SurfaceCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(rel.title).font(T.Font.cardTitle)
                            Spacer()
                            if let date = rel.publishedAt {
                                Text(date.formatted(date: .abbreviated, time: .omitted))
                                    .font(T.Font.caption).foregroundStyle(T.text3)
                            }
                        }
                        if !rel.notes.isEmpty {
                            ScrollView {
                                Text(rel.notes)
                                    .font(T.Font.caption).foregroundStyle(T.text2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                            .frame(maxHeight: 160)
                        }
                    }
                }
            } else {
                SurfaceCard(padding: 14) {
                    HStack(spacing: 10) {
                        Image(systemName: updater.status.contains("失败") ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(updater.status.contains("失败") ? T.amber : T.green)
                        Text(updater.status.isEmpty ? "点击下方按钮检查最新版本" : updater.status)
                            .font(T.Font.bodyMedium)
                    }
                }
            }

            HStack(spacing: 10) {
                Button("重新检查") { updater.check(userInitiated: false) }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(updater.checking)
                Spacer()
                Button("关闭", action: dismiss).buttonStyle(GhostButtonStyle())
                if let rel = updater.available {
                    Button(rel.downloadURL != nil ? "下载新版 DMG" : "打开发布页") {
                        NSWorkspace.shared.open(rel.downloadURL ?? rel.pageURL)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                } else {
                    Button("前往 Releases ↗") {
                        NSWorkspace.shared.open(URL(string: "https://github.com/Gavince/AppLens/releases")!)
                    }
                    .buttonStyle(GhostButtonStyle())
                }
            }
        }
        .padding(20)
        .frame(width: 460)
        .background(T.canvas)
    }
}

// MARK: - Installed Software Update Checker (Homebrew Casks + App Store)

struct CaskUpdate: Identifiable, Equatable {
    let token: String
    let name: String
    let installedVersion: String
    let latestVersion: String
    var id: String { token }
    var upgradeCommand: String { "brew upgrade --cask \(token)" }
}

@MainActor
final class SoftwareUpdateChecker: ObservableObject {
    static let shared = SoftwareUpdateChecker()

    @Published var checking = false
    @Published var updates: [CaskUpdate] = []
    @Published var status = ""
    @Published var lastChecked: Date?
    private var byKey: [String: CaskUpdate] = [:]

    private struct BrewOutdatedJSON: Decodable {
        struct Cask: Decodable {
            let name: String
            let installed_versions: [String]?
            let current_version: String?
        }
        let casks: [Cask]?
    }

    private static var brewExecutable: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    private static func normalize(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    func update(for app: AppInfo) -> CaskUpdate? {
        let key = Self.normalize(app.name)
        if let hit = byKey[key] { return hit }
        let fileKey = Self.normalize(app.path.deletingPathExtension().lastPathComponent)
        return byKey[fileKey]
    }

    func check() {
        guard !checking else { return }
        guard let brew = Self.brewExecutable else {
            status = "未检测到 Homebrew，可通过 App Store 查看应用更新"
            return
        }
        checking = true
        status = "正在通过 Homebrew 检查软件更新…"
        Task {
            defer { checking = false }
            do {
                let found = try await Self.runBrewOutdated(brew: brew)
                updates = found
                var map: [String: CaskUpdate] = [:]
                for u in found {
                    map[Self.normalize(u.token)] = u
                    map[Self.normalize(u.name)] = u
                }
                byKey = map
                lastChecked = Date()
                status = found.isEmpty ? "Homebrew 应用均已是最新" : "发现 \(found.count) 个 Homebrew 应用可更新"
            } catch {
                status = "检查更新超时或失败，可稍后重试"
            }
        }
    }

    private static func runBrewOutdated(brew: String) async throws -> [CaskUpdate] {
        try await Task.detached(priority: .utility) {
            let p = Process()
            let out = Pipe()
            p.executableURL = URL(fileURLWithPath: brew)
            p.arguments = ["outdated", "--cask", "--json=v2"]
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            try p.run()
            let deadline = Date().addingTimeInterval(25)
            while p.isRunning && Date() < deadline {
                try await Task.sleep(for: .milliseconds(100))
            }
            if p.isRunning {
                p.terminate()
                throw URLError(.timedOut)
            }
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let decoded = try JSONDecoder().decode(BrewOutdatedJSON.self, from: data)
            return (decoded.casks ?? []).compactMap { c in
                guard let latest = c.current_version, !latest.isEmpty else { return nil }
                let installed = c.installed_versions?.first ?? "未知"
                return CaskUpdate(token: c.name, name: c.name, installedVersion: installed, latestVersion: latest)
            }
        }.value
    }
}
