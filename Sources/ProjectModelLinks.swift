import SwiftUI

struct ProjectModelLinks {
    struct Hit: Identifiable {
        let project: URL
        let file: URL
        let line: Int
        var id: String { file.path }
    }
    var matches: [String:[Hit]] = [:]
    var partial = false
    var checked = 0

    static func scan(_ index: ProjectIndex, models: [LocalModelItem]) -> Self {
        var result = Self()
        result.partial = index.limited > 0 || !index.coverage.unreadable.isEmpty || index.referenceLimit
        var keys: [String:Set<String>] = [:]
        for item in models where item.provider != .hfDataset {
            if item.provider == .ollama || item.displayName.contains("/") {
                keys[item.displayName,default:[]].insert(item.id)
            }
            if item.provider == .ollama && item.displayName.hasSuffix(":latest") {
                keys[String(item.displayName.dropLast(7)),default:[]].insert(item.id)
            }
            if item.provider != .ollama { keys[item.id,default:[]].insert(item.id) }
        }
        guard !keys.isEmpty else { return result }
        var budget = 64 * 1024 * 1024
        for (project,file) in index.referenceFiles {
            if Task.isCancelled { break }
            let fd = open(file.path,O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            guard fd >= 0 else { result.partial = true; continue }
            let handle = FileHandle(fileDescriptor:fd,closeOnDealloc:true)
            defer { try? handle.close() }
            var info = stat()
            guard fstat(fd,&info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 524288 else { result.partial = true; continue }
            if info.st_size > budget { result.partial = true; break }
            guard let data = try? handle.read(upToCount:524289), data.count <= 524288,
                  let text = String(data:data,encoding:.utf8) else { result.partial = true; continue }
            budget -= data.count
            result.checked += 1
            var found = Set<String>()
            for (offset,part) in text.split(omittingEmptySubsequences:false,whereSeparator: \.isNewline).enumerated() {
                if Task.isCancelled { break }
                let line = part.trimmingCharacters(in:.whitespaces)
                if line.hasPrefix("#") || line.hasPrefix("//") { continue }
                if line.utf8.count > 16384 { result.partial = true; continue }
                guard line.contains("/") || line.contains(":") || line.lowercased().contains("model") else { continue }
                let fields = line.split(whereSeparator:{ "\"'\u{60}=,()[]{}; \t".contains($0) })
                var candidates = fields.map(String.init)
                if line.contains("/") {
                    candidates += line.split(whereSeparator:{ "\"'\u{60}".contains($0) }).filter { $0.contains("/") }.map(String.init)
                }
                for var key in candidates {
                    if key.hasPrefix("ollama/") { key.removeFirst(7) }
                    if key.hasPrefix("~/") { key = (key as NSString).expandingTildeInPath }
                    if key.hasPrefix("./") { key = project.appendingPathComponent(String(key.dropFirst(2))).standardizedFileURL.path }
                    if key.hasPrefix("/") && keys[key] == nil { key = (key as NSString).deletingLastPathComponent }
                    guard let ids = keys[key] else { continue }
                    for id in ids where found.insert(id).inserted {
                        result.matches[id,default:[]].append(Hit(project:project,file:file,line:offset+1))
                    }
                }
            }
        }
        return result
    }
}

extension ContentView {
    @MainActor func updateModelLinks() async {
        guard ui.viewMode == .models || ui.viewMode == .workspace else { return }
        let index = development.snapshot.index
        let items = inv.localModels
        guard !development.scanning, !inv.scanningModels, !index.coverage.roots.isEmpty else {
            workspace.links = nil
            workspace.lastLinksKey = nil
            return
        }
        let cacheKey = (index.revision, items.map(\.id))
        if let prev = workspace.lastLinksKey, prev.0 == cacheKey.0, prev.1 == cacheKey.1, workspace.links != nil {
            return
        }
        workspace.links = nil
        let job = Task.detached(priority:.utility) { ProjectModelLinks.scan(index,models:items) }
        let result = await withTaskCancellationHandler { await job.value } onCancel:{ job.cancel() }
        if !Task.isCancelled {
            workspace.links = result
            workspace.lastLinksKey = cacheKey
        }
    }

    func linkSummary(_ item: LocalModelItem) -> String {
        guard let links = workspace.links else { return "项目引用尚未核对" }
        let names = Set((links.matches[item.id] ?? []).map { $0.project.lastPathComponent }).sorted()
        let suffix = links.partial ? "（扫描不完整）" : ""
        return (names.isEmpty ? "未发现静态引用" : "静态引用：" + names.joined(separator:"、")) + suffix
    }

    @ViewBuilder func projectLinks(_ item: LocalModelItem) -> some View {
        if item.provider != .hfDataset {
            sectionTitle("项目引用")
            let hits = workspace.links?.matches[item.id] ?? []
            Text(linkSummary(item)).foregroundStyle(hits.isEmpty ? T.text2 : T.amber)
            if !hits.isEmpty {
                DisclosureGroup("查看引用文件（\(hits.count)）") {
                    ForEach(hits) { hit in
                        HStack {
                            Button(hit.project.lastPathComponent) {
                                navigate(.projects)
                                workspace.selection = hit.project.path
                            }.buttonStyle(.link).help(hit.project.path)
                            Spacer()
                            Button("\(hit.file.lastPathComponent):\(hit.line)") {
                                NSWorkspace.shared.activateFileViewerSelecting([hit.file])
                            }.help(hit.file.path)
                        }
                    }
                }
            }
            Text("仅匹配扫描范围内的静态标识与路径，可能遗漏动态引用。").font(.caption).foregroundStyle(T.text2)
            Button("重新检查项目") { development.refresh() }.disabled(development.scanning)
        }
    }

    @ViewBuilder func linkedModels(_ project: IndexedProject) -> some View {
        sectionTitle("本地模型引用")
        let items = inv.localModels.filter { item in
            workspace.links?.matches[item.id]?.contains(where:{ $0.project == project.url }) == true
        }
        if items.isEmpty {
            Text(workspace.links == nil ? "正在匹配…" : "未发现静态引用").foregroundStyle(T.text2)
        }
        ForEach(items) { item in
            Button(item.displayName + " · " + item.provider.rawValue) {
                ui.modelProviderFilter = nil
                ui.modelScope = "全部"
                navigate(.models)
                ui.selectedModelID = item.id
            }.buttonStyle(.link)
        }
    }
}
