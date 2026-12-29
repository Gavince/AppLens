import SwiftUI
import AppKit

struct CleanupPreviewItem: Identifiable {
    let url: URL
    let name: String
    let bytes: Int64
    let reason: String
    let impact: String

    var id: String { url.path }
}

struct CleanupPreview: Identifiable {
    let id = UUID()
    let title: String
    let items: [CleanupPreviewItem]
    let perform: () -> Void

    var occupiedBytes: Int64 {
        let roots = items.map {
            StorageRoot(path: $0.url.standardizedFileURL.path, name: $0.name, bytes: $0.bytes, page: .overview)
        }
        return StorageRoot.group(roots).reduce(0) { $0 + $1.bytes }
    }
}

extension ContentView {
    func cleanupPreviewSheet(_ preview: CleanupPreview) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(preview.title).font(.system(size: 17, weight: .semibold))
            Text("\(preview.items.count) 项 · 扫描时占用 \(humanSize(preview.occupiedBytes))")
                .foregroundStyle(T.text2)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    ForEach(preview.items) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.name).fontWeight(.semibold)
                                Spacer()
                                Text(humanSize(item.bytes)).monospacedDigit().foregroundStyle(T.text2)
                            }
                            Text(item.url.path)
                                .textSelection(.enabled)
                                .foregroundStyle(T.text2)
                            Text(item.reason).foregroundStyle(T.text2)
                            Text(item.impact)
                        }
                        Divider()
                    }
                }
                .padding(.trailing, 6)
            }
            .frame(minHeight: 100, idealHeight: min(320, CGFloat(preview.items.count * 105)), maxHeight: 320)
            Text("移入废纸篓后可尝试还原，清空后才会释放空间。共享文件可能使实际释放量低于扫描占用。")
                .foregroundStyle(T.text2)
            HStack {
                Spacer()
                Button("取消") { ui.cleanupPreview = nil }
                    .keyboardShortcut(.cancelAction)
                Button("移到废纸篓", role: .destructive) {
                    ui.cleanupPreview = nil
                    preview.perform()
                }
            }
        }
        .font(.system(size: 12))
        .padding(20)
        .frame(width: 550)
    }

    func showCleanupResult(_ result: Trash.Result, title: String) {
        let id = inv.recordCleanup(title: title, result: result)
        let text = result.ok > 0
            ? "已移入废纸篓 \(result.ok) 项（\(humanSize(result.bytes))）"
            : "没有项目移入废纸篓"
        let failure = result.failed > 0 ? "，\(result.failed) 项失败" : ""
        let volumes = result.volumeSpace.map { "\($0.name) 可用 \(humanSize($0.available))" }
        let detail = volumes.isEmpty ? nil : volumes.joined(separator: " · ")
        showToast(text + failure, showTrashButton: result.ok > 0, isWarning: result.failed > 0,
                  undoRecordID: id, detail: detail)
    }

    func previewProjectsCleanup(_ items: [ProjectArtifactItem]) {
        guard !items.isEmpty else { return }
        let rows = items.map {
            CleanupPreviewItem(url: $0.artifactURL, name: $0.projectName + "/" + $0.artifactName, bytes: $0.size,
                               reason: "识别为\($0.kind.rawValue)，移动前会复核目录和项目标记。",
                               impact: $0.kind == .pythonVenv
                                 ? "请先停止相关任务，并确认环境中没有未备份的文件。进程路径检查可能漏掉脚本、相对路径和软链接。"
                                 : $0.kind.rebuildHint)
        }
        ui.cleanupPreview = CleanupPreview(title: "确认清理项目目录", items: rows) {
            let result = Inventory.trashProjectArtifacts(items)
            showCleanupResult(result, title: "项目瘦身")
            development.invalidate()
            if ui.viewMode == .development { development.refresh() }
            ui.selectedProjectID = nil
            inv.scanProjectArtifacts()
        }
    }

    func previewModelsCleanup(_ items: [LocalModelItem]) {
        let direct = items.filter(\.canTrashDirectly)
        guard !direct.isEmpty else { return }
        let rows = direct.map {
            let warning = $0.provider == .hfDataset ? "" : linkSummary($0) + "。动态引用需手动核对。"
            return CleanupPreviewItem(url: $0.url, name: $0.displayName, bytes: $0.size, reason: $0.provider.rawValue + " 仓库目录",
                               impact: warning + "正在使用该仓库的任务可能失败。之后使用时通常需要重新下载；请核对本地修改。")
        }
        ui.cleanupPreview = CleanupPreview(title: "确认清理本地模型或数据集", items: rows) {
            let result = Trash.moveToTrash(direct.map { ($0.url, $0.size) })
            showCleanupResult(result, title: "清理本地模型与数据集")
            ui.selectedModelID = nil
            inv.scanLocalModels()
        }
    }

    func previewDevCacheBatch(_ items: [DevCacheItem]) {
        guard !items.isEmpty, items.allSatisfy({ $0.safeToTrash }) else { return }
        let rows = items.map { CleanupPreviewItem(url:$0.url, name:$0.name, bytes:$0.size,
            reason:"已知开发工具缓存路径", impact:$0.note) }
        ui.cleanupPreview = CleanupPreview(title:"确认清理开发缓存", items:rows) {
            let result = Trash.moveToTrash(items.map { ($0.url, $0.size) })
            showCleanupResult(result, title:"清理开发缓存")
            inv.scanDevCaches()
        }
    }

    func previewDevCacheCleanup(_ item: DevCacheItem) {
        guard item.safeToTrash else { return }
        let row = CleanupPreviewItem(url: item.url, name: item.name, bytes: item.size,
                                     reason: "已知开发工具缓存路径", impact: item.note)
        ui.cleanupPreview = CleanupPreview(title: "确认清理开发缓存", items: [row]) {
            let result = Trash.moveToTrash([(item.url, item.size)])
            showCleanupResult(result, title: "清理 " + item.name)
            inv.scanDevCaches()
        }
    }

    func previewLargeFilesCleanup(_ items: [LargeFileItem]) {
        guard !items.isEmpty else { return }
        let rows = items.map {
            CleanupPreviewItem(url: $0.url, name: $0.name, bytes: $0.size,
                               reason: "位于大文件扫描目录，已达到扫描体积阈值。",
                               impact: "移走后原路径的链接或任务可能无法访问这些文件。")
        }
        ui.cleanupPreview = CleanupPreview(title: "确认移动大文件", items: rows) {
            let result = Trash.moveToTrash(items.map { ($0.url, $0.size) })
            showCleanupResult(result, title: "清理大文件")
            ui.selectedLargeFileID = nil
            inv.scanLargeFiles()
        }
    }

    func previewOrphanCleanup(_ items: [OrphanItem]) {
        guard !items.isEmpty else { return }
        let rows = items.map {
            CleanupPreviewItem(url: $0.url, name: $0.name, bytes: $0.size,
                               reason: "按目录名称与已扫描应用匹配，未找到明确归属。",
                               impact: "目录可能包含仍在使用的配置或用户数据。移动前可在访达核对。")
        }
        ui.cleanupPreview = CleanupPreview(title: "确认移动残留目录", items: rows) {
            let result = Trash.moveToTrash(items.map { ($0.url, $0.size) })
            showCleanupResult(result, title: "清理残留目录")
            ui.selectedOrphanID = nil
            inv.scanOrphans()
        }
    }
}
