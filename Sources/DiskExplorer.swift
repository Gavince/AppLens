import SwiftUI
import CryptoKit
import Charts

struct SpaceEntry: Identifiable {
    let url: URL
    var bytes: Int64
    var count = 0
    var directory = true
    var id: String { url.path }
    var name: String { url.lastPathComponent }
}

struct DiskWalk {
    var entries: [SpaceEntry] = []
    var duplicates: [[URL]] = []
    var skipped = 0
    var shared = 0
    var similar: [[URL]] = []

    /// Fast 64 KiB head + 64 KiB tail fingerprint to filter out non-matching large files before full SHA-256.
    static func quickDigest(_ url: URL, size: Int64) throws -> String {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var initial = stat()
        guard fstat(fd, &initial) == 0, initial.st_mode & S_IFMT == S_IFREG,
              initial.st_nlink == 1, initial.st_size == size else { throw CocoaError(.fileReadUnknown) }
        let chunk = 65_536
        var hash = SHA256()
        if let head = try file.read(upToCount: chunk), !head.isEmpty {
            hash.update(data: head)
        }
        if size > Int64(chunk) {
            try file.seek(toOffset: UInt64(max(0, size - Int64(chunk))))
            if let tail = try file.read(upToCount: chunk), !tail.isEmpty {
                hash.update(data: tail)
            }
        }
        var end = stat()
        guard lstat(url.path, &end) == 0, initial.st_dev == end.st_dev,
              initial.st_ino == end.st_ino, end.st_nlink == 1,
              initial.st_mtimespec.tv_sec == end.st_mtimespec.tv_sec,
              initial.st_mtimespec.tv_nsec == end.st_mtimespec.tv_nsec else { throw CocoaError(.fileReadUnknown) }
        return Data(hash.finalize()).base64EncodedString()
    }

    static func digest(_ url: URL, size: Int64) throws -> String {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        defer { try? file.close() }
        var initial = stat()
        guard fstat(fd, &initial) == 0, initial.st_mode & S_IFMT == S_IFREG,
              initial.st_nlink == 1, initial.st_size == size else { throw CocoaError(.fileReadUnknown) }
        var hash = SHA256()
        var read: Int64 = 0
        while let data = try file.read(upToCount: 1<<20), !data.isEmpty {
            try Task.checkCancellation()
            hash.update(data: data)
            read += Int64(data.count)
        }
        var end = stat()
        guard read == size, lstat(url.path,&end) == 0, initial.st_dev == end.st_dev,
              initial.st_ino == end.st_ino, end.st_nlink == 1,
              initial.st_mtimespec.tv_sec == end.st_mtimespec.tv_sec,
              initial.st_mtimespec.tv_nsec == end.st_mtimespec.tv_nsec else { throw CocoaError(.fileReadUnknown) }
        return Data(hash.finalize()).base64EncodedString()
    }

    static func scan(_ root: URL, compare: Bool) throws -> Self {
        var output = Self()
        var files: [Int64:[URL]] = [:]
        var models: [String:[URL]] = [:]
        var links = FileLinkTracker()
        var info = stat()
        guard lstat(root.path,&info) == 0, info.st_mode & S_IFMT == S_IFDIR else { throw CocoaError(.fileReadUnknown) }
        let device = info.st_dev
        let fm = FileManager.default
        let children = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).sorted { $0.path < $1.path }
        for child in children {
            try Task.checkCancellation()
            var entry = SpaceEntry(url: child, bytes: 0)
            func visit(_ file: URL) -> Bool {
                var data = stat()
                guard lstat(file.path, &data) == 0 else { output.skipped += 1; return false }
                guard data.st_dev == device, data.st_flags & UInt32(SF_DATALESS) == 0 else {
                    output.skipped += 1; return false
                }
                if data.st_mode & S_IFMT == S_IFDIR { return true }
                guard data.st_mode & S_IFMT == S_IFREG else { return false }
                if data.st_nlink > 1 {
                    output.shared += 1
                    guard links.include(data) else { return false }
                }
                entry.count += 1
                entry.bytes += data.st_blocks * 512
                if compare && data.st_size >= 1_048_576 && data.st_nlink == 1 {
                    files[data.st_size,default: []].append(file)
                    if ["gguf","safetensors","mlmodel","bin"].contains(file.pathExtension.lowercased()) {
                        let key = file.deletingPathExtension().lastPathComponent.lowercased()
                            .replacingOccurrences(of: #"[-_. ](q[0-9].*|fp16|bf16|int[48]|[248]bit)$"#, with: "", options: .regularExpression)
                        models[key,default: []].append(file)
                    }
                }
                return false
            }
            entry.directory = visit(child)
            if entry.directory {
                if let walker = fm.enumerator(at: child, includingPropertiesForKeys: [], options: [],
                                              errorHandler: { _,_ in output.skipped += 1; return true }) {
                    for case let file as URL in walker {
                        try Task.checkCancellation()
                        if !visit(file) { walker.skipDescendants() }
                    }
                } else { output.skipped += 1 }
            }
            if entry.directory || entry.count > 0 { output.entries.append(entry) }
        }
        output.entries.sort { $0.bytes > $1.bytes }
        output.similar = models.values.filter { $0.count > 1 }
        for (size, urls) in files.sorted(by: { $0.key > $1.key }) where urls.count > 1 {
            let candidates: [[URL]]
            if size > 131_072 {
                var quick: [String:[URL]] = [:]
                for file in urls {
                    try Task.checkCancellation()
                    do { quick[try quickDigest(file, size: size), default: []].append(file) }
                    catch { output.skipped += 1 }
                }
                candidates = quick.values.filter { $0.count > 1 }
            } else {
                candidates = [urls]
            }
            for bucket in candidates {
                var groups: [String:[URL]] = [:]
                for file in bucket {
                    try Task.checkCancellation()
                    do { groups[try digest(file, size: size), default: []].append(file) }
                    catch { output.skipped += 1 }
                }
                output.duplicates += groups.values.filter { $0.count > 1 }
            }
        }
        try Task.checkCancellation()
        return output
    }
}

struct CapacityPoint: Codable {
    let date: Date
    let used: Int64
    let total: Int64
}

@MainActor final class DiskExplorer: ObservableObject {
    @Published var root = FileManager.default.homeDirectoryForCurrentUser
    @Published var result = DiskWalk()
    @Published var busy = false
    @Published var message = ""
    @Published var angle: Int64?
    @Published var style = 0
    @Published var days = 7
    @Published var completed: Date?
    @Published var compared = false
    @Published var history = (UserDefaults.standard.data(forKey: "diskDailyUsage").flatMap {
        try? JSONDecoder().decode([CapacityPoint].self, from: $0)
    }) ?? []
    private var worker: Task<DiskWalk, Error>?
    private var generation = UUID()

    func record(_ disk: DiskSpace, now: Date = Date()) {
        guard disk.total > 0 else { return }
        let date = Calendar.current.startOfDay(for: now)
        history = history.filter { $0.date < date && $0.date > date.addingTimeInterval(-91*86400) && $0.total == disk.total }
        history.append(CapacityPoint(date: date, used: disk.used, total: disk.total))
        UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: "diskDailyUsage")
    }

    func cancel() {
        worker?.cancel()
        generation = UUID()
        busy = false
        message = "已取消扫描"
    }

    func scan(_ url: URL, compare: Bool) {
        cancel()
        root = ScanCoverage.canonical(url)
        result = DiskWalk()
        angle = nil
        compared = compare
        completed = nil
        busy = true
        message = ""
        let token = generation
        let directory = root
        let job = Task.detached(priority: .utility) { try DiskWalk.scan(directory, compare: compare) }
        worker = job
        Task {
            let outcome = await job.result
            guard token == generation else { return }
            busy = false
            switch outcome {
            case .success(let value): result = value; completed = Date()
            case .failure(let error): message = error.localizedDescription
            }
        }
    }

    func choose(compare: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = root
        if panel.runModal() == .OK, let url = panel.url { scan(url, compare: compare) }
    }
}

extension ContentView {
    func diskExplorerArea(compare: Bool) -> some View {
        let root = explorer.root
        let walk = explorer.result
        let entries = walk.entries.filter { ui.query.isEmpty || $0.name.localizedCaseInsensitiveContains(ui.query) }
        return VStack(alignment: .leading, spacing: 12) {
            if compare {
                CleanupDiscoveryBanner(language: language) { navigate(.smartClean) }
            }
            HStack {
                Menu("位置") {
                    ForEach([("个人目录",""),("下载","Downloads"),("文档","Documents"),("图片","Pictures"),("视频","Movies"),("开发项目","Developer")], id: \.1) { title, path in
                        Button(title) { explorer.scan(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path), compare: compare) }
                    }
                    Divider()
                    ForEach(FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: .skipHiddenVolumes) ?? [], id: \.path) { url in
                        Button(url.path) { explorer.scan(url, compare: compare) }
                    }
                }.fixedSize()
                Button("上一级") { explorer.scan(root.deletingLastPathComponent(), compare: compare) }.disabled(root.path == "/")
                Text((root.path as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle).help(root.path)
                Spacer()
                Button("选择目录") { explorer.choose(compare: compare) }
                if explorer.busy {
                    ProgressView().controlSize(.small)
                    Button("取消") { explorer.cancel() }
                } else {
                    Button(compare ? "查找重复" : "扫描目录") { explorer.scan(root, compare: compare) }.buttonStyle(.borderedProminent)
                }
            }
            if !compare {
                HStack {
                    Picker("视图", selection: $explorer.style) {
                        Text("矩形图").tag(0); Text("环形图").tag(1); Text("列表").tag(2)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 220)
                    Spacer()
                    Button("应用体积图") { navigate(.map) }
                }
            }
            Text(compare ? "仅在本机对 ≥ 1 MiB 文件按大小及 SHA-256 比对。排除硬链接，不自动删除。"
                 : "按已分配块统计 · 不跟随符号链接，不跨卷 · 点击目录下钻，点击文件在访达中显示")
                .font(.callout).foregroundStyle(T.text2)
            if explorer.busy || explorer.completed == nil || explorer.compared != compare {
                ContentUnavailableView(explorer.busy ? "正在扫描…" : explorer.message.isEmpty ? "选择磁盘或目录开始" : explorer.message, systemImage: "externaldrive")
            } else {
                if let completed = explorer.completed {
                    Text("扫描于 " + completed.formatted(date: .abbreviated, time: .shortened)).font(.caption).foregroundStyle(T.text2)
                }
                Text("已扫描 \(walk.entries.reduce(0) { $0 + $1.count }) 个文件 · \(humanSize(walk.entries.reduce(0) { $0 + $1.bytes })) · 硬链接 \(walk.shared) 项 · 跳过或无法读取 \(walk.skipped) 项")
                    .font(.caption).foregroundStyle(T.text2)
                Divider()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        if compare {
                            duplicateRows("内容相同", walk.duplicates)
                            duplicateRows("模型名称相近 · 量化版本可能不同", walk.similar)
                        } else {
                            if explorer.style != 2 && !entries.isEmpty { diskChart(entries) }
                            ForEach(entries) { entry in
                                Button { openDiskEntry(entry) } label: {
                                    HStack {
                                        Image(systemName: entry.directory ? "folder.fill" : "doc").foregroundStyle(T.blue)
                                        Text(entry.name).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        if entry.directory { Text("\(entry.count) 个文件").foregroundStyle(T.text2) }
                                        Text(humanSize(entry.bytes)).monospacedDigit().frame(width: 96, alignment: .trailing)
                                    }.padding(6).contentShape(Rectangle())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }.padding(18)
    }

    private func duplicateRows(_ title: String, _ groups: [[URL]]) -> some View {
        let matches = groups.filter { group in ui.query.isEmpty || group.contains { $0.path.localizedCaseInsensitiveContains(ui.query) } }
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(title) · \(matches.count) 组").font(.headline)
            Text("共享存储块可能影响实际释放量。请在访达中确认文件及项目引用。").font(.caption).foregroundStyle(T.text2)
            ForEach(matches, id: \.self) { group in
                Divider()
                ForEach(group, id: \.self) { file in
                    Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: {
                        Label((file.path as NSString).abbreviatingWithTildeInPath, systemImage: "doc.on.doc").lineLimit(1).truncationMode(.middle)
                    }.buttonStyle(.plain).help(file.path)
                }
            }
        }
    }

    private func openDiskEntry(_ entry: SpaceEntry) {
        if entry.directory { ui.query = ""; explorer.scan(entry.url, compare: false) }
        else { NSWorkspace.shared.activateFileViewerSelecting([entry.url]) }
    }

    private func diskChart(_ entries: [SpaceEntry]) -> some View {
        let data = Array(entries.filter { $0.bytes > 0 }.prefix(20))
        let colors = [T.blue,T.teal,T.purple,T.amber,T.green]
        return VStack(alignment: .leading) {
            Text("当前筛选 · 前 \(data.count) 项的相对占用").font(.caption).foregroundStyle(T.text2)
            if explorer.style == 0 {
                GeometryReader { geo in
                    let rects = squarify(values: data.map { Double($0.bytes) }, in: CGRect(origin: .zero,size: geo.size))
                    ForEach(data.indices, id: \.self) { i in
                        let rect = rects[i]
                        Button { openDiskEntry(data[i]) } label: {
                            RoundedRectangle(cornerRadius: 6).fill(colors[i % colors.count].opacity(0.18))
                                .overlay {
                                    if rect.width > 70 && rect.height > 44 {
                                        VStack { Text(data[i].name).lineLimit(1); Text(humanSize(data[i].bytes)).bold() }.padding(5)
                                    }
                                }
                        }.buttonStyle(.plain).frame(width: max(0,rect.width-3),height: max(0,rect.height-3))
                            .position(x: rect.midX,y: rect.midY).help(data[i].name + " · " + humanSize(data[i].bytes))
                    }
                }.frame(height: 260)
            } else {
                Chart(data) { entry in
                    SectorMark(angle: .value("占用",entry.bytes), innerRadius: .ratio(0.61), angularInset: 1)
                        .foregroundStyle(by: .value("目录",entry.name))
                }.frame(height: 250).chartLegend(position: .trailing)
                    .chartAngleSelection(value: $explorer.angle)
                if let angle = explorer.angle {
                    let selected = data.indices.first { i in data.prefix(i+1).reduce(Int64(0)) { $0 + $1.bytes } > angle }
                    if let selected {
                        Button(data[selected].name + " · " + humanSize(data[selected].bytes) + " ↗") { openDiskEntry(data[selected]) }
                    }
                }
            }
        }
    }
}
