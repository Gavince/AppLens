import SwiftUI
import CryptoKit

struct WeightAudit {
    struct File {
        let url: URL
        let owner: String
        let size: Int64
        let identity: String
        let modified: timespec
        let linked: Bool

        init?(_ url:URL, owner:String) {
            var info = stat()
            guard lstat(url.path,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size > 0 else { return nil }
            self.url = url
            self.owner = owner
            size = info.st_size
            identity = "\(info.st_dev):\(info.st_ino)"
            modified = info.st_mtimespec
            linked = info.st_nlink > 1
        }

        func digest() throws -> SHA256.Digest {
            let fd = open(url.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
            let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer { try? handle.close() }
            func verify() throws {
                var info = stat()
                guard fstat(fd,&info) == 0, "\(info.st_dev):\(info.st_ino)" == identity,
                      info.st_size == size, info.st_mtimespec.tv_sec == modified.tv_sec,
                      info.st_mtimespec.tv_nsec == modified.tv_nsec else { throw CocoaError(.fileReadCorruptFile) }
            }
            try verify()
            var hash = SHA256()
            var remaining = size
            while remaining > 0 {
                try Task.checkCancellation()
                guard let chunk = try handle.read(upToCount:min(2_097_152,Int(remaining))), !chunk.isEmpty else {
                    throw CocoaError(.fileReadCorruptFile)
                }
                hash.update(data:chunk)
                remaining -= Int64(chunk.count)
            }
            try verify()
            return hash.finalize()
        }
    }

    var groups: [[File]] = []
    var skipped = 0
    var shared = 0
    var count = 0
    var redundant: Int64 {
        groups.reduce(0) { sum, group in
            let independent = group.filter { !$0.linked }
            let copies = independent.count - (independent.count == group.count ? 1 : 0)
            return sum + Int64(max(0,copies)) * group[0].size
        }
    }

    static func scan(_ items:[LocalModelItem]) throws -> Self {
        var report = Self()
        var seen = Set<String>()
        var sizes: [Int64:[File]] = [:]
        func add(_ url:URL, _ item:LocalModelItem) {
            guard let file = File(url,owner:item.displayName) else { report.skipped += 1; return }
            guard seen.insert(file.identity).inserted else { report.shared += 1; return }
            sizes[file.size,default:[]].append(file)
        }
        for item in items where item.provider != .hfDataset {
            try Task.checkCancellation()
            if item.provider == .ollama {
                for url in item.weightFiles { add(url,item) }
                continue
            }
            let base = item.url.resolvingSymlinksInPath().path + "/"
            var failures = 0
            let options: FileManager.DirectoryEnumerationOptions = item.provider == .custom ?
                [.skipsHiddenFiles,.skipsSubdirectoryDescendants] : [.skipsHiddenFiles]
            guard let files = FileManager.default.enumerator(at:item.url,includingPropertiesForKeys:nil,
                options:options,errorHandler:{ _,_ in failures += 1; return true }) else { report.skipped += 1; continue }
            for case let url as URL in files {
                try Task.checkCancellation()
                guard ["gguf","safetensors"].contains(url.pathExtension.lowercased()) else { continue }
                let resolved = url.resolvingSymlinksInPath()
                guard resolved.path.hasPrefix(base) else { report.skipped += 1; continue }
                add(resolved,item)
            }
            report.skipped += failures
        }
        report.count = seen.count
        for candidates in sizes.values where candidates.count > 1 {
            var byHash: [SHA256.Digest:[File]] = [:]
            for file in candidates {
                try Task.checkCancellation()
                do { byHash[try file.digest(),default:[]].append(file) }
                catch { try Task.checkCancellation(); report.skipped += 1 }
            }
            report.groups += byHash.values.filter { $0.count > 1 }
        }
        report.groups.sort { $0[0].size > $1[0].size }
        return report
    }
}

private final class AuditState: ObservableObject {
    @Published var visible = false
    @Published var report: WeightAudit?
    @Published var job: Task<Void,Never>?
}

struct WeightAuditButton: View {
    let items:[LocalModelItem]
    @StateObject private var state = AuditState()

    var body: some View {
        Button("重复检查") { state.visible = true }
            .sheet(isPresented:$state.visible,onDismiss:{ state.job?.cancel(); state.job = nil; state.report = nil }) {
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        Text("重复权重检查").font(.title2.bold())
                        Spacer()
                        Button("完成") { state.visible = false }
                    }
                    Text("检查全部已扫描模型的 GGUF、Safetensors 和 Ollama 模型分片。仅对同等大小的文件逐块计算 SHA-256，大文件可能需要几分钟。")
                        .foregroundStyle(.secondary)
                    if let report = state.report {
                        Text("\(report.groups.count) 组相同内容 · 冗余文件大小 " + humanSize(report.redundant)).font(.headline)
                        Text("共 \(report.count) 个独立文件 · 合并 \(report.shared) 次共享引用 · 跳过 \(report.skipped) 项")
                        Text("按文件长度估算，排除多重硬链接。磁盘克隆、共享分片可能使实际释放量更小。请保留至少一份，勿直接删除缓存分片。").foregroundStyle(.secondary)
                        ScrollView {
                            LazyVStack(alignment:.leading,spacing:12) {
                                ForEach(report.groups.indices,id:\.self) { i in
                                    let group = report.groups[i]
                                    Text("第 \(i+1) 组 · 每份 " + humanSize(group[0].size)).font(.headline)
                                    ForEach(group,id:\.identity) { file in
                                        HStack {
                                            VStack(alignment:.leading) {
                                                Text(file.owner + (file.linked ? " · 硬链接" : ""))
                                                Text(file.url.path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(file.url.path)
                                            }
                                            Spacer()
                                            Button("定位") { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
                                        }
                                    }
                                    Divider()
                                }
                            }
                        }
                    } else { Spacer() }
                    if let job = state.job {
                        HStack { ProgressView().controlSize(.small); Text("正在核对本地权重…"); Button("取消") { job.cancel(); state.job = nil } }
                    } else {
                        Button(state.report == nil ? "开始检查" : "重新检查") {
                            state.report = nil
                            let snapshot = items
                            state.job = Task {
                                let worker = Task.detached(priority:.utility) { try WeightAudit.scan(snapshot) }
                                let result = await withTaskCancellationHandler { try? await worker.value } onCancel: { worker.cancel() }
                                if !Task.isCancelled { state.report = result; state.job = nil }
                            }
                        }.buttonStyle(.borderedProminent)
                    }
                }.padding(22).frame(width:600,height:465)
            }
    }
}
