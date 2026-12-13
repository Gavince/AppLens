import Foundation

struct DevEntry: Identifiable {
    enum Kind: String, CaseIterable {
        case environment = "虚拟环境", interpreter = "解释器", tool = "命令行软件"
    }
    var id: String { kind.rawValue + url.path }
    let kind: Kind
    let url: URL
    let name: String
    let source: String
    var version = ""
    var executable: URL?
    var project: URL?
    var packages: [String] = []
    var bytes: Int64?
    var pids: [Int32] = []
    var command: String?
    var removable: ProjectArtifactItem?

    var frameworks: [String] {
        packages.filter { ["torch", "mlx", "transformers", "tensorflow", "jax", "accelerate", "peft", "diffusers", "lerobot"]
            .contains($0.split(separator: " ").first?.lowercased() ?? "") }
    }
    func matches(_ query: String) -> Bool {
        query.isEmpty || [name, source, version, url.path, executable?.path ?? "", project?.path ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(query) }
            || packages.contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

struct DevSnapshot {
    var index = ProjectIndex()
    var entries: [DevEntry] = []
    var coverage = ScanCoverage([])
    var pythonPaths: [String] = []
    var pythonTargets = Set<String>()
    var processInfoAvailable = false
}

struct DevelopmentScanner {
    let home: URL
    let prefixes: [URL]
    let path: String
    private let fm = FileManager.default
    private var result = DevSnapshot()
    private var recorded = Set<String>()
    private var processes: [(Int32, String)] = []

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         prefixes: [URL] = ["/opt/homebrew", "/usr/local"].map { URL(fileURLWithPath: $0) },
         path: String = ProcessInfo.processInfo.environment["PATH"] ?? "") {
        self.home = home
        self.prefixes = prefixes
        self.path = path
    }

    static func processPaths() -> [(Int32, String)] {
        Inventory.run("/bin/ps", ["-axww", "-o", "pid=,comm="]).split(separator: "\n").compactMap {
            let parts = $0.split(separator: " ", maxSplits: 1)
            guard parts.count == 2, let pid = Int32(parts[0]) else { return nil }
            let name = parts[1].trimmingCharacters(in: .whitespaces)
            return name.hasPrefix("/") ? (pid, name) : nil
        }
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    private func regular(_ url: URL) -> Bool {
        var st = stat()
        return lstat(url.path, &st) == 0 && st.st_mode & S_IFMT == S_IFREG
    }

    private mutating func metadata(_ url: URL) -> String {
        guard regular(url) else { return "" }
        do {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            return String(decoding: try file.read(upToCount: 256 * 1024) ?? Data(), as: UTF8.self)
        } catch {
            result.coverage.unreadable.insert(url.path)
            return ""
        }
    }

    private mutating func children(_ dir: URL, root: Bool = false, required: Bool = false) -> [URL] {
        if root && !result.coverage.roots.contains(dir.path) { result.coverage.roots.append(dir.path) }
        return result.coverage.contents(dir, expected: required) ?? []
    }

    private mutating func record(_ entry: DevEntry, measure: Bool = false) {
        guard recorded.insert(entry.id).inserted else { return }
        var item = entry
        if measure {
            let size = result.index.environments[item.url] ?? Inventory.measureDirectory(item.url)
            result.coverage.unreadable.formUnion(size.unreadable)
            if size.unreadable.isEmpty { item.bytes = size.bytes }
        }
        item.pids = processes.filter {
            $0.1 == item.url.path || $0.1 == item.executable?.path || $0.1.hasPrefix(item.url.path + "/")
        }.map { $0.0 }
        if item.kind == .environment, item.pids.isEmpty, result.processInfoAvailable,
           let project = item.project, let bytes = item.bytes,
           ProjectArtifactKind.detect(at: item.url, in: project) == .pythonVenv,
           let identity = ProjectDirectoryIdentity(item.url) {
            item.removable = ProjectArtifactItem(projectName: project.lastPathComponent, projectURL: project,
                artifactName: item.url.lastPathComponent, artifactURL: item.url, kind: .pythonVenv,
                directoryIdentity: identity, size: bytes, lastActive: nil)
        }
        result.entries.append(item)
    }

    private static func quoted(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private mutating func python(_ dir: URL, source: String, standalone: Bool = false) {
        let cfg = dir.appendingPathComponent("pyvenv.cfg")
        let conda = regular(dir.appendingPathComponent("conda-meta/history"))
        let venv = regular(cfg)
        let exe = ["bin/python3", "bin/python"].map { dir.appendingPathComponent($0) }
            .first { fm.isExecutableFile(atPath: $0.path) }
        guard venv || conda || (standalone && exe != nil) else { return }
        let kind: DevEntry.Kind = venv || conda ? .environment : .interpreter
        guard !recorded.contains(kind.rawValue + dir.path) else { return }
        let parent = dir.deletingLastPathComponent()
        let project = !conda && venv && ["pyproject.toml", "requirements.txt", "Pipfile", "uv.lock", ".git"]
            .contains { exists(parent.appendingPathComponent($0)) } ? parent : nil
        let config = metadata(cfg)
        let provider = conda ? "Conda" : config.contains("uv =") ? "uv" : source
        var item = DevEntry(kind: kind, url: dir, name: project?.lastPathComponent ?? dir.lastPathComponent,
                            source: provider, executable: exe, project: project)
        let fields = config.split(separator: "\n").map { $0.split(separator: "=", maxSplits: 1).map {
            $0.trimmingCharacters(in: .whitespaces)
        }}
        item.version = fields.first { $0.count == 2 && ["version", "version_info"].contains($0[0]) }?.last ?? ""
        for lib in children(dir.appendingPathComponent("lib")) where lib.lastPathComponent.hasPrefix("python3.") {
            let site = lib.appendingPathComponent("site-packages")
            if item.version.isEmpty { item.version = String(lib.lastPathComponent.dropFirst(6)) }
            for dist in children(site) where dist.pathExtension == "dist-info" {
                let pair = dist.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 1)
                if pair.count == 2 { item.packages.append(pair.joined(separator: " ")) }
            }
        }
        item.packages.sort { $0.localizedStandardCompare($1) == .orderedAscending }
        if conda { item.command = "conda activate " + Self.quoted(dir.path) }
        else if venv && regular(dir.appendingPathComponent("bin/activate")) {
            item.command = "source " + Self.quoted(dir.appendingPathComponent("bin/activate").path)
        }
        record(item, measure: !conda || !exists(dir.appendingPathComponent("envs")))
    }

    private mutating func tools(_ root: URL, source: String, command: String) {
        var folders = children(root, root: true)
        if source == "npm" {
            folders = folders.flatMap { $0.lastPathComponent.hasPrefix("@") && ProjectDirectoryIdentity($0) != nil
                ? children($0) : [$0] }
        }
        for dir in folders where ProjectDirectoryIdentity(dir) != nil {
            let name = String(dir.path.dropFirst(root.path.count + 1))
            guard name.range(of: #"^(@[a-zA-Z0-9_][a-zA-Z0-9_.-]*/)?[a-zA-Z0-9_][a-zA-Z0-9_@.+-]*$"#,
                             options: .regularExpression) != nil else { continue }
            var version = ""
            if source == "Homebrew" {
                let kegs = children(dir).filter { regular($0.appendingPathComponent("INSTALL_RECEIPT.json")) }
                guard !kegs.isEmpty else { continue }
                version = kegs.map(\.lastPathComponent).sorted().joined(separator: ", ")
            } else if source == "npm" {
                let data = Data(metadata(dir.appendingPathComponent("package.json")).utf8)
                guard let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      manifest["name"] as? String == name else { continue }
                version = manifest["version"] as? String ?? ""
            } else {
                guard regular(dir.appendingPathComponent(source == "pipx" ? "pipx_metadata.json" : "uv-receipt.toml")) else { continue }
            }
            record(DevEntry(kind: .tool, url: dir, name: name, source: source, version: version,
                            command: command + " " + Self.quoted(name)), measure: true)
        }
    }

    mutating func scan(extra: [String], processes: [(Int32, String)]) -> DevSnapshot {
        result.index.scan(ProjectIndex.roots(home: home, extra: extra))
        result.coverage = result.index.coverage
        self.processes = processes
        result.processInfoAvailable = !processes.isEmpty
        for (folder, source) in [(".pyenv/versions","pyenv"), (".local/share/uv/python","uv"),
                                  (".virtualenvs","virtualenv"), ("Library/Caches/pypoetry/virtualenvs","Poetry"),
                                  (".conda/envs","Conda")] {
            for dir in children(home.appendingPathComponent(folder), root: true) where ProjectDirectoryIdentity(dir) != nil {
                python(dir, source: source, standalone: ["pyenv", "uv"].contains(source))
            }
        }
        for name in ["miniconda3", "anaconda3", "miniforge3", "mambaforge"] {
            for base in [home, URL(fileURLWithPath: "/opt")] {
                let dir = base.appendingPathComponent(name)
                python(dir, source: "Conda")
                for child in children(dir.appendingPathComponent("envs"), root: true) where ProjectDirectoryIdentity(child) != nil {
                    python(child, source: "Conda")
                }
            }
        }
        for line in metadata(home.appendingPathComponent(".conda/environments.txt")).split(separator: "\n") where line.hasPrefix("/") {
            let dir = URL(fileURLWithPath: String(line))
            if regular(dir.appendingPathComponent("conda-meta/history")) { python(ScanCoverage.canonical(dir), source: "Conda") }
        }
        for dir in result.index.environments.keys { python(dir, source: "venv") }

        for dir in children(URL(fileURLWithPath: "/Library/Frameworks/Python.framework/Versions"), root: true)
            where ProjectDirectoryIdentity(dir) != nil {
            python(dir, source: "Python.org", standalone: true)
        }
        let bins = path.split(separator: ":").filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: String($0)) }
        for bin in bins + prefixes.map({ $0.appendingPathComponent("bin") }) + [URL(fileURLWithPath: "/usr/bin")] {
            let exe = bin.appendingPathComponent("python3")
            guard fm.isExecutableFile(atPath: exe.path) else { continue }
            let target = ScanCoverage.canonical(exe)
            if bins.contains(bin), !result.pythonPaths.contains(exe.path) {
                result.pythonPaths.append(exe.path)
                result.pythonTargets.insert(target.path)
            }
            if !result.entries.contains(where: { $0.executable.map(ScanCoverage.canonical) == target && $0.kind == .interpreter }) {
                record(DevEntry(kind: .interpreter, url: target, name: target.lastPathComponent,
                                source: exe.path == "/usr/bin/python3" ? "系统入口" : "python3", executable: exe))
            }
        }
        for prefix in prefixes {
            tools(prefix.appendingPathComponent("Cellar"), source: "Homebrew", command: prefix.path + "/bin/brew uninstall")
        }
        for prefix in prefixes + [home.appendingPathComponent(".npm-global"), home.appendingPathComponent(".local")] {
            tools(prefix.appendingPathComponent("lib/node_modules"), source: "npm",
                  command: "npm uninstall -g --prefix " + Self.quoted(prefix.path))
        }
        for folder in [".local/share/pipx/venvs", ".local/pipx/venvs"] {
            tools(home.appendingPathComponent(folder), source: "pipx", command: "pipx uninstall")
        }
        tools(home.appendingPathComponent(".local/share/uv/tools"), source: "uv", command: "uv tool uninstall")
        result.entries.sort { ($0.bytes ?? 0) > ($1.bytes ?? 0) }
        return result
    }
}
