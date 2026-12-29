import SwiftUI
import AppKit

final class DevelopmentStore: ObservableObject {
    @Published var snapshot = DevSnapshot()
    @Published var selection: String?
    @Published var kind = DevEntry.Kind.environment
    @Published var showScope = false
    @Published private(set) var scanning = false
    @Published private(set) var extra = UserDefaults.standard.stringArray(forKey: "developmentRoots") ?? []
    private var pending = false
    private(set) var lastScan: Date?

    // SwiftUI cancels the task when a transient page leaves the hierarchy.
    @MainActor func loadIfVisible() async {
        do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
        guard !Task.isCancelled else { return }
        loadIfNeeded()
    }

    private func loadIfNeeded() {
        guard !scanning, lastScan.map({ Date().timeIntervalSince($0) > 60 }) ?? true else { return }
        refresh()
    }

    func invalidate() {
        lastScan = nil
        if scanning { pending = true }
    }

    func setRoot(_ path: String, include: Bool) {
        extra.removeAll { $0 == path }
        if include { extra.append(path) }
        UserDefaults.standard.set(extra, forKey: "developmentRoots")
        refresh()
    }

    func refresh() {
        guard !scanning else { pending = true; return }
        scanning = true
        let roots = extra
        DispatchQueue.global(qos: .utility).async {
            var scanner = DevelopmentScanner()
            let snapshot = scanner.scan(extra: roots, processes: DevelopmentScanner.processPaths())
            DispatchQueue.main.async {
                self.scanning = false
                if self.pending {
                    self.pending = false
                    self.refresh()
                    return
                }
                self.lastScan = Date()
                self.snapshot = snapshot
                if !snapshot.entries.contains(where: { $0.id == self.selection }) { self.selection = nil }
            }
        }
    }
}

extension ContentView {
    private var developmentItems: [DevEntry] {
        let query = ui.query.trimmingCharacters(in: .whitespacesAndNewlines)
        return development.snapshot.entries.filter { $0.kind == development.kind && $0.matches(query) }
    }

    var developmentArea: some View {
        let entries = developmentItems
        return VStack(spacing: 0) {
            HStack {
                Picker("类型", selection: $development.kind) {
                    ForEach(DevEntry.Kind.allCases, id: \.self) { kind in
                        Text("\(kind.rawValue) \(development.snapshot.entries.filter { $0.kind == kind }.count)").tag(kind)
                    }
                }
                .pickerStyle(.segmented).labelsHidden()
                Button { development.showScope = true } label: { Image(systemName: "folder.badge.plus") }
                    .buttonStyle(GhostButtonStyle()).help("扫描范围与自选项目目录")
                    .popover(isPresented: $development.showScope) { developmentScope }
            }
            .padding(12)
            HStack {
                Text(development.scanning ? "正在读取开发环境…" : "匹配 \(entries.count) 项")
                if development.scanning { ProgressView().controlSize(.small) }
                Spacer()
                if !development.snapshot.coverage.unreadable.isEmpty {
                    Button("部分目录未读") { development.showScope = true }.foregroundStyle(T.amber)
                }
                Text(development.kind == .interpreter ? "按实际路径去重" : "按目录占用排序")
            }
            .font(.caption).foregroundStyle(T.text2).padding(.horizontal, 14).padding(.bottom, 8)
            Divider()
            List(entries, selection: $development.selection) { item in
                HStack(spacing: 10) {
                    Image(systemName: item.kind == .tool ? "terminal" : item.kind == .environment ? "shippingbox" : "chevron.left.forwardslash.chevron.right")
                        .foregroundStyle(item.frameworks.isEmpty ? T.blue : T.purple)
                        .frame(width: 28, height: 28).background(T.layer3, in: RoundedRectangle(cornerRadius: 7))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(item.name).fontWeight(.semibold).lineLimit(1)
                            Text(item.source).font(.caption).foregroundStyle(T.text2)
                            if !item.version.isEmpty { Text(item.version).font(.caption).lineLimit(1) }
                            if !item.pids.isEmpty { Image(systemName: "circle.fill").font(.system(size: 7)).foregroundStyle(T.green).help("扫描时匹配到进程") }
                            if let hint = IdleEnvironment.hint(idle: idleEnvironment(item)) {
                                Text(hint).font(.caption).foregroundStyle(T.amber)
                            }
                        }
                        Text(item.url.path).font(.caption).foregroundStyle(T.text2).lineLimit(1).truncationMode(.middle)
                        if !item.frameworks.isEmpty {
                            Text(item.frameworks.joined(separator: "   ·   ")).font(.caption).foregroundStyle(T.purple).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 3)
                    if let size = item.bytes { Text(humanSize(size)).font(.caption).monospacedDigit() }
                }
                .padding(.vertical, 5).contentShape(Rectangle()).tag(item.id)
                .contextMenu {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                    Button("复制路径") { copyDev(item.url.path) }
                }
            }
            .listStyle(.plain)
            .overlay {
                if entries.isEmpty && !development.scanning {
                    ContentUnavailableView("没有匹配的\(development.kind.rawValue)", systemImage: "folder",
                        description: Text("检查搜索条件，或通过右上角的文件夹按钮查看扫描范围。"))
                }
            }
        }
        .onChange(of: development.kind) { development.selection = nil }
        .task { await development.loadIfVisible() }
    }

    private var developmentScope: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("开发环境扫描范围").font(.headline)
            Text("在常用和自选项目目录查找项目最多五层，已识别的项目内可继续深入，跳过符号链接和大部分隐藏目录。命令行软件仅检查常见全局安装位置。")
                .font(.caption).foregroundStyle(T.text2)
            ScrollView { scanCoverageRows(development.snapshot.coverage) }.frame(height: 240)
            HStack {
                Button("添加项目目录…") {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK, let url = panel.url {
                        development.setRoot(ScanCoverage.canonical(url).path, include: true)
                    }
                }
                if !development.extra.isEmpty {
                    Menu("移除自选范围") {
                        ForEach(development.extra, id: \.self) { path in
                            Button(path) { development.setRoot(path, include: false) }
                        }
                    }.fixedSize()
                }
            }
        }.padding(16).frame(width: 430)
    }

    private func idleEnvironment(_ item: DevEntry) -> Bool {
        let modified = (try? item.url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return IdleEnvironment.isIdle(pids: item.pids, modified: modified, now: Date(), days: 30)
    }

    private func copyDev(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
        showToast("已复制到剪贴板")
    }

    @ViewBuilder var developmentDetail: some View {
        if let item = developmentItems.first(where: { $0.id == development.selection }) {
            VStack(alignment: .leading, spacing: 12) {
                Text(item.name).font(.headline).textSelection(.enabled)
                Text(item.source + " · " + item.kind.rawValue).foregroundStyle(T.text2)
                Text(item.url.path).textSelection(.enabled).font(.system(.caption, design: .monospaced))
                HStack {
                    Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
                    Button("复制路径") { copyDev(item.url.path) }
                }.buttonStyle(GhostButtonStyle())
                if let project = item.project {
                    Button("定位关联项目 · " + project.lastPathComponent) { NSWorkspace.shared.activateFileViewerSelecting([project]) }
                }
                if let exe = item.executable {
                    sectionTitle("解释器入口")
                    Text(exe.path).textSelection(.enabled)
                    Button("复制解释器路径") { copyDev(exe.path) }
                } else if item.kind == .environment {
                    Text("未找到可执行的 Python 入口").foregroundStyle(T.amber)
                }
                if !item.pids.isEmpty {
                    Text("扫描时匹配到 PID " + item.pids.map { String($0) }.joined(separator: "、")).foregroundStyle(T.green)
                } else if let hint = IdleEnvironment.hint(idle: idleEnvironment(item)) {
                    Text(hint).foregroundStyle(T.amber)
                } else {
                    Text(development.snapshot.processInfoAvailable ? "未匹配到进程路径。相对路径、软链接或脚本可能无法识别。清理前请先确认任务已停止。" : "无法读取进程路径。")
                        .foregroundStyle(T.text2)
                }
                if let command = item.command {
                    sectionTitle(item.kind == .tool ? "卸载命令" : "激活命令")
                    Text(command).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    Text(item.kind == .tool ? "请先核对包管理器、安装位置和依赖关系。" : "激活脚本会执行代码，仅在信任该环境时使用。")
                        .foregroundStyle(T.text2)
                    Button("复制命令") { copyDev(command) }.buttonStyle(GhostButtonStyle())
                }
                if let artifact = item.removable {
                    Button("预览移到废纸篓…") { previewProjectsCleanup([artifact]) }
                        .buttonStyle(GhostButtonStyle(destructive: true)).disabled(development.scanning)
                }
                if item.kind != .tool {
                    sectionTitle("Python 包 · \(item.packages.count)")
                    Text("仅依据 dist-info 记录。已安装框架不代表 MPS 或 MLX 可正常运行。").foregroundStyle(T.text2)
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(item.packages.enumerated()), id: \.offset) { _, package in
                            Text(package).textSelection(.enabled)
                        }
                    }
                }
            }.font(.callout).id(item.id)
        } else {
            Label("开发环境", systemImage: "terminal").font(.headline)
            Text("选择一项查看位置、关联进程和可用操作。搜索依赖名可找到装有 torch 或 mlx 的环境。")
            Text("目录占用可能包含硬链接和共享数据，不能直接相加估算可释放空间。").foregroundStyle(T.text2)
        }
        if development.kind == .interpreter {
            sectionTitle("MacLens 的 PATH 顺序")
            if development.snapshot.pythonTargets.count > 1 {
                Label("存在多个不同的 python3 入口", systemImage: "arrow.triangle.branch").foregroundStyle(T.amber)
            }
            Text("终端或 IDE 可能使用不同的 PATH。首项是当前应用路径中优先找到的 python3。").foregroundStyle(T.text2)
            ForEach(development.snapshot.pythonPaths, id: \.self) { path in
                Text(path).textSelection(.enabled).font(.caption)
            }
            if development.snapshot.pythonPaths.isEmpty { Text("PATH 中未找到 python3") }
        }
    }
}
