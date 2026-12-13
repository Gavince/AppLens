import Foundation

@main struct ProjectIndexTests {
    static func main() throws {
        let fm = FileManager.default
        let root = ScanCoverage.canonical(fm.temporaryDirectory).appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: root) }
        func put(_ path: String) throws {
            let url = root.appendingPathComponent(path)
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(repeating: 1, count: 5000).write(to: url)
        }
        for path in ["a/pyproject.toml","a/model.gguf","a/checkpoints/100/model.safetensors",
                     "a/.venv/pyvenv.cfg","a/.venv/hide.pt","a/datasets/train/shard.arrow",
                     "a/child/requirements.txt","a/child/training.log","b/child/.git/HEAD",
                     "b/child/outputs/adapter_config.json","b/child/outputs/model.safetensors",
                     "b/child/node_modules/pkg/model.gguf","external.h5"] { try put(path) }
        try fm.createSymbolicLink(at:root.appendingPathComponent("a/alias"),withDestinationURL:root)
        var index = ProjectIndex()
        index.scan([root,root.appendingPathComponent("a"),root.appendingPathComponent("a/datasets/train")])
        precondition(index.projects.count == 3 && index.assets.count == 6)
        precondition(index.assets.filter { $0.project?.path == root.path + "/a" }.count == 3)
        precondition(index.assets.filter { $0.project == nil }.count == 1)
        precondition(index.assets.first { $0.kind == .log }?.project?.path == root.path + "/a/child")
        precondition(index.assets.filter { $0.kind == .weights }.count == 1)
        precondition(index.assets.contains { $0.kind == .adapter })
        precondition(index.assets.contains { $0.kind == .checkpoint })
        precondition(index.projects[root.path + "/a"]?.sizes[.environment] != nil)
        index.scan([root.appendingPathComponent("b")])
        precondition(index.projects.count == 1 && index.assets.count == 1)
        print("Project index tests passed")
    }
}
