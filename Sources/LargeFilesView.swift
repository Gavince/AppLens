import SwiftUI
import AppKit

extension ContentView {
    var filteredLargeFiles: [LargeFileItem] {
        var list = inv.largeFiles
        if let kf = ui.largeFileKindFilter {
            list = list.filter { $0.kind == kf }
        }
        guard !ui.query.isEmpty else { return list }
        let q = ui.query.lowercased()
        return list.filter {
            $0.name.lowercased().contains(q)
                || $0.folder.lowercased().contains(q)
                || $0.url.path.lowercased().contains(q)
        }
    }

    var selectedLargeFile: LargeFileItem? {
        guard let id = ui.selectedLargeFileID else { return nil }
        return inv.largeFiles.first { $0.id == id }
    }

    var largeFileSelectionCount: Int { inv.largeFiles.filter { $0.checked }.count }
    var largeFileSelectionSize: Int64 { inv.largeFiles.filter { $0.checked }.reduce(0) { $0 + $1.size } }

    var largeFilesArea: some View {
        let maxSize = max(filteredLargeFiles.first?.size ?? 1, 1)
        return VStack(spacing: 0) {
            largeFilesHeader
            Divider().overlay(T.border1)
            largeFilesSummaryCards
            Divider().overlay(T.border1)
            largeFilesFilterBar
            Divider().overlay(T.border1)

            if filteredLargeFiles.isEmpty {
                ContentUnavailableView {
                    if inv.scanningLargeFiles {
                        ProgressView().controlSize(.regular)
                        Text("正在扫描下载、桌面、影片与文稿中的大文件…")
                            .font(.system(size: 13, weight: .medium))
                    } else {
                        Label(inv.largeFiles.isEmpty ? "没有发现超过 100 MB 的大文件" : "当前筛选下没有匹配文件",
                              systemImage: inv.largeFiles.isEmpty ? "checkmark.seal" : "magnifyingglass")
                    }
                } description: {
                    Text(inv.scanningLargeFiles ? "自动跳过 node_modules、.git、.venv 等项目目录" : "你的个人目录很清爽")
                }
            } else {
                List(filteredLargeFiles) { item in
                    largeFileRow(item, maxSize: maxSize)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }

            if largeFileSelectionCount > 0 { largeFilesBar }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var largeFilesHeader: some View {
        HStack(spacing: 9) {
            Text("大文件雷达").font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Text("扫描下载 / 桌面 / 影片 / 文稿中 ≥ 100 MB 的单文件")
                .font(.system(size: 11)).foregroundStyle(T.text3)
            Spacer()
            Button("只选旧安装包") {
                for i in inv.largeFiles.indices where inv.largeFiles[i].kind == .installer {
                    inv.largeFiles[i].checked = true
                }
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(!inv.largeFiles.contains(where: { $0.kind == .installer }))

            Button { inv.scanLargeFiles() } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 11, weight: .medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningLargeFiles)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var largeFilesSummaryCards: some View {
        let totalBytes = inv.largeFiles.reduce(0) { $0 + $1.size }
        let installers = inv.largeFiles.filter { $0.kind == .installer }
        let installerBytes = installers.reduce(0) { $0 + $1.size }
        let modelsAndVideos = inv.largeFiles.filter { $0.kind == .aiModel || $0.kind == .video }
        let mvBytes = modelsAndVideos.reduce(0) { $0 + $1.size }

        return HStack(spacing: 10) {
            largeFileMetric(icon: "externaldrive.fill", tint: T.blue, title: "发现大文件",
                            value: "\(inv.largeFiles.count) 个 · \(humanSize(totalBytes))",
                            subtitle: "按体积降序排列，默认不预选")
            largeFileMetric(icon: "shippingbox.fill", tint: T.green, title: "旧安装包 (.dmg/.pkg)",
                            value: installers.isEmpty ? "很干净" : "\(installers.count) 个 · \(humanSize(installerBytes))",
                            subtitle: "安装完成后通常可直接安全清理")
            largeFileMetric(icon: "brain.head.profile", tint: T.purple, title: "AI 模型与视频",
                            value: modelsAndVideos.isEmpty ? "暂无" : "\(modelsAndVideos.count) 个 · \(humanSize(mvBytes))",
                            subtitle: "单文件体积最大的两类媒体与权重")
        }
        .padding(12)
    }

    private func largeFileMetric(icon: String, tint: Color, title: String, value: String, subtitle: String) -> some View {
        SurfaceCard(padding: 12, cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: 20)
                        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(T.text2)
                }
                Text(value).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(T.text1)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(subtitle).font(.system(size: 10)).foregroundStyle(T.text3).lineLimit(1)
            }
        }
    }

    private var largeFilesFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                largeKindChip("全部 (\(inv.largeFiles.count))", active: ui.largeFileKindFilter == nil, tint: T.accent) {
                    ui.largeFileKindFilter = nil
                }
                ForEach(LargeFileKind.allCases) { kind in
                    let count = inv.largeFiles.filter { $0.kind == kind }.count
                    let tint = Color(nsColor: nsColor(kind.tint))
                    largeKindChip("\(kind.rawValue) \(count)", active: ui.largeFileKindFilter == kind, tint: tint) {
                        ui.largeFileKindFilter = (ui.largeFileKindFilter == kind) ? nil : kind
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .background(T.layer1)
    }

    private func largeKindChip(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? tint : T.text2)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(active ? tint.opacity(0.14) : T.layer2, in: Capsule())
                .overlay(Capsule().strokeBorder(active ? tint.opacity(0.35) : T.border1, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func largeFileRow(_ item: LargeFileItem, maxSize: Int64) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        let isInspecting = ui.selectedLargeFileID == item.id
        let ratio = CGFloat(item.size) / CGFloat(max(maxSize, 1))

        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { item.checked },
                set: { v in
                    if let i = inv.largeFiles.firstIndex(where: { $0.id == item.id }) {
                        inv.largeFiles[i].checked = v
                    }
                }))
            .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)

            Image(systemName: item.kind.icon)
                .font(.system(size: 13))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                    .lineLimit(1).truncationMode(.middle)
                Text("\(item.folder) · 修改于 \(relativeDate(item.modified))")
                    .font(.system(size: 10)).foregroundStyle(T.text3)
            }

            Spacer(minLength: 8)

            Text(item.kind.rawValue)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(tint)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(tint.opacity(0.12), in: Capsule())

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.6)).frame(width: 48, height: 4.5)
                    Capsule().fill(tint.opacity(0.85)).frame(width: max(4, 48 * ratio), height: 4.5)
                }
                Text(humanSize(item.size))
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
                    .frame(width: 66, alignment: .trailing)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { ui.selectedLargeFileID = item.id }
        .contextMenu {
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("移到废纸篓") {
                let res = Trash.moveToTrash([item.url])
                if res.ok > 0 {
                    inv.recordCleanup(title: "清理大文件「\(item.name)」", itemCount: 1, bytes: item.size)
                }
                showToast(res.failed == 0 ? "已移到废纸篓：\(item.name)（\(humanSize(item.size))）" : "移入废纸篓失败",
                          showTrashButton: res.ok > 0, isWarning: res.failed > 0)
                if ui.selectedLargeFileID == item.id { ui.selectedLargeFileID = nil }
                inv.scanLargeFiles()
            }
        }
        .help(item.url.path)
    }

    private var largeFilesBar: some View {
        HStack(spacing: 10) {
            Text("已勾选 \(largeFileSelectionCount) 个文件 · \(humanSize(largeFileSelectionSize))")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Spacer()
            Button("取消勾选") { for i in inv.largeFiles.indices { inv.largeFiles[i].checked = false } }
                .buttonStyle(GhostButtonStyle())
            Button("移到废纸篓") { ui.confirmLargeFiles = true }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }
}
