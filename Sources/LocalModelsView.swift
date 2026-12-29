import SwiftUI
import AppKit

extension ContentView {
    var filteredLocalModels: [LocalModelItem] {
        var list = inv.localModels
        switch ui.modelScope {
        case "模型": list = list.filter { $0.provider != .hfDataset }
        case "数据集": list = list.filter { $0.provider == .hfDataset }
        case "项目引用": list = list.filter { workspace.links?.matches[$0.id] != nil }
        case "回收候选": list = list.filter { recoveryCandidate($0) }
        case "建议移除": list = list.filter { removalSuggestion($0) }
        case "待检查": list = list.filter { $0.scanIssue != nil }
        case "共享权重": list = list.filter { $0.sharedWeights }
        case "名称相近": list = list.filter { $0.hasRelatedModel }
        default: break
        }
        switch ui.modelOrder {
        case "名称": list.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        case "最近更新": list.sort { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        default: break
        }
        if let pf = ui.modelProviderFilter {
            list = list.filter { $0.provider == pf }
        }
        guard !ui.query.isEmpty else { return list }
        let q = ui.query.lowercased()
        return list.filter {
            $0.displayName.lowercased().contains(q)
                || $0.provider.rawValue.lowercased().contains(q)
        }
    }

    func removalSuggestion(_ item: LocalModelItem) -> Bool {
        let loaded = ui.runtime?.match(item) != nil
        let referenced = workspace.links?.matches[item.id] != nil
        let last = item.manifestDigest.flatMap { ui.lastLoaded[$0] }
        return ModelRemovalHint.suggest(modified: item.modified, lastLoaded: last, referenced: referenced, loaded: loaded, now: Date(), days: 30)
    }

    var selectedLocalModel: LocalModelItem? {
        guard let id = ui.selectedModelID else { return nil }
        return filteredLocalModels.first { $0.id == id }
    }

    var modelSelectionCount: Int { inv.localModels.filter { $0.checked && $0.canTrashDirectly }.count }
    var modelSelectionSize: Int64 { inv.localModels.filter { $0.checked && $0.canTrashDirectly }.reduce(0) { $0 + $1.size } }

    var localModelsArea: some View {
        let rows = filteredLocalModels
        return VStack(spacing: 0) {
            modelsTopBar
            Divider().overlay(T.border1)
            modelsSummaryCards
            modelStorageCoverage
            Divider().overlay(T.border1)
            modelsFilterBar
            Divider().overlay(T.border1)

            if rows.isEmpty {
                ContentUnavailableView {
                    if inv.scanningModels {
                        ProgressView().controlSize(.regular)
                        Text("正在盘点本地 AI 模型与数据集…")
                            .font(T.Font.body.weight(.medium))
                    } else {
                        Label(inv.localModels.isEmpty ? "暂未检测到本地 AI 模型或数据集" : "当前筛选下没有匹配项",
                              systemImage: "brain.head.profile")
                    }
                } description: {
                    Text("自动识别 HuggingFace Hub (模型与数据集)、Ollama、LM Studio 缓存目录")
                }
            } else {
                List(rows) { item in
                    localModelRow(item)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }

            if modelSelectionCount > 0 { modelsBatchBar }
        }
        .task { await development.loadIfVisible() }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var modelsTopBar: some View {
        HStack(spacing: 9) {
            Text("模型管理").font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)

            Spacer()
            WeightAuditButton(items:inv.localModels).disabled(inv.scanningModels || inv.localModels.isEmpty)
            DownloadPlanner(monitor: monitor)
            Menu("模型目录", systemImage: "folder") {
                ForEach(ModelLibrary.allCases) { library in
                    Button("选择 \(library.title) 目录…") { chooseModelRoot(for: library) }
                    if inv.customModelRoots[library.rawValue] != nil {
                        Button(library == .custom ? "停止扫描自定义目录" : "恢复 \(library.title) 默认位置") { inv.setModelRoot(nil, for: library) }
                    }
                }
            }
            .fixedSize()
            .disabled(inv.scanningModels)
            Button { inv.scanLocalModels() } label: {
                Image(systemName: "arrow.clockwise").font(T.Font.caption.weight(.medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningModels)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var modelStorageCoverage: some View {
        DisclosureGroup("模型扫描范围") {
            if let coverage = inv.spaceCoverage[.models] {
                ScrollView {
                    scanCoverageRows(coverage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 140)
                .padding(.top, 6)
            } else {
                Text("等待首次扫描")
                    .foregroundStyle(T.text2)
            }
        }
        .font(T.Font.caption)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
    }

    private func chooseModelRoot(for library: ModelLibrary) {
        let panel = NSOpenPanel()
        panel.title = "选择 \(library.title) 模型目录"
        panel.message = library.folderDescription
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "扫描此目录"
        if panel.runModal() == .OK, let url = panel.url {
            inv.setModelRoot(url, for: library)
        }
    }

    private var modelsSummaryCards: some View {
        let totalBytes = inv.localModelStorageBytes
        let items = inv.localModels
        let datasets = items.filter { $0.provider == .hfDataset }.count
        let issues = items.filter { $0.scanIssue != nil }.count
        return SurfaceCard(padding:14,tint:.indigo) {
            VStack(alignment:.leading,spacing:10) {
                HStack {
                    Label("本地 AI 资产",systemImage:"square.stack.3d.up.fill").font(.headline)
                    Spacer()
                    Text("已统计 " + humanSize(totalBytes)).font(.title3.bold()).monospacedDigit()
                }
                HStack(spacing:14) {
                    Text("\(items.count - datasets) 个模型标签或仓库")
                    Text("\(datasets) 个数据集")
                    Spacer()
                    if issues > 0 {
                        Button { ui.modelScope = "待检查"; ui.modelProviderFilter = nil } label: {
                            Label("\(issues) 项待检查",systemImage:"exclamationmark.triangle.fill")
                        }.buttonStyle(.plain).foregroundStyle(T.amber)
                    }
                }
                runtimeSummary
                Text("按磁盘分配空间统计，Ollama 共享分片只计一次。未读到的文件不计入。")
                    .font(.caption).foregroundStyle(T.text2)
            }
        }.padding(12)
    }

    private var modelsFilterBar: some View {
        HStack(spacing:6) {
            Picker("类型",selection:$ui.modelScope) {
                ForEach(["全部","模型","数据集","待检查","项目引用","回收候选","建议移除","共享权重","名称相近"],id:\.self) { Text($0) }
            }.labelsHidden().frame(width:128)
            Menu(ui.modelProviderFilter?.rawValue ?? "所有来源") {
                Button("所有来源") { ui.modelProviderFilter = nil }
                ForEach(AIModelProvider.allCases) { p in
                    Button(p.rawValue) { ui.modelProviderFilter = p }
                }
            }.frame(width:112)
            Spacer()
            Text("\(filteredLocalModels.count) 项").foregroundStyle(T.text2)
            Picker("排序",selection:$ui.modelOrder) {
                ForEach(["占用最大","最近更新","名称"],id:\.self) { Text($0) }
            }.labelsHidden().frame(width:108)
        }.padding(.horizontal,14).padding(.vertical,7).background(T.layer1)
    }

    private func localModelRow(_ item: LocalModelItem) -> some View {
        let tint = Color(nsColor: nsColor(item.provider.tint))
        let isInspecting = ui.selectedModelID == item.id


        return HStack(spacing: 10) {
            if item.canTrashDirectly {
                Toggle("", isOn: Binding(
                    get: { item.checked },
                    set: { v in
                        if let i = inv.localModels.firstIndex(where: { $0.id == item.id }) {
                            inv.localModels[i].checked = v
                        }
                    }))
                .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)
            } else {
                Color.clear.frame(width: 14, height: 14)
            }

            Image(systemName: item.provider.icon)
                .font(.system(size: 12.5))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayName)
                        .font(T.Font.cardTitle).foregroundStyle(T.text1)
                        .lineLimit(1).truncationMode(.middle)
                }
                HStack(spacing:6) {
                    if let hits = workspace.links?.matches[item.id] {
                        Text("\(Set(hits.map(\.project)).count) 个项目").foregroundStyle(T.blue)
                    }
                    if let model = ui.runtime?.match(item) {
                        Text("已加载 · " + model.memory).foregroundStyle(T.green)
                    }
                    if let issue = item.scanIssue {
                        Label(issue,systemImage:"exclamationmark.triangle").foregroundStyle(T.amber)
                    } else if item.sharedWeights { Text("共享权重").foregroundStyle(T.teal) }
                    else if item.hasRelatedModel { Text("名称相近").foregroundStyle(T.blue) }
                    if let digest = item.manifestDigest, let date = ui.lastLoaded[digest] {
                        Text("上次观察加载 " + relativeDate(date)).foregroundStyle(T.text2)
                    } else {
                        Text("更新于 " + relativeDate(item.modified)).foregroundStyle(T.text2)
                    }
                    if removalSuggestion(item) {
                        Text(ModelRemovalHint.hint).foregroundStyle(T.amber)
                    }
                }.font(.caption)
            }

            Spacer(minLength: 8)

            Text(item.provider.rawValue)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(tint.opacity(0.12), in: Capsule())

            Text(item.sizeLabel).monospacedDigit().fontWeight(.semibold)
                .frame(width:82,alignment:.trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { ui.selectedModelID = item.id }
        .contextMenu {
            Button("复制模型标识 (\(item.displayName))") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(item.displayName, forType: .string)
                showToast("已复制：\(item.displayName)")
            }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            if item.canTrashDirectly {
                Button("移到废纸篓") { previewModelsCleanup([item]) }
            } else if inv.isUsingConfiguredOllamaRoot, let cmd = item.ollamaRemovalCommand {
                Button("复制移除命令") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(cmd, forType: .string)
                    showToast("已复制：\(cmd)")
                }
            }
        }
        .help(item.url.path)
    }

    private var modelsBatchBar: some View {
        HStack(spacing: 10) {
            Text("已勾选 \(modelSelectionCount) 项模型/数据集 · \(humanSize(modelSelectionSize))")
                .font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Spacer()
            Button("取消勾选") { for i in inv.localModels.indices { inv.localModels[i].checked = false } }
                .buttonStyle(GhostButtonStyle())
            Button("移到废纸篓") { previewModelsCleanup(inv.localModels.filter(\.checked)) }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }
}
