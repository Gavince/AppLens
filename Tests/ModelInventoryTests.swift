import Foundation

@main struct ModelInventoryTests {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        let dir = root.appendingPathComponent("manifests/registry.ollama.ai/library/demo")
        let blobs = root.appendingPathComponent("blobs")
        for path in [dir, blobs] { try fm.createDirectory(at:path,withIntermediateDirectories:true) }
        let hash = String(repeating:"a",count:64)
        let config = String(repeating:"b",count:64)
        let manifest = """
        {"config":{"digest":"sha256:\(config)"},"layers":[{"mediaType":"application/vnd.ollama.image.model","digest":"sha256:\(hash)"}]}
        """
        for name in ["latest","4b"] { try Data(manifest.utf8).write(to:dir.appendingPathComponent(name)) }
        let weight = blobs.appendingPathComponent("sha256-" + hash)
        func scan() -> [LocalModelItem] { Inventory.readOllamaModels(at:root).items }
        let missing = scan()
        precondition(missing.count == 2 && missing.allSatisfy { $0.scanIssue == "权重缺失" && $0.sizeLabel == "未知" && $0.estimatedRemovalBytes == nil })
        try Data([1]).write(to:URL(fileURLWithPath:weight.path + "-partial"))
        precondition(scan().first?.scanIssue == "下载未完成")
        try Data(repeating:1,count:16384).write(to:weight)
        precondition(scan().first?.scanIssue == "分片缺失")
        try Data(repeating:2,count:4096).write(to:blobs.appendingPathComponent("sha256-" + config))
        let pair = Inventory.readOllamaModels(at:root)
        precondition(pair.bytes > 0 && pair.items.count == 2)
        precondition(pair.items.allSatisfy { $0.sharedWeights && $0.sharedBytes == pair.bytes && $0.estimatedRemovalBytes == 0 })
        try fm.removeItem(at:dir.appendingPathComponent("latest"))
        precondition(scan().first?.estimatedRemovalBytes == pair.bytes)
        let local = root.appendingPathComponent("mlx-community/Qwen3-0.6B-4bit")
        try fm.createDirectory(at:local,withIntermediateDirectories:true)
        try Data(repeating:3,count:8192).write(to:local.appendingPathComponent("model.safetensors"))
        try Data(#"{"model_type":"qwen3","quantization":{"bits":4,"group_size":64}}"#.utf8).write(to:local.appendingPathComponent("config.json"))
        try Data(repeating:1,count:65536).write(to:local.appendingPathComponent("ignore.txt"))
        try Data("GGUF".utf8).write(to:dir.appendingPathComponent("ignored.gguf"))
        try fm.createSymbolicLink(at:root.appendingPathComponent("alias"),withDestinationURL:local)
        var coverage = ScanCoverage([root])
        let cancelled = ScanControl()
        cancelled.cancel()
        precondition(ModelLibrary.weightFolders(root:root, excluding:[dir], coverage:&coverage, control:cancelled).isEmpty)
        precondition(!ModelLibrary.containsWeights(at:local, coverage:&coverage, control:cancelled))
        precondition(Inventory.readOllamaModels(at:root, control:cancelled).items.isEmpty)
        let folders = ModelLibrary.weightFolders(root:root,excluding:[dir],coverage:&coverage)
        precondition(folders.count == 1 && folders[0].0.path == ScanCoverage.canonical(local).path && folders[0].1 < 65536)
        precondition(ModelLibrary.weightFolders(root:local,excluding:[root],coverage:&coverage).isEmpty)
        let item = LocalModelItem(displayName:"mlx-community/Qwen3-0.6B-4bit",provider:.custom,url:local,size:folders[0].1,modified:nil,ollamaTag:nil)
        precondition(!item.canTrashDirectly)
        let plans = InferencePlan.read(item)
        precondition(plans.count == 1 && plans[0].mlxHint && plans[0].parameters == "0.6B（名称）")
        precondition(plans[0].architecture == "qwen3" && plans[0].quantization == "4 bit")
        precondition(InferencePlan.hint(#"Q[0-9]_K_M"#,in:"a-Q4_K_M.gguf") == "Q4_K_M")
        let first = local.appendingPathComponent("first.gguf")
        try Data(repeating:3,count:6000).write(to:first)
        try Data(repeating:4,count:6000).write(to:local.appendingPathComponent("different.gguf"))
        try fm.linkItem(at:first,to:local.appendingPathComponent("linked.gguf"))
        let shared = try WeightAudit.scan([item])
        precondition(shared.shared == 1 && shared.groups.isEmpty)
        try Data(repeating:3,count:6000).write(to:local.appendingPathComponent("copy.gguf"))
        let copies = try WeightAudit.scan([item])
        precondition(copies.groups.count == 1 && copies.groups[0].count == 2 && copies.redundant == 6000)
        precondition(pair.items.allSatisfy { $0.weightFiles.count == 1 })
        print("Model inventory and duplicate fixtures passed")
        if CommandLine.arguments.contains("--local") {
            let result = Inventory.readOllamaModels(at:fm.homeDirectoryForCurrentUser.appendingPathComponent(".ollama/models"))
            print(Dictionary(grouping:result.items,by:{ $0.scanIssue ?? "ok" }).mapValues(\.count))
        }
    }
}
