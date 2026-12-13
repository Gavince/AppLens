import SwiftUI

struct ClaudeStatus: Decodable {
    let loggedIn: Bool
    let email, subscriptionType, authMethod: String?
    var summary: String {
        guard loggedIn else { return "Claude Code 尚未登录" }
        var fields = ["已登录"]
        if let email, let split = email.firstIndex(of:"@"), split != email.startIndex {
            fields.append(String(email.prefix(1)) + "***" + String(email[split...]))
        }
        if let plan = subscriptionType { fields.append(plan) }
        return fields.joined(separator:" · ")
    }

    static func read() async throws -> ClaudeStatus {
        let paths = [FileManager.default.homeDirectoryForCurrentUser.path + "/.local/bin/claude","/opt/homebrew/bin/claude","/usr/local/bin/claude"]
        guard let path = paths.first(where:FileManager.default.isExecutableFile(atPath:)) else {
            throw VendorAccount.Issue(reason:"未找到 Claude Code 命令行工具。")
        }
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath:path)
        process.arguments = ["auth","status","--json"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        try process.run()
        defer { if process.isRunning { process.terminate() } }
        for _ in 0..<100 where process.isRunning { try await Task.sleep(for:.milliseconds(100)) }
        guard !process.isRunning else { throw VendorAccount.Issue(reason:"Claude Code 查询超时。") }
        return try JSONDecoder().decode(Self.self,from:pipe.fileHandleForReading.readDataToEndOfFile())
    }
}

private final class ClaudeState: ObservableObject {
    @Published var summary = ""
    @Published var busy = false
}

struct ClaudeStatusView: View {
    @AppStorage("claudeStatusEnabled") private var enabled = false
    @StateObject private var state = ClaudeState()
    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                AccountIdentity.claude.heading("Claude Code")
                Spacer()
                Link("订阅用量 ↗",destination:URL(string:"https://claude.ai/settings/usage")!)
                Button(enabled ? "刷新账号" : "接入已登录账号") { refresh() }.disabled(state.busy)
                if enabled {
                    Button("断开") { enabled = false; state.summary = "" }.disabled(state.busy)
                }
            }
            Text(state.busy ? "查询中…" : state.summary.isEmpty ? "仅查询 CLI 登录状态与套餐，接入后打开此页时刷新。" : state.summary).font(.caption)
        }
        .preference(key:LocalAccountLabels.self,value:[.claude:state.summary.isEmpty ? (enabled ? "等待账号信息" : "未接入") : state.summary])
        .onAppear { if enabled { refresh() } }
    }
    private func refresh() {
        guard !state.busy else { return }
        state.busy = true
        Task { @MainActor in
            defer { state.busy = false }
            do {
                let status = try await ClaudeStatus.read()
                state.summary = status.summary
                enabled = status.loggedIn
            } catch {
                state.summary = (error as? VendorAccount.Issue)?.reason ?? "无法读取 Claude Code 状态，请检查 CLI 版本。"
            }
        }
    }
}
