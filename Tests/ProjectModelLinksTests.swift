import Foundation

@main struct ProjectModelLinksTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString).resolvingSymlinksInPath()
        defer { try? fm.removeItem(at:root) }
        func write(_ name:String,_ text:String) throws {
            let file = root.appendingPathComponent(name)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(text.utf8).write(to:file)
        }
        try write("pyproject.toml","")
        try write("src/main.py","# sample\nmodel = 'qwen3:4b'\nmodel = 'qwen3:4b'")
        try write("nested/package.json","{}")
        try write("nested/config.yaml","model: Qwen/Qwen3-0.6B")
        try write("nested/model.ts","const model = 'ollama/qwen3:4b'")
        try write("negative.py","model='qwen3:4b-extra'\n# model='qwen3:4b'")
        for path in ["node_modules/a.ts","secrets.json",".env","credentials.yaml"] {
            try write(path,"model='qwen3:4b'")
        }
        try fm.createSymbolicLink(at:root.appendingPathComponent("alias.py"),withDestinationURL:root.appendingPathComponent("src/main.py"))
        var index = ProjectIndex()
        index.scan([root])
        let q = LocalModelItem(displayName:"qwen3:4b",provider:.ollama,url:root.appendingPathComponent("tag"),size:1,modified:nil,ollamaTag:"qwen3:4b")
        let hf = LocalModelItem(displayName:"Qwen/Qwen3-0.6B",provider:.hfModel,url:root.appendingPathComponent("repo"),size:1,modified:nil,ollamaTag:nil)
        let result = ProjectModelLinks.scan(index,models:[q,hf])
        let hits = result.matches[q.id] ?? []
        precondition(hits.count == 2 && Set(hits.map(\.project)).count == 2)
        precondition(hits.first { $0.file.lastPathComponent == "main.py" }?.line == 2)
        precondition(result.matches[hf.id]?.first?.project.lastPathComponent == "nested")
        print("Project model references passed")
    }
}
