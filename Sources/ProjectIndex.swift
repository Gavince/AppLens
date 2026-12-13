import Foundation

enum AssetCategory: String, CaseIterable {
    case weights = "模型权重", dataset = "数据集", checkpoint = "训练快照", adapter = "微调产物", log = "训练日志"
    case environment = "开发环境", other = "代码与其他"
    var ai: Bool { self != .environment && self != .other }
    var icon: String {
        switch self {
        case .weights: return "brain.head.profile"
        case .dataset: return "cylinder"
        case .checkpoint: return "clock.arrow.circlepath"
        case .adapter: return "slider.horizontal.3"
        case .log: return "doc.text"
        case .environment: return "terminal"
        case .other: return "folder"
        }
    }

    static func classify(_ url: URL, directory: Bool) -> Self? {
        let name = url.lastPathComponent.lowercased()
        if directory {
            if name.hasPrefix("checkpoint-") || name.hasPrefix("checkpoint_") { return .checkpoint }
            if ["datasets","dataset","data_sets"].contains(name) { return .dataset }
            if ["tensorboard","wandb"].contains(name) { return .log }
            if ["lora","adapters","adapter"].contains(name) { return .adapter }
            if name.hasSuffix(".mlpackage") { return .weights }
            return nil
        }
        if name.hasPrefix("events.out.tfevents") || ["trainer_state.json","train.log","training.log","metrics.jsonl"].contains(name) { return .log }
        if name.hasPrefix("adapter_model.") || name == "adapter_config.json" { return .adapter }
        switch url.pathExtension.lowercased() {
        case "ckpt": return .checkpoint
        case "safetensors","gguf","pt","pth","onnx","mlmodel": return .weights
        case "parquet","arrow","hdf5","h5","jsonl": return .dataset
        default: return nil
        }
    }
}

struct ProjectAsset: Identifiable {
    let url: URL
    let project: URL?
    let kind: AssetCategory
    let bytes: Int64
    let modified: Date
    let reason: String
    var id: String { url.path }
}

struct IndexedProject: Identifiable {
    let url: URL
    let marker: String
    var sizes: [AssetCategory:Int64] = [:]
    var id: String { url.path }
    var bytes: Int64 { sizes.values.reduce(0,+) }
}

struct ProjectIndex {
    static func roots(home: URL, extra: [String]) -> [URL] {
        ["Developer","Projects","Code","Workspace","Github"].map { home.appendingPathComponent($0) }
            + extra.map { URL(fileURLWithPath: $0) }
    }

    var environments: [URL:(bytes: Int64, unreadable: Set<String>)] = [:]
    var projects: [String:IndexedProject] = [:]
    var assets: [ProjectAsset] = []
    var coverage = ScanCoverage([])
    private var grouped = Set<String>()
    let revision = UUID()
    var referenceFiles: [(URL,URL)] = []
    var referenceLimit = false
    var limited = 0
    private var seen = Set<String>()
    private let markers = [".git","pyproject.toml","requirements.txt","Pipfile","package.json","Cargo.toml","Package.swift","environment.yml","setup.py","go.mod"]

    mutating func scan(_ requested: [URL]) {
        self = ProjectIndex()
        let roots = Array(Set(requested.map(ScanCoverage.canonical))).sorted { $0.path.count < $1.path.count }
        coverage = ScanCoverage(roots)
        for root in roots {
            if grouped.contains(where: { root.path == $0 || root.path.hasPrefix($0 + "/") }) {
                coverage.scanned.insert(root.path)
            } else { walk(root, parent: nil, depth: 0) }
        }
        seen.removeAll()
        grouped.removeAll()
        assets.sort { $0.bytes > $1.bytes }
    }

    private mutating func walk(_ dir: URL, parent: URL?, depth: Int) {
        guard seen.insert(dir.path).inserted else { return }
        guard let files = coverage.contents(dir, expected: depth > 0) else { return }
        let names = Set(files.map(\.lastPathComponent))
        if names.contains("pyvenv.cfg") || names.contains("conda-meta") {
            let measurement = Inventory.measureDirectory(dir)
            environments[dir] = measurement
            coverage.unreadable.formUnion(measurement.unreadable)
            grouped.insert(dir.path)
            return
        }
        let marker = markers.first { name in
            guard names.contains(name) else { return false }
            var s = stat()
            guard lstat(dir.appendingPathComponent(name).path, &s) == 0 else { return false }
            return s.st_mode & S_IFMT == S_IFREG || (name == ".git" && s.st_mode & S_IFMT == S_IFDIR)
        }
        var owner = parent
        if let marker {
            owner = dir
            projects[dir.path] = IndexedProject(url: dir, marker: marker)
        }
        let snapshots = ["checkpoints","checkpoint"].contains(dir.lastPathComponent.lowercased())
        for file in files {
            let name = file.lastPathComponent
            guard ![".git",".Trash",".cache","__pycache__",".DS_Store"].contains(name) else { continue }
            var info = stat()
            guard lstat(file.path, &info) == 0 else { coverage.unreadable.insert(file.path); continue }
            let folder = info.st_mode & S_IFMT == S_IFDIR
            guard folder || info.st_mode & S_IFMT == S_IFREG else { continue }
            var kind = AssetCategory.classify(file, directory: folder)
            var reason = folder ? "目录名称" : "文件名或扩展名"
            if snapshots { kind = .checkpoint; reason = "位于快照目录" }
            if folder {
                if ["node_modules",".build","target","Pods","build","dist"].contains(name) {
                    kind = .other
                } else if FileManager.default.fileExists(atPath: file.appendingPathComponent("pyvenv.cfg").path)
                    || FileManager.default.fileExists(atPath: file.appendingPathComponent("conda-meta/history").path) {
                    kind = .environment
                } else if FileManager.default.fileExists(atPath: file.appendingPathComponent("adapter_config.json").path) {
                    kind = .adapter
                    reason = "包含 adapter_config.json"
                }
                if kind == nil {
                    if name.hasPrefix(".") || name.hasSuffix(".app") || name == "Library" { continue }
                    if depth >= (owner == nil ? 5 : 14) { limited += 1; continue }
                    walk(file, parent: owner, depth: depth+1)
                    continue
                }
            }
            if let owner, !folder, info.st_size > 0, !name.hasPrefix("."),
               ["py","js","ts","tsx","jsx","swift","go","rs","sh","json","yaml","yml","toml"].contains(file.pathExtension.lowercased()),
               !["secret","credential","token","password","private","key","lock","auth"].contains(where:{ name.lowercased().contains($0) }) {
                if referenceFiles.count < 12000 && info.st_size <= 524288 { referenceFiles.append((owner,file)) }
                else { referenceLimit = true }
            }
            let category = kind ?? .other
            guard owner != nil || category.ai || category == .environment else { continue }
            let bytes: Int64
            if folder {
                grouped.insert(file.path)
                let measured = Inventory.measureDirectory(file)
                coverage.unreadable.formUnion(measured.unreadable)
                if category == .environment { environments[file] = measured }
                bytes = measured.bytes
            } else {
                bytes = Int64(info.st_blocks) * 512
            }
            if let owner { projects[owner.path]?.sizes[category, default: 0] += bytes }
            if category.ai {
                assets.append(ProjectAsset(url: file, project: owner, kind: category, bytes: bytes,
                    modified: Date(timeIntervalSince1970: Double(info.st_mtimespec.tv_sec)), reason: reason))
            }
        }
    }
}
