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
                        for (name, value) in json[tool == "OpenCode" ? "mcp" : "mcpServers"] as? [String:Any] ?? [:] {
                            guard let fields = value as? [String:Any] else { servers[name] = "格式异常"; continue }
                            if fields["enabled"] as? Bool == false || fields["disabled"] as? Bool == true { servers[name] = "已禁用" }
                            else if fields["command"] != nil { servers[name] = "本地命令" }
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

struct ToolDesk: View {
    private final class Model: ObservableObject {
        @Published var assets = [LocalAsset]()
        @Published var category = "工具"
        @Published var query = ""
        @Published var duplicate = false
        @Published var version = 0
        @Published var scanning = true
    }
    @StateObject private var state = Model()

    var body: some View {
        let groups = Dictionary(grouping: state.assets, by: \.key)
        let rows = state.assets.filter {
            $0.category == state.category && (!state.duplicate || state.category == "工具" || groups[$0.key]!.count > 1)
                && (state.query.isEmpty || ($0.name + " " + $0.source).localizedCaseInsensitiveContains(state.query))
        }
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("AI 工具与扩展").font(.title2.bold())
                Spacer()
                Button(state.scanning ? "扫描中…" : "重新扫描") { state.version += 1 }.disabled(state.scanning)
            }
            Picker("类型", selection: $state.category) {
                ForEach(["工具", "MCP", "Skills"], id: \.self) { kind in
                    Text("\(kind)  \(state.assets.filter { $0.category == kind }.count)").tag(kind)
                }
            }.pickerStyle(.segmented).labelsHidden()
            HStack {
                TextField("搜索名称或来源", text: $state.query)
                if state.category != "工具" { Toggle("仅同名", isOn: $state.duplicate) }
            }
            List(rows) { row in
                HStack {
                    Image(systemName: state.category == "工具" ? "terminal" : state.category == "MCP" ? "point.3.connected.trianglepath.dotted" : "doc.text").foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading) {
                        Text(row.name).fontWeight(.medium)
                        Text(row.source).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if (groups[row.key]?.count ?? 0) > 1 { Text("同名").foregroundStyle(.orange) }
                    Text(row.status).foregroundStyle(.secondary)
                    Button("定位") { NSWorkspace.shared.activateFileViewerSelecting([row.url]) }
                        .buttonStyle(.bordered).disabled(row.status == "未发现配置")
                }.padding(.vertical, 4)
            }.overlay {
                if rows.isEmpty && !state.scanning { Text("没有匹配的记录").foregroundStyle(.secondary) }
            }
            Text("只读检查常见用户配置和 skills 一级目录。仅识别部分 JSON 和 Codex TOML 配置段，不代表运行状态。同名项可能共享文件。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding().task(id: state.version) {
            state.scanning = true
            let result = await Task.detached(priority: .utility) { LocalAsset.scan(home: FileManager.default.homeDirectoryForCurrentUser) }.value
            guard !Task.isCancelled else { return }
            state.assets = result
            state.scanning = false
        }
    }
}
