import Foundation

@main
struct StorageExplorerTests {
    static func main() throws {
        let disk = DiskSpace.capacity(total: 100, free: 10, important: 30)
        precondition(disk.free == 10 && disk.available == 30 && disk.used == 70)
        precondition(DiskSpace.capacity(total: 100, free: 10, important: 0).available == 10)
        precondition(DiskSpace.capacity(total: 100, free: nil, important: nil).total == 0)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent("model")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let a = folder.appendingPathComponent("demo-Q4.gguf")
        let b = folder.appendingPathComponent("demo-Q8.gguf")
        let preview = CleanupPreview(title: "test", items: [folder, a, folder].map {
            CleanupPreviewItem(url: $0, name: "", bytes: 50, reason: "", impact: "")
        }, perform: {})
        precondition(preview.occupiedBytes == 50)
        let copy = root.appendingPathComponent("copy")
        let hard = root.appendingPathComponent("hard")
        let link = root.appendingPathComponent("link")
        let bytes = Data(repeating: 17, count: 1048576)
        try bytes.write(to: a)
        try Data(repeating: 16, count: bytes.count).write(to: b)
        try bytes.write(to: copy)
        try fm.createSymbolicLink(at: link, withDestinationURL: folder)
        let first = try DiskWalk.scan(root, compare: true)
        precondition(first.duplicates.count == 1 && Set(first.duplicates[0].map { $0.resolvingSymlinksInPath().path }) == Set([a,copy].map { $0.resolvingSymlinksInPath().path }))
        precondition(first.similar.count == 1 && first.entries.reduce(0) { $0 + $1.count } == 3)
        try fm.linkItem(at: copy, to: hard)
        let second = try DiskWalk.scan(root, compare: true)
        precondition(second.duplicates.isEmpty && second.shared == 2)
        precondition(second.entries.reduce(0) { $0 + $1.count } == 3)
        let roots = StorageRoot.group(["/a","/a/child","/a","/ab"].map {
            StorageRoot(path: $0, name: $0, bytes: 5, page: .models)
        })
        precondition(roots.count == 2 && roots.flatMap { $0.children }.count == 1)
        print("Storage explorer fixtures passed")
    }
}
