import Foundation

enum ModelLibrary: String, CaseIterable, Identifiable {
    case huggingFace, ollama, lmStudio, custom

    var id: Self { self }

    var title: String {
        switch self {
        case .huggingFace: return "Hugging Face"
        case .ollama: return "Ollama"
        case .custom: return "自定义权重"
        case .lmStudio: return "LM Studio"
        }
    }

    var folderDescription: String {
        switch self {
        case .huggingFace: return "选择包含 models-- 或 datasets-- 目录的 hub 文件夹。"
        case .custom: return "选择本地模型文件夹。只读扫描 GGUF 和 Safetensors，跳过已配置的缓存目录。"
        case .ollama: return "选择包含 manifests 和 blobs 的 models 文件夹。"
        case .lmStudio: return "选择包含发布者和模型仓库的 models 文件夹。"
        }
    }

    func roots(override: String?, environment: [String: String], home: String) -> [URL] {
        let paths: [String]
        if let override {
            paths = [override]
        } else {
            switch self {
            case .huggingFace:
                let cache = environment["XDG_CACHE_HOME"] ?? home + "/.cache"
                let hfHome = environment["HF_HOME"] ?? cache + "/huggingface"
                paths = [environment["HF_HUB_CACHE"] ?? environment["HUGGINGFACE_HUB_CACHE"] ?? hfHome + "/hub"]
            case .ollama:
                paths = [environment["OLLAMA_MODELS"] ?? home + "/.ollama/models"]
            case .custom: paths = []
            case .lmStudio:
                paths = [home + "/.lmstudio/models", home + "/.cache/lm-studio/models"]
            }
        }
        return paths.filter { !$0.isEmpty }.map {
            URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true)
        }
    }

    static func isDirectory(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink == false
    }

    static func containsWeights(at repo: URL, coverage: inout ScanCoverage, control: ScanControl? = nil) -> Bool {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        var unreadable: Set<String> = []
        guard let entries = FileManager.default.enumerator(at: repo, includingPropertiesForKeys: keys,
                                                           options: [.skipsHiddenFiles], errorHandler: { url, _ in
            unreadable.insert(url.path)
            return true
        }) else {
            coverage.unreadable.insert(repo.path)
            return false
        }
        defer { coverage.unreadable.formUnion(unreadable) }
        for case let url as URL in entries {
            guard control?.checkpoint() != false else { return false }
            guard ["gguf", "safetensors"].contains(url.pathExtension.lowercased()),
                  let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  values.isSymbolicLink == false else { continue }
            return true
        }
        return false
    }
}

extension ModelLibrary {
    // Group sibling files for multi-shard models. Never charge unrelated project files.
    static func weightFolders(root: URL, excluding roots: [URL], coverage: inout ScanCoverage, control: ScanControl? = nil) -> [(URL,Int64)] {
        let root = ScanCoverage.canonical(root)
        let roots = roots.map(ScanCoverage.canonical)
        guard !roots.contains(where: { root.path == $0.path || root.path.hasPrefix($0.path + "/") }) else { return [] }
        let excluded = Set(roots.map(\.path))
        var result: [(URL,Int64)] = []
        var queue = [root]
        let keys: [URLResourceKey] = [.isDirectoryKey,.isSymbolicLinkKey,.isPackageKey]
        while let dir = queue.popLast() {
            guard control?.checkpoint() != false else { return [] }
            guard let entries = coverage.contents(dir,keys:keys,options:[.skipsHiddenFiles],expected:true) else { continue }
            var bytes: Int64 = 0
            var found = false
            for url in entries where !excluded.contains(url.path) {
                guard control?.checkpoint() != false else { return [] }
                guard let info = try? url.resourceValues(forKeys:Set(keys)) else {
                    coverage.unreadable.insert(url.path)
                    continue
                }
                if info.isSymbolicLink == true { continue }
                if info.isDirectory == true {
                    if info.isPackage != true { queue.append(url) }
                    continue
                }
                guard ["gguf","safetensors"].contains(url.pathExtension.lowercased()) else { continue }
                var st = stat()
                guard lstat(url.path,&st) == 0, st.st_mode & S_IFMT == S_IFREG else {
                    coverage.unreadable.insert(url.path)
                    continue
                }
                found = true
                bytes += Int64(st.st_blocks) * 512
            }
            if found { result.append((dir,bytes)) }
        }
        return result
    }
}
