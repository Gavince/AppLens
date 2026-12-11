import SwiftUI
import AppKit

extension ContentView {
    var listArea: some View {
        let maxAppSize = max(sortedApps.map(\.size).max() ?? 1, 1)
        return VStack(spacing: 0) {
            listFilterBar
            Divider().overlay(T.border1)
            listHeader
            Divider().overlay(T.border1)
            if sortedApps.isEmpty {
                if inv.scanning {
                    scanningPlaceholder
                } else {
                    ContentUnavailableView(
                        ui.query.isEmpty && ui.bucketFilter == nil ? "还没有读到 App" : "没有匹配的 App",
                        systemImage: ui.query.isEmpty && ui.bucketFilter == nil ? "list.bullet" : "magnifyingglass",
                        description: Text(ui.query.isEmpty && ui.bucketFilter == nil
                                          ? "点右上角刷新重新扫描"
                                          : "换个关键词或筛选条件试试"))
                }
            } else {
                List(selection: $ui.selected) {
                    ForEach(sortedApps) { app in
                        listRow(app, maxAppSize: maxAppSize)
                            .tag(app.id)
                            .listRowInsets(EdgeInsets(top: 4, leading: 10, bottom: 4, trailing: 10))
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
            if !ui.selected.isEmpty { batchBar }
        }
        .frame(minWidth: 560)
        .background(T.bgBase)
    }

    private var listFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                filterChip("全部 (\(inv.apps.count))", active: ui.bucketFilter == nil, tint: T.accent) {
                    ui.bucketFilter = nil
                }
                ForEach(UsageBucket.allCases) { b in
                    let count = inv.apps.filter { bucket(for: $0.lastUsed) == b }.count
                    if count > 0 {
                        filterChip("\(bucketLabel(b)) \(count)", active: ui.bucketFilter == b, tint: bucketColor(b)) {
                            ui.bucketFilter = (ui.bucketFilter == b) ? nil : b
                        }
                    }
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
        }
        .background(T.layer1)
    }

    private func filterChip(_ title: String, active: Bool, tint: Color, action: @escaping () -> Void) -> some View {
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

    private var listHeader: some View {
        let allOn = !sortedApps.isEmpty && sortedApps.allSatisfy { ui.selected.contains($0.id) }
        return HStack(spacing: 8) {
            Button {
                if allOn {
                    ui.selected.subtract(sortedApps.map { $0.id })
                } else {
                    ui.selected.formUnion(sortedApps.map { $0.id })
                }
            } label: {
                Image(systemName: allOn ? "checkmark.square.fill" : "square")
                    .font(.system(size: 12))
                    .foregroundStyle(allOn ? T.accent : T.text3)
            }
            .buttonStyle(.plain)
            .help("全选 / 取消全选")

            sortButton("应用", .name, width: 110, alignment: .leading)
            Spacer(minLength: 6)
            sortButton("数据/缓存", .leftover, width: 68)
            sortButton("占用体积", .size, width: 120)
            sortButton("最后使用", .lastUsed, width: 80)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
        .background(T.layer1)
    }

    private func sortButton(_ title: String, _ key: SortKey,
                            width: CGFloat? = nil,
                            alignment: Alignment = .trailing) -> some View {
        Button {
            if ui.sortKey == key {
                ui.sortAscending.toggle()
            } else {
                ui.sortKey = key
                ui.sortAscending = (key == .name)
            }
        } label: {
            HStack(spacing: 2) {
                Text(title)
                if ui.sortKey == key {
                    Image(systemName: ui.sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 7.5, weight: .bold))
                }
            }
            .font(.system(size: 10.5, weight: ui.sortKey == key ? .semibold : .regular))
            .foregroundStyle(ui.sortKey == key ? T.text1 : T.text3)
            .frame(width: width, alignment: alignment)
        }
        .buttonStyle(.plain)
    }

    private func listRow(_ app: AppInfo, maxAppSize: Int64) -> some View {
        let isOpen = ui.selection == app.id
        let isHover = ui.hovered == app.id
        let usage = bucket(for: app.lastUsed)
        let ratio = CGFloat(app.size) / CGFloat(max(maxAppSize, 1))

        return HStack(spacing: 11) {
            Image(nsImage: IconCache.icon(forPath: app.path.path))
                .resizable().frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2.5) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 12.5, weight: .medium)).foregroundStyle(T.text1)
                        .lineLimit(1).truncationMode(.middle)
                    if app.arch == .intel {
                        Text("Intel")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(T.amber)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.amber.opacity(0.14), in: Capsule())
                    }
                    if app.source == .homebrew {
                        Text("Brew")
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(T.text3)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(T.layer2, in: Capsule())
                    }
                }
                HStack(spacing: 6) {
                    Text("v\(app.version)")
                        .font(.system(size: 10)).foregroundStyle(T.text3)
                    if app.cacheSize > 5 * 1024 * 1024 {
                        Text("· 含缓存 \(humanSize(app.cacheSize))")
                            .font(.system(size: 10)).foregroundStyle(T.green)
                    }
                }
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isHover {
                HStack(spacing: 4) {
                    if !app.cacheLeftovers.isEmpty {
                        Button {
                            ui.pendingCacheApp = app
                            ui.confirmCacheCleanup = true
                        } label: {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11))
                                .foregroundStyle(T.green)
                                .frame(width: 24, height: 24)
                                .background(T.green.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .help("仅清理缓存 (\(humanSize(app.cacheSize)))")
                    }
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([app.path])
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(T.text2)
                            .frame(width: 24, height: 24)
                            .background(T.layer2, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("在访达中显示")
                }
            }

            Text(app.leftoverSize > 0 ? humanSize(app.leftoverSize) : "—")
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(T.text3)
                .frame(width: 68, alignment: .trailing)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Capsule().fill(T.layer3.opacity(0.65)).frame(width: 52, height: 5)
                    Capsule().fill(bucketColor(usage).opacity(0.85))
                        .frame(width: max(4, 52 * ratio), height: 5)
                }
                Text(humanSize(app.size))
                    .font(.system(size: 11.5, weight: .semibold)).monospacedDigit().foregroundStyle(T.text1)
                    .frame(width: 62, alignment: .trailing)
            }

            HStack(spacing: 5) {
                Circle().fill(bucketColor(usage)).frame(width: 6, height: 6)
                Text(relativeDate(app.lastUsed))
                    .font(.system(size: 10.5)).foregroundStyle(T.text2)
            }
            .frame(width: 80, alignment: .trailing)
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(isOpen ? T.accent.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .contentShape(Rectangle())
        .onHover { h in
            ui.hovered = h ? app.id : (ui.hovered == app.id ? nil : ui.hovered)
        }
        .onTapGesture(count: 2) { ui.selection = app.id }
        .contextMenu {
            Button("查看详情") { ui.selection = app.id }
            Button("打开") { NSWorkspace.shared.open(app.path) }
            Button("在访达中显示") { NSWorkspace.shared.activateFileViewerSelecting([app.path]) }
            if !app.cacheLeftovers.isEmpty {
                Button("仅清理缓存 (\(humanSize(app.cacheSize)))") {
                    ui.pendingCacheApp = app
                    ui.confirmCacheCleanup = true
                }
            }
            Divider()
            Button("移到废纸篓") {
                ui.selected = [app.id]
                ui.confirmBatch = true
            }
            .disabled(app.isSystem)
        }
        .help("\(app.name) · \(humanSize(app.size)) · \(app.arch.rawValue) · \(bucketLabel(usage))")
    }

    private var batchBar: some View {
        HStack(spacing: 10) {
            Text("已选 \(ui.selected.count) 个 · \(humanSize(selectedSize))")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(T.text1)
            Toggle("含残留", isOn: $ui.batchWithLeftovers)
                .toggleStyle(.checkbox).controlSize(.mini)
                .font(.system(size: 11)).foregroundStyle(T.text2)
            Spacer()
            Button("取消") { ui.selected.removeAll() }
                .buttonStyle(GhostButtonStyle())
            Button("移到废纸篓") { ui.confirmBatch = true }
                .buttonStyle(GhostButtonStyle(destructive: true))
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(T.layer1)
        .overlay(alignment: .top) { Divider().overlay(T.border1) }
    }
}
