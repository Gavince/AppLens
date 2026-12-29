import SwiftUI
import AppKit

extension ContentView {
    var filteredProjectArtifacts: [ProjectArtifactItem] {
        var list = inv.projectArtifacts
        if ui.projectStaleOnly {
            list = list.filter { $0.isStale }
        }
        if let kf = ui.projectKindFilter {
            list = list.filter { $0.kind == kf }
        }
        guard !ui.query.isEmpty else { return list }
        let q = ui.query.lowercased()
        return list.filter {
            $0.projectName.lowercased().contains(q)
                || $0.artifactName.lowercased().contains(q)
                || $0.projectURL.path.lowercased().contains(q)
        }
    }

    var selectedProjectArtifact: ProjectArtifactItem? {
        guard let id = ui.selectedProjectID else { return nil }
        return inv.projectArtifacts.first { $0.id == id }
    }

    var projectSelectionCount: Int { inv.projectArtifacts.filter { $0.checked }.count }
    var projectSelectionSize: Int64 { inv.projectArtifacts.filter { $0.checked }.reduce(0) { $0 + $1.size } }

    var projectArtifactsArea: some View {
        let maxSize = max(filteredProjectArtifacts.first?.size ?? 1, 1)
        return VStack(spacing: 0) {
            CleanupDiscoveryBanner(language: language) { sendToSmartClean(inv.projectArtifacts.filter(\.checked).map(\.artifactURL.path)) }
            projectsTopBar
            Divider().overlay(T.border1)
            projectsSummaryCards
            Divider().overlay(T.border1)
            projectsFilterBar
            Divider().overlay(T.border1)

            if filteredProjectArtifacts.isEmpty {
                ContentUnavailableView {
                    if inv.scanningProjects {
                        ProgressView().controlSize(.regular)
                        Text("正在扫描开发项目中的依赖与构建目录…")
                            .font(T.Font.body.weight(.medium))
                    } else {
                        Label(inv.projectArtifacts.isEmpty ? "没有发现大型项目构建依赖" : "当前筛选下没有匹配项目",
                              systemImage: inv.projectArtifacts.isEmpty ? "checkmark.seal" : "magnifyingglass")
                    }
                } description: {
                    Text(inv.scanningProjects
                         ? "自动扫描 ~/Developer、~/Projects、~/Code，绝不触碰源码与 .git"
                         : "只清理 node_modules / .venv / target / .build 等可随时重建的目录")
                }
            } else {
                List(filteredProjectArtifacts) { item in
                    projectRow(item, maxSize: maxSize)
                        .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }

            if projectSelectionCount > 0 { projectsBatchBar }
        }
        .frame(minWidth: 520)
        .background(T.bgBase)
    }

    private var projectsTopBar: some View {
        HStack(spacing: 9) {
            Text("闲置项目瘦身").font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Text(inv.projectScanRoot?.lastPathComponent ?? "扫描常用项目目录")
                .font(T.Font.caption).foregroundStyle(T.text3)
            Spacer()
            Button("选择目录") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.allowsMultipleSelection = false
                panel.prompt = "扫描此目录"
                if panel.runModal() == .OK, let url = panel.url {
                    inv.scanProjectArtifacts(customRoot: url)
                }
            }
            .buttonStyle(GhostButtonStyle())
            .help("手动指定任意代码文件夹进行扫描")
            .disabled(inv.scanningProjects)

            if inv.projectScanRoot != nil {
                Button("恢复默认范围") { inv.scanProjectArtifacts(useDefaultRoots: true) }
                    .buttonStyle(GhostButtonStyle())
                    .disabled(inv.scanningProjects)
            }

            Button("全选 30 天未活跃") {
                for i in inv.projectArtifacts.indices where inv.projectArtifacts[i].isStale {
                    inv.projectArtifacts[i].checked = true
                }
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(!inv.projectArtifacts.contains(where: { $0.isStale }))

            Button { inv.scanProjectArtifacts() } label: {
                Image(systemName: "arrow.clockwise").font(T.Font.caption.weight(.medium))
            }
            .buttonStyle(GhostButtonStyle())
            .disabled(inv.scanningProjects)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private var projectsSummaryCards: some View {
        let totalBytes = inv.projectArtifacts.reduce(0) { $0 + $1.size }
        let staleItems = inv.projectArtifacts.filter { $0.isStale }
        let staleBytes = staleItems.reduce(0) { $0 + $1.size }
        let nodeAndPy = inv.projectArtifacts.filter { $0.kind == .nodeModules || $0.kind == .pythonVenv }
        let npBytes = nodeAndPy.reduce(0) { $0 + $1.size }

        return HStack(spacing: 10) {
            projectMetricCard(icon: "folder.badge.gearshape", tint: T.blue, title: "可重建依赖总计",
                              value: "\(inv.projectArtifacts.count) 项 · \(humanSize(totalBytes))",
                              subtitle: "包含 node_modules / .venv / target / .build")
            projectMetricCard(icon: "clock.badge.checkmark", tint: T.amber, title: "30 天以上闲置项目",
                              value: staleItems.isEmpty ? "暂无闲置" : "\(staleItems.count) 项 · \(humanSize(staleBytes))",
                              subtitle: "近期未修改源码，最适合优先清理")
            projectMetricCard(icon: "terminal.fill", tint: T.green, title: "Node 与 Python 环境",
                              value: nodeAndPy.isEmpty ? "暂无" : "\(nodeAndPy.count) 项 · \(humanSize(npBytes))",
                              subtitle: "需要开发时一行命令即可重新安装")
        }
        .padding(12)
    }

    private func projectMetricCard(icon: String, tint: Color, title: String, value: String, subtitle: String) -> some View {
        SurfaceCard(padding: 12, cornerRadius: 10) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(T.Font.caption.weight(.semibold))
                        .foregroundStyle(tint)
                        .frame(width: 20, height: 20)
                        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text(title).font(T.Font.caption.weight(.medium)).foregroundStyle(T.text2)
                }
                Text(value).font(.system(size: 15, weight: .bold)).monospacedDigit().foregroundStyle(T.text1)
                    .lineLimit(1).minimumScaleFactor(0.85)
                Text(subtitle).font(T.Font.micro).foregroundStyle(T.text3).lineLimit(1)
            }
        }
    }

    private var projectsFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                projectFilterChip("全部 (\(inv.projectArtifacts.count))",
                                  active: !ui.projectStaleOnly && ui.projectKindFilter == nil, tint: T.accent) {
                    ui.projectStaleOnly = false
                    ui.projectKindFilter = nil
                }
                let staleCount = inv.projectArtifacts.filter { $0.isStale }.count
                projectFilterChip("30 天未活跃 \(staleCount)", active: ui.projectStaleOnly, tint: T.amber) {
                    ui.projectStaleOnly.toggle()
                }
                ForEach(ProjectArtifactKind.allCases) { kind in
                    let count = inv.projectArtifacts.filter { $0.kind == kind }.count
                    if count > 0 {
                        let tint = Color(nsColor: nsColor(kind.tint))
                        projectFilterChip("\(kind.rawValue) \(count)", active: ui.projectKindFilter == kind, tint: tint) {
                            ui.projectKindFilter = (ui.projectKindFilter == kind) ? nil : kind
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 7)
        }
        .background(T.layer1)
    }

    private func projectFilterChip(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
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

    private func projectRow(_ item: ProjectArtifactItem, maxSize: Int64) -> some View {
        let tint = Color(nsColor: nsColor(item.kind.tint))
        let isInspecting = ui.selectedProjectID == item.id
        let ratio = CGFloat(item.size) / CGFloat(max(maxSize, 1))

        return HStack(spacing: 10) {
            Toggle("", isOn: Binding(
                get: { item.checked },
                set: { v in
                    if let i = inv.projectArtifacts.firstIndex(where: { $0.id == item.id }) {
                        inv.projectArtifacts[i].checked = v
                    }
                }))
            .toggleStyle(.checkbox).labelsHidden().controlSize(.mini)

            Image(systemName: item.kind.icon)
                .font(.system(size: 12.5))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.projectName)
                        .font(T.Font.cardTitle).foregroundStyle(T.text1)
                        .lineLimit(1)
                    Text(item.artifactName)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(tint)
                        .padding(.horizontal, 5.5).padding(.vertical, 1)
                        .background(tint.opacity(0.12), in: Capsule())
                    if item.isStale {
                        Text("闲置 \(item.inactiveDays) 天")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(T.amber)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.amber.opacity(0.12), in: Capsule())
                    }
                }
                Text("项目活跃于 \(relativeDate(item.lastActive)) · \(item.projectURL.deletingLastPathComponent().lastPathComponent)/\(item.projectName)")
                    .font(T.Font.micro).foregroundStyle(T.text3)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.6)).frame(width: 50, height: 4.5)
                    Capsule().fill(tint.opacity(0.85)).frame(width: max(4, 50 * ratio), height: 4.5)
                }
                Text(humanSize(item.size))
                    .font(T.Font.caption.weight(.semibold)).monospacedDigit().foregroundStyle(T.text1)
                    .frame(width: 66, alignment: .trailing)
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isInspecting ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { ui.selectedProjectID = item.id }
        .contextMenu {
            Button("打开项目目录") { NSWorkspace.shared.activateFileViewerSelecting([item.projectURL]) }
            Button("定位 \(item.artifactName)") { NSWorkspace.shared.activateFileViewerSelecting([item.artifactURL]) }
            Divider()
            Button("将 \(item.artifactName) 移到废纸篓") {
                previewProjectsCleanup([item])
            }
        }
        .help(item.artifactURL.path)
    }

    private var projectsBatchBar: some View {
        HStack(spacing: 10) {
            Text("已勾选 \(projectSelectionCount) 项构建依赖 · \(humanSize(projectSelectionSize))")
                .font(T.Font.bodyMedium.weight(.semibold)).foregroundStyle(T.text1)
            Spacer()
            Button("取消勾选") { for i in inv.projectArtifacts.indices { inv.projectArtifacts[i].checked = false } }
                .buttonStyle(GhostButtonStyle())
            Button(CleanupRoute.batchTitle) { sendToSmartClean(inv.projectArtifacts.filter(\.checked).map(\.artifactURL.path)) }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }
}
