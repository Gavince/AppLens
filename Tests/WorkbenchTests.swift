import Foundation

@main
struct WorkbenchTests {
    static func main() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: home) }
        func fixture(_ path: String, _ value: String) throws {
            let file = home.appendingPathComponent(path)
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(value.utf8).write(to: file)
        }
        try fixture(".claude.json", #"{"mcpServers":{"local":{"command":"secret","env":{"TOKEN":"secret"}}}}"#)
        try fixture(".codex/config.toml", "[mcp_servers.local]\ncommand = \"secret\"\n[mcp_servers.\"test.name\"]")
        try fixture(".cursor/mcp.json", "{")
        try fixture(".agents/skills/demo/SKILL.md", "secret")
        try fixture(".codex/skills/demo/SKILL.md", "secret")
        let items = LocalAsset.scan(home: home)
        precondition(items.filter { $0.key == "MCP|local" }.count == 2)
        precondition(items.contains { $0.name == "test.name" })
        precondition(items.contains { $0.name == "Cursor" && $0.status == "配置未解析" })
        precondition(items.filter { $0.key == "Skills|demo" }.count == 2)
        precondition(!String(describing: items).contains("secret"))
        let event = TokenEvent(date: Date(), tool: "test", session: "a", cwd: "/demo/api", model: "m", counts: TokenCounts(input: 20))
        precondition(event.belongs(to: "/demo") && !event.belongs(to: "/dem"))
    }
}
