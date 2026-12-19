import SwiftUI

struct LocalAsset: Identifiable {
    let category: String
    let name: String
    let source: String
    let url: URL
    let status: String
    var id: String { category + "|" + url.path + "|" + name }
    var key: String { category + "|" + name.lowercased() }

    static func scan(home: URL) -> [LocalAsset] {
        let fm = FileManager.default
        var items = [LocalAsset]()
        let roots = [
            ("Codex", ".codex", "config.toml"), ("Claude Code", ".claude", "../.claude.json"),
            ("Gemini CLI", ".gemini", "settings.json"), ("Antigravity", ".gemini/antigravity", "mcp_config.json"),
            ("Cursor", ".cursor", "mcp.json"), ("OpenCode", ".config/opencode", "opencode.json"),
            ("Grok Build", ".grok", ""), ("DeepSeek Harness", ".deepseek", ""), ("共享", ".agents", "")
        ]
        for (tool, path, file) in roots {
            let root = home.appendingPathComponent(path, isDirectory: true)
            let config = root.appendingPathComponent(file).standardizedFileURL
            let exists = !file.isEmpty && fm.fileExists(atPath: config.path)
            let found = fm.fileExists(atPath: root.path)
            var state = found ? "发现目录" : "未发现配置"
            if exists {
                state = "发现配置"
                do {
                    let meta = try config.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                    guard meta.isRegularFile == true, (meta.fileSize ?? .max) <= 4194304 else { throw CocoaError(.fileReadTooLarge) }
                    let data = try Data(contentsOf: config)
                    var servers = [String:String]()
                    if file.hasSuffix(".toml") {
                        guard let text = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }
                        let pattern = try NSRegularExpression(pattern: #"(?m)^\s*\[mcp_servers\.(?:([\w-]+)|"([^"]+)"|'([^']+)')\]\s*(?:#.*)?$"#)
                        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                            for index in 1...3 where match.range(at: index).location != NSNotFound {
                                servers[(text as NSString).substring(with: match.range(at: index))] = "配置段"
                            }
                        }
                    } else {
                        guard let json = try JSONSerialization.jsonObject(with: data) as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
                        let section = json[tool == "OpenCode" ? "mcp" : "mcpServers"]
                        if section != nil && !(section is [String:Any]) { state = "MCP 格式异常" }
                        for (name, value) in section as? [String:Any] ?? [:] {
                            guard let fields = value as? [String:Any] else { servers[name] = "格式异常"; continue }
                            if fields["enabled"] as? Bool == false || fields["disabled"] as? Bool == true { servers[name] = "已禁用" }
                            else if let command = fields["command"] as? String, !command.isEmpty { servers[name] = "本地命令" }
                            else if let args = fields["command"] as? [String], !args.isEmpty { servers[name] = "本地命令" }
                            else if fields["url"] != nil || fields["httpUrl"] != nil { servers[name] = "URL" }
                            else { servers[name] = "待核对" }
                        }
                    }
                    for (name, status) in servers {
                        items.append(Self(category: "MCP", name: name, source: tool, url: config, status: status))
                    }
                } catch { state = "配置未解析" }
            }
            if tool != "共享" {
                items.append(Self(category: "工具", name: tool, source: path, url: exists ? config : root, status: state))
            }
            let skills = root.appendingPathComponent("skills")
            for folder in (try? fm.contentsOfDirectory(at: skills, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] {
                let manifest = folder.appendingPathComponent("SKILL.md")
                guard (try? manifest.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
                items.append(Self(category: "Skills", name: folder.lastPathComponent, source: tool, url: manifest, status: "SKILL.md"))
            }
        }
        return items.sorted { $0.name == $1.name ? $0.source < $1.source : $0.name < $1.name }
    }
}

struct RunningMCPProcess: Identifiable {
    var id: Int32 { pid }
    let pid: Int32
    let name: String
    let command: String
    let rss: Int64
}

extension LocalAsset {
    /// Detects live MCP server child processes via native libproc + KERN_PROCARGS2 (zero fork).
    static func runningMCPProcesses() -> [RunningMCPProcess] {
        let (_, _, processes, _, _, _, _, _, _) = SystemMonitor.sampleRaw()
        let hostCandidates = ["node", "python", "uv", "uvx", "npx", "deno", "bun", "mcp"]
        let mcpMarkers = ["mcp-server", "mcp_server", "modelcontextprotocol", "fastmcp", "/mcp/", "mcp.js", "mcp.py", "-mcp"]
        var found: [RunningMCPProcess] = []
        for proc in processes where proc.pid != getpid() {
            let lowName = proc.name.lowercased()
            let mightBeMCP = hostCandidates.contains { lowName.contains($0) }
            guard mightBeMCP else { continue }
            guard let cmd = SystemMonitor.processCommandLine(pid: proc.pid) else { continue }
            let lowCmd = cmd.lowercased()
            if lowName.contains("mcp") || mcpMarkers.contains(where: { lowCmd.contains($0) }) {
                found.append(RunningMCPProcess(pid: proc.pid, name: proc.name, command: cmd, rss: proc.rss))
            }
        }
        return found.sorted { $0.rss > $1.rss }
    }

    /// Scans project-level AI rules, MCP configs, and local skills inside a project root.
    static func projectConfigs(in project: URL) -> [LocalAsset] {
        let fm = FileManager.default
        var out: [LocalAsset] = []
        let candidates: [(String, String, String)] = [
            ("MCP", ".mcp.json", "项目 MCP 配置"),
            ("MCP", ".cursor/mcp.json", "Cursor 项目 MCP"),
            ("规则", "CLAUDE.md", "Claude Code 项目指令"),
            ("规则", "AGENTS.md", "Agent 项目指令"),
            ("规则", ".cursorrules", "Cursor 项目规则"),
            ("配置", ".claude/settings.json", "Claude 项目设置"),
            ("配置", ".claude/settings.local.json", "Claude 本地设置")
        ]
        for (cat, rel, note) in candidates {
            let url = project.appendingPathComponent(rel)
            if (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                out.append(LocalAsset(category: cat, name: rel, source: project.lastPathComponent, url: url, status: note))
            }
        }
        for skillsDir in [".agents/skills", ".claude/skills"] {
            let root = project.appendingPathComponent(skillsDir)
            for folder in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? [] {
                let manifest = folder.appendingPathComponent("SKILL.md")
                if (try? manifest.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                    out.append(LocalAsset(category: "Skills", name: folder.lastPathComponent, source: skillsDir, url: manifest, status: "项目 Skill"))
                }
            }
        }
        return out
    }
}

struct ToolDesk: View {
    let query: String
    let refresh: Int
    private final class Model: ObservableObject {
        @Published var assets = [LocalAsset]()
        @Published var liveMCP = [RunningMCPProcess]()
        @Published var category = "工具"

        @Published var duplicate = false
        @Published var version = 0
        @Published var scanning = true
    }
    @StateObject private var state = Model()

    var body: some View {
        let groups = Dictionary(grouping: state.assets, by: \.key)
        let toolCount = state.assets.filter { $0.category == "工具" }.count
        let mcpCount = state.assets.filter { $0.category == "MCP" }.count
        let skillCount = state.assets.filter { $0.category == "Skills" }.count
        let conflictCount = Set(state.assets.filter { $0.category != "工具" && (groups[$0.key]?.count ?? 0) > 1 }.map(\.key)).count
        let rows = state.assets.filter {
            $0.category == state.category && (!state.duplicate || state.category == "工具" || (groups[$0.key]?.count ?? 0) > 1)
                && (query.isEmpty || ($0.name + " " + $0.source + " " + $0.status).localizedCaseInsensitiveContains(query))
        }
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("AI 工具与扩展").font(.system(size: 20, weight: .bold)).foregroundStyle(T.text1)
                    Text("只读盘点本机 AI 编程工具配置、MCP Server 与 Skills 扩展").font(T.Font.caption).foregroundStyle(T.text2)
                }
                Spacer()
                if state.scanning { ProgressView().controlSize(.small) }
                Button("重新扫描") { state.version += 1 }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(state.scanning)
            }

            HStack(spacing: 10) {
                deskSummaryCard("AI 工具", "\(toolCount) 项", "terminal", T.blue, active: state.category == "工具") {
                    state.category = "工具"; state.duplicate = false
                }
                deskSummaryCard("MCP Server", "\(mcpCount) 项", "point.3.connected.trianglepath.dotted", T.purple, active: state.category == "MCP") {
                    state.category = "MCP"
                }
                deskSummaryCard("Skills 扩展", "\(skillCount) 项", "doc.text", T.teal, active: state.category == "Skills") {
                    state.category = "Skills"
                }
                let mcpMem = state.liveMCP.reduce(Int64(0)) { $0 + $1.rss }
                deskSummaryCard("驻留 MCP 进程", state.liveMCP.isEmpty ? "0 个" : "\(state.liveMCP.count) 个 · \(liveBytes(mcpMem))",
                                "cpu", state.liveMCP.isEmpty ? T.text3 : T.green, active: state.category == "运行中") {
                    state.category = "运行中"
                }
            }

            HStack(spacing: 10) {
                Picker("类型", selection: $state.category) {
                    ForEach(["工具", "MCP", "Skills", "运行中"], id: \.self) { kind in
                        let count = kind == "运行中" ? state.liveMCP.count : state.assets.filter { $0.category == kind }.count
                        Text("\(kind)  \(count)").tag(kind)
                    }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 400)
                if state.category == "MCP" || state.category == "Skills" {
                    Toggle("仅看同名 / 共享项 (\(conflictCount))", isOn: $state.duplicate)
                        .toggleStyle(.checkbox)
                        .font(T.Font.caption)
                }
                Spacer()
                let shownCount = state.category == "运行中" ? state.liveMCP.count : rows.count
                Text("当前显示 \(shownCount) 项").font(T.Font.caption).foregroundStyle(T.text3).monospacedDigit()
            }

            if state.category == "运行中" {
                let liveRows = state.liveMCP.filter {
                    query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.command.localizedCaseInsensitiveContains(query)
                }
                List(liveRows) { proc in
                    HStack(spacing: 10) {
                        Image(systemName: "cpu")
                            .font(T.Font.bodyMedium)
                            .foregroundStyle(T.green)
                            .frame(width: 26, height: 26)
                            .background(T.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(proc.name).font(T.Font.bodyMedium).foregroundStyle(T.text1)
                                Text("PID \(proc.pid)")
                                    .font(T.Font.micro).monospacedDigit().foregroundStyle(T.text3)
                                    .padding(.horizontal, 5).padding(.vertical, 1)
                                    .background(T.layer3.opacity(0.55), in: Capsule())
                            }
                            Text(proc.command)
                                .font(T.Font.caption).foregroundStyle(T.text2)
                                .lineLimit(1).truncationMode(.middle)
                                .help(proc.command)
                        }
                        Spacer()
                        Text(liveBytes(proc.rss))
                            .font(T.Font.bodyMedium.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(proc.rss >= 500 * 1024 * 1024 ? T.amber : T.text1)
                        Button("结束") {
                            _ = SystemMonitor.sendTerminate(pid: proc.pid, force: false)
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { state.version += 1 }
                        }
                        .buttonStyle(GhostButtonStyle(destructive: true))
                        .help("发送 SIGTERM 结束该 MCP 后台进程")
                    }
                    .padding(.vertical, 4)
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .background(T.cardFill, in: RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
                .overlay {
                    if liveRows.isEmpty && !state.scanning {
                        ContentUnavailableView("当前未检测到驻留的 MCP 进程", systemImage: "cpu", description: Text("使用支持 MCP 的 AI 工具时，后台子进程会显示在这里"))
                    }
                }
            } else {
            List(rows) { row in
                HStack(spacing: 10) {
                    let icon = state.category == "工具" ? "terminal" : state.category == "MCP" ? "point.3.connected.trianglepath.dotted" : "doc.text"
                    let tint = state.category == "工具" ? T.blue : state.category == "MCP" ? T.purple : T.teal
                    Image(systemName: icon)
                        .font(T.Font.bodyMedium)
                        .foregroundStyle(tint)
                        .frame(width: 26, height: 26)
                        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.name).font(T.Font.bodyMedium).foregroundStyle(T.text1)
                        Text(row.source + " · " + (row.url.path as NSString).abbreviatingWithTildeInPath)
                            .font(T.Font.caption).foregroundStyle(T.text2)
                            .lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    if let matches = groups[row.key], matches.count > 1 {
                        let sameFile = Set(matches.map { $0.url.standardizedFileURL }).count == 1
                        Text(sameFile ? "同文件" : "同名")
                            .font(T.Font.micro.weight(.semibold))
                            .foregroundStyle(T.amber)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(T.amber.opacity(0.14), in: Capsule())
                    }
                    Text(row.status)
                        .font(T.Font.micro)
                        .foregroundStyle(row.status.contains("异常") || row.status.contains("未解析") ? T.red : T.text2)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(T.layer3.opacity(0.55), in: Capsule())
                    Button("定位") { NSWorkspace.shared.activateFileViewerSelecting([row.url]) }
                        .buttonStyle(GhostButtonStyle())
                        .disabled(row.status == "未发现配置")
                }
                .padding(.vertical, 4)
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(T.cardFill, in: RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: T.Radius.card, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5))
            .overlay {
                if rows.isEmpty && !state.scanning {
                    ContentUnavailableView("没有匹配的记录", systemImage: "puzzlepiece.extension", description: Text("尝试切换分类或清空搜索词"))
                }
            }
            }

            Text("只读检查常见用户配置和 skills 一级目录。仅识别部分 JSON 和 Codex TOML 配置段，运行中 MCP 进程基于本机进程参数启发式识别。")
                .font(T.Font.caption).foregroundStyle(T.text3)
        }
        .padding(T.Space.page)
        .background(T.canvas)
        .task(id: refresh + state.version) {
            state.scanning = true
            let result = await Task.detached(priority: .utility) {
                (LocalAsset.scan(home: FileManager.default.homeDirectoryForCurrentUser), LocalAsset.runningMCPProcesses())
            }.value
            guard !Task.isCancelled else { return }
            state.assets = result.0
            state.liveMCP = result.1
            state.scanning = false
        }
    }

    private func deskSummaryCard(_ title: String, _ value: String, _ icon: String, _ color: Color, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SurfaceCard(padding: T.Space.compactCard, tint: active ? color : nil) {
                VStack(alignment: .leading, spacing: 5) {
                    Label(title, systemImage: icon).font(T.Font.caption).foregroundStyle(color)
                    Text(value).font(.title3.bold()).monospacedDigit().foregroundStyle(T.text1)
                }
            }
        }.buttonStyle(.plain)
    }
}
